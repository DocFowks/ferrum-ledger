"""In-game checks against a real headless Factorio server driven over RCON (adapted from Brood Delve).

Scenarios:
  smoke     server on a fresh save with the mod: storage schema readable from the mod's Lua context
  existing  save created WITHOUT the mod, then the mod is added (on_configuration_changed + selftest)
  capture   dedicated server + windowed client: multiplayer sync check and a screenshot
  mp-probe  self-test of the sync check: a deliberate desync must be caught
  m1        network life cycle: build, cartridges, accounting, split, rack death, power, conflict, reload
  m1-client terminal with a real player (windowed client): deposit, withdraw, search, offline, screenshots
  m2-client French client: translated search, group filter, deposit inventory, rack panel, line shapes
  m3        importer / exporter: pull, filters, keep amount, push, offline, retarget, resync
  m3-client exporter panel and arrows (windowed client)
  m4        edge cases: full network, duplicated cartridges, ownership hand-over
  perf      ~200 blocks, 64 T4 cartridges, 25 importer/exporter pairs: script ms per tick (target mean < 0.3)
  mp        client joins a running network, acts, rack mined with terminal open, desk destroyed; CRC checks
  upgrade   save made with an older version (git tag, --upgrade-from) loads with the current mod
  refs      reference screenshots of every block next to vanilla siblings (asset-refs/, for Nano Banana)
  art-client own art (--mod-src): glow overlays on online / off offline, screenshots day, night, offline
  all       smoke, existing, upgrade, m1, m3, m4, perf (the scenarios that need no window)

Usage: python -I tools/factorio_rcon.py [scenario[,scenario...]] [--seed N]
Everything runs in the isolated .dev/ profile (see factorio_check.py). One test Factorio at a time.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import secrets
import socket
import struct
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import factorio_check as fc  # noqa: E402
from project import MOD_NAME  # noqa: E402

DEV = fc.DEV
SAVES = DEV / "saves"
MODS = DEV / "mods"  # replaced by a frozen copy in main(): the mod can be edited while a scenario runs
UPGRADE_FROM = "m1"  # overridden by --upgrade-from
MP_FAILS: list[str] = []  # multiplayer sync failures collected by client_session()
MOD_LUA = f"/sc __{MOD_NAME}__ "  # /sc runs in the scenario's context: this prefix reads the mod's storage

def freeze_mods() -> Path:
    """Copies .dev/mods (symlinks followed) to .dev/run-mods: a server and a client started minutes apart
    must see the same mod files, or the client is refused (mod checksum mismatch)."""
    import shutil
    dst = DEV / "run-mods"
    if dst.exists():
        shutil.rmtree(dst)
    dst.mkdir(parents=True)
    for entry in (DEV / "mods").iterdir():
        if entry.is_dir():
            shutil.copytree(entry, dst / entry.name, ignore=shutil.ignore_patterns(".git", "__pycache__"))
        else:
            shutil.copy2(entry, dst / entry.name)
    return dst

def sync_mod_list() -> None:
    """Copies .dev/mods/mod-list.json (enabled flags) into the frozen mods folder, when there is one."""
    if MODS and Path(MODS) != DEV / "mods":
        import shutil
        shutil.copy2(DEV / "mods" / "mod-list.json", Path(MODS) / "mod-list.json")


# --- RCON ---------------------------------------------------------------------------
class Rcon:
    def __init__(self, port: int, password: str, timeout: float = 900):
        self.sock = socket.create_connection(("127.0.0.1", port), timeout=10)
        self.sock.settimeout(timeout)
        self.next_id = 1
        if self._request(3, password) == -1:
            raise RuntimeError("RCON authentication failed")

    def _send(self, rid: int, kind: int, body: str) -> None:
        data = body.encode("utf-8") + b"\x00\x00"
        self.sock.sendall(struct.pack("<iii", len(data) + 8, rid, kind) + data)

    def _recv_exact(self, n: int) -> bytes:
        buf = b""
        while len(buf) < n:
            chunk = self.sock.recv(n - len(buf))
            if not chunk:
                raise ConnectionError("RCON closed")
            buf += chunk
        return buf

    def _recv(self) -> tuple[int, int, str]:
        size, = struct.unpack("<i", self._recv_exact(4))
        payload = self._recv_exact(size)
        rid, kind = struct.unpack("<ii", payload[:8])
        return rid, kind, payload[8:-2].decode("utf-8", errors="replace")

    def _request(self, kind: int, body: str) -> int:
        rid = self.next_id
        self.next_id += 1
        self._send(rid, kind, body)
        got, got_kind, _ = self._recv()
        if got_kind == 0:  # some servers send an empty RESPONSE_VALUE before the auth response
            got, got_kind, _ = self._recv()
        return got

    def cmd(self, text: str) -> str:
        rid = self.next_id
        self.next_id += 1
        self._send(rid, 2, text)
        _, _, body = self._recv()
        return body.strip()

    def close(self) -> None:
        self.sock.close()


def free_port(kind=socket.SOCK_STREAM) -> int:
    with socket.socket(socket.AF_INET, kind) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class Server:
    """Headless server on a save; RCON ready on enter; /quit (then kill) on exit."""

    def __init__(self, exe: Path, cfg: Path, save: Path, label: str):
        self.exe, self.cfg, self.save, self.label = exe, cfg, save, label
        self.password = secrets.token_hex(12)  # throwaway, never persisted
        self.port = free_port()
        self.game_port = free_port(socket.SOCK_DGRAM)
        settings = DEV / "config" / "server-settings.json"
        settings.write_text(json.dumps({
            "name": f"{MOD_NAME}-test", "description": "", "max_players": 0,
            "visibility": {"public": False, "lan": False},
            "require_user_verification": False, "auto_pause": False, "autosave_interval": 0,
        }), encoding="utf-8")
        self.settings = settings

    def __enter__(self) -> Rcon:
        log = (DEV / f"server-{self.label}.log").open("w", encoding="utf-8")
        self.proc = subprocess.Popen([
            str(self.exe), "-c", str(self.cfg), "--mod-directory", str(MODS),
            "--start-server", str(self.save), "--server-settings", str(self.settings),
            "--port", str(self.game_port),
            "--rcon-port", str(self.port), "--rcon-password", self.password,
        ], stdout=log, stderr=subprocess.STDOUT)
        deadline = time.time() + 180
        while time.time() < deadline:
            if self.proc.poll() is not None:
                raise RuntimeError(f"server exited early, see .dev/server-{self.label}.log")
            try:
                self.rcon = Rcon(self.port, self.password)
                return self.rcon
            except (OSError, ConnectionError):
                time.sleep(1)
        raise TimeoutError("RCON not reachable")

    def __exit__(self, *exc) -> None:
        try:
            self.rcon.cmd("/quit")
            self.rcon.close()
        except Exception:
            pass
        try:
            self.proc.wait(timeout=60)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait()


# --- helpers ------------------------------------------------------------------------
def create_save(exe: Path, cfg: Path, name: str, seed: int) -> Path:
    save = SAVES / f"{name}.zip"
    if save.exists():
        save.unlink()
    code, out = fc.run(exe, cfg, ["--create", str(save), "--map-gen-seed", str(seed)], 600)
    if code != 0 or not save.exists():
        raise RuntimeError(f"--create failed ({code}): {out[-500:]}")
    return save


def bench(exe, cfg, save: Path) -> float:
    code, out = fc.run(exe, cfg, ["--benchmark", str(save), "--benchmark-ticks", "7200",
                                  "--benchmark-runs", "3", "--benchmark-sanitize"], 900)
    m = re.search(r"avg:\s*([\d.]+)\s*ms", out)
    if code != 0 or not m:
        raise RuntimeError("benchmark failed: " + out[-400:])
    return float(m.group(1))


def client_env() -> dict:
    """Environment of a windowed test client. SteamAppId marks it as launched by Steam: otherwise the
    Steam API may answer "requires game restart" and hand the launch to Steam (user profile, no args)."""
    return {**os.environ, "SteamAppId": os.environ.get("FACTORIO_STEAM_APPID", "427520")}


def rjson(rcon: Rcon, command: str) -> dict:
    raw = rcon.cmd(command)
    start = raw.find("{")
    if start < 0:
        raise RuntimeError(f"unexpected {command} output: " + raw[:300])
    return json.loads(raw[start:raw.rfind("}") + 1])


def script_tick_ms(exe, cfg, save: Path, ticks: int = 900, runs: int = 3) -> tuple[list[float], float]:
    """Script time per tick (ms, minimum over `runs` benchmarks of the same save: removes machine
    noise, the game is deterministic) sorted from worst, and max whole update; tick 0 excluded."""
    best: dict[str, tuple[float, float]] = {}
    for _ in range(runs):
        code, out = fc.run(exe, cfg, ["--benchmark", str(save), "--benchmark-ticks", str(ticks),
                                      "--benchmark-verbose", "all"], 900)
        lines = [l for l in out.splitlines() if l.startswith("tick,") or re.match(r"^t\d+,", l)]
        if code != 0 or not lines:
            raise RuntimeError("verbose benchmark failed: " + out[-400:])
        head = lines[0].split(",")
        i_script, i_whole = head.index("scriptUpdate"), head.index("wholeUpdate")
        for l in lines[1:]:
            r = l.split(",")
            if r[0] == "t0":
                continue
            cur = (int(r[i_script]) / 1e6, int(r[i_whole]) / 1e6)
            prev = best.get(r[0])
            best[r[0]] = cur if prev is None else (min(prev[0], cur[0]), min(prev[1], cur[1]))
    return sorted((v[0] for v in best.values()), reverse=True), max(v[1] for v in best.values())


def desync_lines(logs: list[Path]) -> list[str]:
    out = []
    for f in logs:
        if f.exists():
            text = f.read_text(encoding="utf-8", errors="replace")
            out += [f"{f.parent.name}/{f.name}: {ln.strip()[:120]}" for ln in text.splitlines() if "desync" in ln.lower()]
    return out


def client_session(exe, cfg, save: Path, label: str, body, locale: str = "", before=None) -> None:
    """Dedicated server + one windowed client connected to it (real multiplayer: the client simulates the same game);
    body(rcon) runs once the player is in. Multiplayer sync check around it: CRC forced before and after the body,
    then the client must still be connected and no log may mention a desync (else MP_FAILS). `before(rcon)` runs on
    the server before the client joins."""
    client_data = DEV / "client-write-data"
    client_data.mkdir(parents=True, exist_ok=True)
    for old in ("factorio-current.log", "factorio-previous.log"):
        if (client_data / old).exists():
            (client_data / old).unlink()
    client_cfg = DEV / "config" / "client.ini"
    client_cfg.write_text("[path]\nread-data=__PATH__executable__/../../data\n"
                          f"write-data={client_data.as_posix()}\n"
                          + (f"[general]\nlocale={locale}\n" if locale else ""), encoding="utf-8")
    server = Server(exe, cfg, save, label)
    with server as rcon:
        if before:
            for _ in range(2):  # the first commands after start-up can be dropped
                rcon.cmd("/sc rcon.print('ack')")
            before(rcon)
        client = subprocess.Popen([str(exe), "-c", str(client_cfg), "--mod-directory", str(MODS),
                                   "--mp-connect", f"127.0.0.1:{server.game_port}"],
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=client_env())
        try:
            for _ in range(2):
                rcon.cmd("/sc rcon.print('ack')")
            deadline = time.time() + 180
            while time.time() < deadline and "1" not in rcon.cmd("/sc rcon.print(#game.connected_players)"):
                time.sleep(2)
            time.sleep(8)
            rcon.cmd("/sc local p = game.players[1] if p.controller_type == defines.controllers.cutscene then p.exit_cutscene() end")
            time.sleep(2)
            rcon.cmd("/sc game.forces.enemy.set_cease_fire('player', true) game.forces.player.set_cease_fire('enemy', true)")
            rcon.cmd("/sc game.force_crc()")
            body(rcon)
            rcon.cmd("/sc game.force_crc()")
            time.sleep(3)
            conn = rcon.cmd("/sc rcon.print(#game.connected_players)").strip()
            if conn != "1":
                MP_FAILS.append(f"{label}: client dropped ({conn} connected)")
        finally:
            client.terminate()
            try:
                client.wait(timeout=30)
            except subprocess.TimeoutExpired:
                client.kill()
            subprocess.run(["powershell", "-NoProfile", "-Command",
                            "Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*"
                            + str(client_cfg) + "*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }"],
                           capture_output=True)
    desync = desync_lines([DEV / f"server-{label}.log", client_data / "factorio-current.log"])
    if desync:
        MP_FAILS.append(f"{label}: {desync[:3]}")
    print(f"  multiplayer sync ({label}): {'desync ' + str(desync[:3]) if desync else 'no desync, client still connected'}", flush=True)


def scenario_mp_probe(exe, cfg, seed) -> bool:
    """Self-test of the multiplayer sync check: a global set on the server before the client joins (outside storage) decides
    whether a rock is created, a CRC is forced; the check must report the desync. Passes when the desync IS detected."""
    print("== mp-probe (deliberate desync, the sync check must catch it)")
    fc.ensure_layout(Path(fc.load_env()["FACTORIO_PATH"]), enable_mod=True)
    save = create_save(exe, cfg, "mp-probe", seed + 53)
    fails = len(MP_FAILS)

    def before(rcon):
        # state kept outside storage (the classic multiplayer bug): the client joining later does not have it
        rcon.cmd("/sc ldg_probe_flag = true")

    def body(rcon):
        print("    server flag:", rcon.cmd("/sc rcon.print(tostring(ldg_probe_flag)) if ldg_probe_flag then local p = game.players[1].position "
                 "game.players[1].surface.create_entity({name = 'big-rock', position = {p.x + 5, p.y + 5}}) end").strip())
        for _ in range(3):
            rcon.cmd("/sc game.force_crc()")
            time.sleep(4)

    client_session(exe, cfg, save, "mp-probe", body, before=before)
    caught = MP_FAILS[fails:]
    del MP_FAILS[fails:]
    print(f"  deliberate desync caught: {caught[:1]} -> {'OK' if caught else 'FAIL'}", flush=True)
    return bool(caught)


def mod_storage_version(rcon: Rcon) -> str:
    for _ in range(2):  # the first commands after start-up can be dropped
        rcon.cmd("/sc rcon.print('ack')")
    return rcon.cmd(MOD_LUA + "rcon.print(tostring(storage.version))").strip()


def scenario_smoke(exe, cfg, seed) -> bool:
    """Fresh save with the mod: the server starts, ticks, and the mod's storage is at a schema version."""
    print("== smoke")
    save = create_save(exe, cfg, "smoke", seed)
    with Server(exe, cfg, save, "smoke") as rcon:
        version = mod_storage_version(rcon)
        tick = rcon.cmd("/sc rcon.print(game.tick)").strip()
    print(f"  storage.version={version} tick={tick}")
    return version.isdigit() and int(version) >= 1


def scenario_existing(exe, cfg, seed) -> bool:
    """Save created without the mod, then loaded with it: on_configuration_changed must migrate storage."""
    print("== existing (mod added to a running game)")
    fc.ensure_layout(Path(fc.load_env()["FACTORIO_PATH"]), enable_mod=False)
    sync_mod_list()
    try:
        save = create_save(exe, cfg, "existing", seed + 7)
    finally:
        fc.ensure_layout(Path(fc.load_env()["FACTORIO_PATH"]), enable_mod=True)
        sync_mod_list()
    with Server(exe, cfg, save, "existing") as rcon:
        version = mod_storage_version(rcon)
    log = (DEV / "server-existing.log").read_text(encoding="utf-8", errors="replace")
    selftest = f"[{MOD_NAME}] INFO selftest OK" in log or "selftest OK" in (DEV / "write-data" / "factorio-current.log").read_text(encoding="utf-8", errors="replace")
    print(f"  storage.version={version} selftest={'OK' if selftest else 'MISSING'}")
    return version.isdigit() and selftest


def scenario_capture(exe, cfg, seed) -> bool:
    """Server + windowed client: sync check around a screenshot taken through the connected player."""
    print("== capture (windowed client)")
    save = create_save(exe, cfg, "capture", seed + 11)
    shot = f"{MOD_NAME}-capture.png"
    out = DEV / "client-write-data" / "script-output" / shot
    if out.exists():
        out.unlink()

    def body(rcon):
        rcon.cmd("/sc game.take_screenshot({player = game.players[1], path = '" + shot + "', resolution = {1280, 720}, "
                 "zoom = 1, show_gui = true, by_player = game.players[1]})")
        time.sleep(5)

    client_session(exe, cfg, save, "capture", body)
    print(f"  screenshot: {out if out.exists() else 'MISSING'}")
    return out.exists()


# --- M1: networks -------------------------------------------------------------------
DEV_CMD = "/ldg-dev "


def lua(rcon: Rcon, code: str) -> str:
    """One /sc line in the scenario context (no `--` comments in `code`)."""
    return rcon.cmd("/sc " + " ".join(line.strip() for line in code.strip().splitlines()))


def nets(rcon: Rcon) -> list[dict]:
    return rjson(rcon, DEV_CMD + "nets")["nets"]


M1_LAYOUT = """
local s = game.surfaces[1]
s.always_day = true
s.request_to_generate_chunks({0, 0}, 2) s.force_generate_chunk_requests()
for _, e in pairs(s.find_entities_filtered({area = {{-30, -30}, {30, 30}}})) do
  if e.valid and e.type ~= 'character' then e.destroy() end end
local tiles = {} for x = -30, 30 do for y = -30, 30 do tiles[#tiles + 1] = {name = 'refined-concrete', position = {x, y}} end end
s.set_tiles(tiles)
local function put(name, x, y) return s.create_entity({name = name, position = {x, y}, force = 'player', raise_built = true}) end
put('electric-energy-interface', -3, -3)
put('medium-electric-pole', -1.5, 0.5)
put('ldg-core', 1, 1)
for x = 2, 5 do put('ldg-line', x + 0.5, 0.5) end
local rack = put('ldg-rack', 6.5, 0.5)
put('ldg-desk', 7.5, 0.5)
rack.get_inventory(defines.inventory.chest).insert({name = 'ldg-cartridge-t1', count = 1})
rcon.print('layout ok')
"""


def scenario_m1(exe, cfg, seed) -> bool:
    """Network life cycle on a headless server: build, cartridges, accounting, split, rack death (spill keeps the
    cartridge), power cut, conflict, save and reload."""
    print("== m1 (networks)")
    import pathlib
    save = create_save(exe, cfg, "m1", seed + 21)
    checks: dict[str, bool] = {}
    t1 = 4000

    def check(name, cond, info=""):
        checks[name] = bool(cond)
        print(f"  {'OK ' if cond else 'FAIL'} {name} {info}", flush=True)

    with Server(exe, cfg, save, "m1") as rcon:
        for _ in range(2):
            rcon.cmd("/sc rcon.print('ack')")
        print("  ", lua(rcon, M1_LAYOUT))
        rcon.cmd(DEV_CMD + "scan")
        time.sleep(2)
        ns = rjson(rcon, DEV_CMD + "power")["nets"]
        check("one network", len(ns) == 1 and ns[0]["size"] == 7, str([(n["size"], n["state"]) for n in ns]))
        net = ns[0]["id"]
        check("online", ns[0]["state"] == "online", ns[0]["state"])
        check("t1 capacity", ns[0]["capacity"] == t1, ns[0]["capacity"])
        moved = rjson(rcon, DEV_CMD + f"put {net} iron-plate {t1 + 500}")["moved"]
        check("insert capped at capacity", moved == t1, moved)
        lua(rcon, "local r = game.surfaces[1].find_entity('ldg-rack', {6.5, 0.5}) "
                  "r.get_inventory(defines.inventory.chest).insert({name = 'ldg-cartridge-t2', count = 1})")
        rcon.cmd(DEV_CMD + "scan")
        moved = rjson(rcon, DEV_CMD + f"put {net} copper-plate 3000")["moved"]
        ns = nets(rcon)
        check("second cartridge adds capacity", ns[0]["capacity"] == t1 + 16000 and moved == 3000,
              f"{ns[0]['capacity']} moved {moved}")
        taken = rjson(rcon, DEV_CMD + f"take {net} iron-plate 1000")["moved"]
        check("take", taken == 1000 and nets(rcon)[0]["items"].get("iron-plate") == t1 - 1000)
        before = nets(rcon)[0]["items"]

        lua(rcon, "game.surfaces[1].find_entity('ldg-line', {3.5, 0.5}).die()")
        ns = nets(rcon)
        states = sorted(n["state"] for n in ns)
        far = [n for n in ns if n["state"] == "no_core"]
        check("cut line splits", len(ns) == 2 and states == ["no_core", "online"], str(states))
        check("items follow the rack", bool(far) and far[0]["items"] == before, str(far[:1]))
        lua(rcon, "game.surfaces[1].create_entity({name = 'ldg-line', position = {3.5, 0.5}, force = 'player', raise_built = true})")
        ns = nets(rcon)
        check("relink merges", len(ns) == 1 and ns[0]["items"] == before)

        lua(rcon, "game.surfaces[1].find_entity('ldg-rack', {6.5, 0.5}).die()")
        ground = lua(rcon, "local n, tagged = 0, 0 for _, e in pairs(game.surfaces[1].find_entities_filtered({name = 'item-on-ground'})) do "
                           "if e.stack.name:find('ldg%-cartridge') then n = n + 1 if e.stack.get_tag('ldg_id') then tagged = tagged + 1 end end end "
                           "rcon.print(n .. ' ' .. tagged)")
        check("dead rack spills tagged cartridges", ground.strip() == "2 2", ground)
        ns = nets(rcon)
        check("network without the rack is empty", all(not n["items"] for n in ns), str([n["used"] for n in ns]))
        lua(rcon, "local s = game.surfaces[1] "
                  "local r = s.create_entity({name = 'ldg-rack', position = {6.5, 0.5}, force = 'player', raise_built = true}) "
                  "local inv = r.get_inventory(defines.inventory.chest) local i = 0 "
                  "for _, e in pairs(s.find_entities_filtered({name = 'item-on-ground'})) do "
                  "if e.stack.name:find('ldg%-cartridge') then i = i + 1 inv[i].transfer_stack(e.stack) end end")
        rcon.cmd(DEV_CMD + "scan")
        ns = nets(rcon)
        check("cartridges carry their contents", len(ns) == 1 and ns[0]["items"] == before, str(ns[0]["items"]))

        lua(rcon, "game.surfaces[1].create_entity({name = 'ldg-core', position = {1, 3}, force = 'player', raise_built = true})")
        rcon.cmd(DEV_CMD + "power")
        check("two cores conflict", nets(rcon)[0]["state"] == "conflict", nets(rcon)[0]["state"])
        lua(rcon, "game.surfaces[1].find_entity('ldg-core', {1, 3}).destroy({raise_destroy = true})")
        time.sleep(1)
        rcon.cmd(DEV_CMD + "power")
        check("back online", nets(rcon)[0]["state"] == "online", nets(rcon)[0]["state"])

        lua(rcon, "game.surfaces[1].find_entity('electric-energy-interface', {-3, -3}).destroy()")
        time.sleep(2)
        rcon.cmd(DEV_CMD + "power")
        check("power cut -> unpowered", nets(rcon)[0]["state"] == "unpowered", nets(rcon)[0]["state"])
        lua(rcon, "game.surfaces[1].create_entity({name = 'electric-energy-interface', position = {-3, -3}, force = 'player'})")
        time.sleep(2)
        rcon.cmd("/server-save m1-reload")
        time.sleep(3)
        saved = nets(rcon)

    reload = DEV / "write-data" / "saves" / "m1-reload.zip"
    check("server saved", reload.exists())
    if reload.exists():
        with Server(exe, cfg, reload, "m1-reload") as rcon:
            for _ in range(2):
                rcon.cmd("/sc rcon.print('ack')")
            time.sleep(2)
            again = nets(rcon)
        same = [(n["id"], n["items"], n["carts"]) for n in again] == [(n["id"], n["items"], n["carts"]) for n in saved]
        check("save / reload keeps networks", same, str(again[:1]))
    return all(checks.values())


def scenario_m1_client(exe, cfg, seed) -> bool:
    """Real player on a dedicated server (windowed client): open the desk, deposit the held stack, refused stacks,
    withdraw modes, search, offline read-only; screenshots of the terminal; multiplayer sync check around it."""
    print("== m1-client (terminal, windowed client)")
    save = create_save(exe, cfg, "m1-client", seed + 31)
    shots_dir = DEV / "client-write-data" / "script-output"
    shots = ["ldg-m1-desk.png", "ldg-m1-search.png", "ldg-m1-world.png", "ldg-m1-offline.png"]
    for name in shots:
        if (shots_dir / name).exists():
            (shots_dir / name).unlink()
    checks: dict[str, bool] = {}

    def check(name, cond, info=""):
        checks[name] = bool(cond)
        print(f"  {'OK ' if cond else 'FAIL'} {name} {info}", flush=True)

    def shot(rcon, name, gui=True):
        rcon.cmd("/sc local p = game.players[1] game.take_screenshot({player = p, by_player = p, path = '" + name + "', "
                 "position = {4, 1}, resolution = {1280, 720}, zoom = 1.4, show_gui = " + ("true" if gui else "false") + "})")
        time.sleep(3)

    def body(rcon):
        print("  ", lua(rcon, M1_LAYOUT))
        lua(rcon, "local p = game.players[1] p.teleport({7.5, 3}) p.clear_items_inside() "
                  "local r = game.surfaces[1].find_entity('ldg-rack', {6.5, 0.5}) "
                  "r.get_inventory(defines.inventory.chest).insert({name = 'ldg-cartridge-t2', count = 1})")
        rcon.cmd(DEV_CMD + "scan")
        time.sleep(2)
        rcon.cmd(DEV_CMD + "power")
        net = nets(rcon)[0]["id"]
        for name, count in (("iron-plate", 2400), ("copper-plate", 1800), ("iron-gear-wheel", 600),
                            ("electronic-circuit", 900), ("transport-belt", 400), ("inserter", 150), ("steel-plate", 300)):
            rcon.cmd(DEV_CMD + f"put {net} {name} {count}")
        desk = lua(rcon, "rcon.print(game.surfaces[1].find_entity('ldg-desk', {7.5, 0.5}).unit_number)").strip()
        opened = rjson(rcon, DEV_CMD + f"open 1 {desk}")
        gui = lua(rcon, "local f = game.players[1].gui.screen.ldg_desk rcon.print(f and #f.children or 0)").strip()
        check("desk opens a terminal", opened.get("opened") and gui not in ("", "0"), f"{opened} children={gui}")
        time.sleep(1)
        shot(rcon, shots[0])

        lua(rcon, "game.players[1].cursor_stack.set_stack({name = 'stone-brick', count = 80})")
        r = rjson(rcon, DEV_CMD + "deposit 1")
        held = lua(rcon, "rcon.print(game.players[1].cursor_stack.valid_for_read and 1 or 0)").strip()
        check("deposit held stack", r.get("moved") == 80 and held == "0", f"{r} cursor={held}")
        lua(rcon, "game.players[1].cursor_stack.set_stack({name = 'iron-chest', count = 1, health = 0.4})")
        r = rjson(rcon, DEV_CMD + "deposit 1")
        check("damaged stack refused and kept", r.get("reason") == "damaged"
              and lua(rcon, "rcon.print(game.players[1].cursor_stack.count)").strip() == "1", str(r))
        lua(rcon, "game.players[1].cursor_stack.clear()")

        expected = {"stack": 100, "half": 50, "one": 1}
        for mode, n in expected.items():
            r = rjson(rcon, DEV_CMD + f"withdraw 1 iron-plate {mode}")
            check(f"withdraw {mode}", r.get("moved") == n, str(r))
        inv = lua(rcon, "rcon.print(game.players[1].get_item_count('iron-plate'))").strip()
        left = nets(rcon)[0]["items"].get("iron-plate")
        check("player got what the network lost", inv == "151" and left == 2400 - 151, f"inv={inv} net={left}")
        r = rjson(rcon, DEV_CMD + "withdraw 1 steel-plate all")
        check("withdraw all", r.get("moved") == 300 and "steel-plate" not in nets(rcon)[0]["items"], str(r))

        rjson(rcon, DEV_CMD + "search 1 plate")
        buttons = lua(rcon, "local f = game.players[1].gui.screen.ldg_desk local n = 0 "
                            "local function walk(e) if e.type == 'sprite-button' and e.tags and e.tags.item then n = n + 1 end "
                            "for _, c in pairs(e.children) do walk(c) end end walk(f) rcon.print(n)").strip()
        check("search narrows the grid", buttons == "2", f"buttons={buttons}")  # iron-plate, copper-plate
        shot(rcon, shots[1])
        rjson(rcon, DEV_CMD + "search 1")
        lua(rcon, "game.players[1].opened = nil")
        time.sleep(1)
        shot(rcon, shots[2], gui=False)

        lua(rcon, "game.surfaces[1].find_entity('electric-energy-interface', {-3, -3}).destroy()")
        time.sleep(2)
        rcon.cmd(DEV_CMD + "power")
        rjson(rcon, DEV_CMD + f"open 1 {desk}")
        r = rjson(rcon, DEV_CMD + "withdraw 1 iron-plate stack")
        check("offline is read only", r.get("reason") == "offline", str(r))
        time.sleep(1)
        shot(rcon, shots[3])

    client_session(exe, cfg, save, "m1-client", body)
    got = [n for n in shots if (shots_dir / n).exists()]
    check("screenshots", len(got) == len(shots), str(got))
    print(f"  screenshots in {shots_dir}")
    return all(checks.values())


def button_count(rcon: Rcon) -> str:
    return lua(rcon, "local f = game.players[1].gui.screen.ldg_desk local n = 0 "
                     "local function walk(e) if e.type == 'sprite-button' and e.tags and e.tags.item then n = n + 1 end "
                     "for _, c in pairs(e.children) do walk(c) end end if f then walk(f) end rcon.print(n)").strip()


def scenario_m2_client(exe, cfg, seed) -> bool:
    """French client: translated search, item-group filter, deposit inventory (filtered slot kept), rack side panel,
    line shapes; screenshots; multiplayer sync check."""
    print("== m2-client (translated search, filter, rack panel, line shapes)")
    save = create_save(exe, cfg, "m2-client", seed + 41)
    shots_dir = DEV / "client-write-data" / "script-output"
    shots = ["ldg-m2-search-fr.png", "ldg-m2-group.png", "ldg-m2-rack.png", "ldg-m2-lines.png"]
    for name in shots:
        if (shots_dir / name).exists():
            (shots_dir / name).unlink()
    checks: dict[str, bool] = {}

    def check(name, cond, info=""):
        checks[name] = bool(cond)
        print(f"  {'OK ' if cond else 'FAIL'} {name} {info}", flush=True)

    def shot(rcon, name, gui=True, pos="{4, 0}", zoom="1.4"):
        rcon.cmd("/sc local p = game.players[1] game.take_screenshot({player = p, by_player = p, path = '" + name + "', "
                 "position = " + pos + ", resolution = {1280, 720}, zoom = " + zoom + ", show_gui = " + ("true" if gui else "false") + "})")
        time.sleep(3)

    def body(rcon):
        print("  ", lua(rcon, M1_LAYOUT))
        lua(rcon, "local s = game.surfaces[1] "
                  "for _, p in pairs({{4, -1}, {4, -2}, {5, -2}, {6, -2}, {6, -3}, {4, 1}, {4, 2}, {3, 2}, {10, 3}, {11, 3}, {11, 4}}) do "
                  "s.create_entity({name = 'ldg-line', position = {p[1] + 0.5, p[2] + 0.5}, force = 'player', raise_built = true}) end")
        variations = lua(rcon, "local out = {} for _, e in pairs(game.surfaces[1].find_entities_filtered({name = 'ldg-line'})) do "
                               "out[#out + 1] = math.floor(e.position.x) .. ',' .. math.floor(e.position.y) .. '=' .. e.graphics_variation end "
                               "table.sort(out) rcon.print(table.concat(out, ' '))").strip()
        var = dict(kv.split("=") for kv in variations.split())
        # N=1 E=2 S=4 W=8, variation = mask + 1
        check("line shapes", var.get("4,0") == "16" and var.get("4,-1") == "6" and var.get("6,-3") == "5"
              and var.get("2,0") == "11" and var.get("10,3") == "3", variations)
        lua(rcon, "local p = game.players[1] p.teleport({7.5, 3}) p.clear_items_inside() "
                  "local r = game.surfaces[1].find_entity('ldg-rack', {6.5, 0.5}) "
                  "r.get_inventory(defines.inventory.chest).insert({name = 'ldg-cartridge-t2', count = 1})")
        rcon.cmd(DEV_CMD + "scan")
        time.sleep(2)
        rcon.cmd(DEV_CMD + "power")
        net = nets(rcon)[0]["id"]
        for name, count in (("iron-plate", 2400), ("copper-plate", 1800), ("steel-plate", 300), ("iron-gear-wheel", 600),
                            ("electronic-circuit", 900), ("transport-belt", 400), ("inserter", 150)):
            rcon.cmd(DEV_CMD + f"put {net} {name} {count}")
        desk = lua(rcon, "rcon.print(game.surfaces[1].find_entity('ldg-desk', {7.5, 0.5}).unit_number)").strip()
        rjson(rcon, DEV_CMD + f"open 1 {desk}")
        time.sleep(3)  # translations come back as events
        rjson(rcon, DEV_CMD + "search 1 plaque")
        known = rjson(rcon, DEV_CMD + "translations 1")["known"]
        check("translations arrived (fr)", "plaque" in known.get("iron-plate", "").lower(), str(known.get("iron-plate")))
        n = button_count(rcon)
        check("search on translated names", n == "3", f"buttons={n}")  # fer, cuivre, acier
        shot(rcon, shots[0])
        rjson(rcon, DEV_CMD + "search 1")
        g = rjson(rcon, DEV_CMD + "group 1 logistics")
        n = button_count(rcon)
        check("group filter", n == "2" and "logistics" in (g.get("groups") or []), f"buttons={n} {g}")  # belt, inserter
        shot(rcon, shots[1])
        rjson(rcon, DEV_CMD + "group 1 all")

        lua(rcon, "local inv = game.players[1].get_main_inventory() inv.set_filter(1, 'coal') inv[1].set_stack({name = 'coal', count = 20}) "
                  "inv.insert({name = 'iron-plate', count = 100}) inv.insert({name = 'stone-brick', count = 50}) "
                  "inv.insert({name = 'iron-chest', count = 1, health = 0.5})")
        r = rjson(rcon, DEV_CMD + "deposit-inventory 1")
        left = lua(rcon, "local p = game.players[1] rcon.print(p.get_item_count('coal') .. ' ' .. p.get_item_count('iron-plate') "
                         ".. ' ' .. p.get_item_count('stone-brick') .. ' ' .. p.get_item_count('iron-chest'))").strip()
        check("deposit inventory keeps filtered and refused stacks", r.get("moved") == 150 and left == "20 0 0 1", f"{r} left={left}")
        lua(rcon, "local inv = game.players[1].get_main_inventory() inv.set_filter(1, nil) inv.clear()")

        lua(rcon, "local p = game.players[1] p.opened = nil p.opened = game.surfaces[1].find_entity('ldg-rack', {6.5, 0.5})")
        time.sleep(1)
        panel = lua(rcon, "local f = game.players[1].gui.relative.ldg_rack rcon.print(f and #f.children[1].children or 0)").strip()
        check("rack panel lists the cartridges", panel == "3", f"children={panel}")  # state + 2 cartridges
        shot(rcon, shots[2])
        lua(rcon, "game.players[1].opened = nil")
        time.sleep(1)
        shot(rcon, shots[3], gui=False, pos="{6, 0}", zoom="2")

    client_session(exe, cfg, save, "m2-client", body, locale="fr")
    got = [n for n in shots if (shots_dir / n).exists()]
    check("screenshots", len(got) == len(shots), str(got))
    return all(checks.values())


M3_LAYOUT = """
local s = game.surfaces[1]
local function put(name, x, y) return s.create_entity({name = name, position = {x, y}, force = 'player', raise_built = true}) end
local imp = put('ldg-importer', 8.5, 0.5)
local ic = put('steel-chest', 9.5, 0.5)
local exp = put('ldg-exporter', 7.5, 1.5)
local ec = put('steel-chest', 7.5, 2.5)
rcon.print(imp.unit_number .. ' ' .. exp.unit_number)
"""


def chest_count(rcon: Rcon, x: float, y: float, item: str) -> int:
    return int(lua(rcon, f"rcon.print(game.surfaces[1].find_entity('steel-chest', {{{x}, {y}}}).get_item_count('{item}'))").strip())


def m3_setup(rcon: Rcon) -> tuple[int, str, str]:
    print("  ", lua(rcon, M1_LAYOUT))
    imp, exp = lua(rcon, M3_LAYOUT).strip().split()
    lua(rcon, "local r = game.surfaces[1].find_entity('ldg-rack', {6.5, 0.5}) "
              "r.get_inventory(defines.inventory.chest).insert({name = 'ldg-cartridge-t2', count = 1})")
    rcon.cmd(DEV_CMD + "scan")
    time.sleep(2)
    rcon.cmd(DEV_CMD + "power")
    net = nets(rcon)[0]["id"]
    rcon.cmd(DEV_CMD + f"put {net} copper-plate 1000")
    return net, imp, exp


def scenario_m3(exe, cfg, seed) -> bool:
    """Importer / exporter on a headless server: pull all / filtered, refused stacks stay, keep an amount, push,
    nothing moves offline, retarget, settings survive a resync."""
    print("== m3 (importer / exporter)")
    save = create_save(exe, cfg, "m3", seed + 51)
    checks: dict[str, bool] = {}

    def check(name, cond, info=""):
        checks[name] = bool(cond)
        print(f"  {'OK ' if cond else 'FAIL'} {name} {info}", flush=True)

    with Server(exe, cfg, save, "m3") as rcon:
        for _ in range(2):
            rcon.cmd("/sc rcon.print('ack')")
        net, imp, exp = m3_setup(rcon)
        j = rjson(rcon, DEV_CMD + f"io {imp} json")
        check("importer finds the chest and draws an arrow", j.get("target") == "steel-chest" and j.get("arrow") and j.get("side") == 2, str(j))
        check("one network with the io blocks", len(nets(rcon)) == 1 and nets(rcon)[0]["size"] == 9)

        lua(rcon, "local c = game.surfaces[1].find_entity('steel-chest', {9.5, 0.5}) "
                  "c.insert({name = 'iron-plate', count = 500}) c.insert({name = 'coal', count = 50}) "
                  "c.insert({name = 'iron-chest', count = 1, health = 0.5})")
        time.sleep(8)
        items = nets(rcon)[0]["items"]
        left = (chest_count(rcon, 9.5, 0.5, "iron-plate"), chest_count(rcon, 9.5, 0.5, "coal"), chest_count(rcon, 9.5, 0.5, "iron-chest"))
        check("importer pulls everything accepted", items.get("iron-plate") == 500 and items.get("coal") == 50 and left == (0, 0, 1),
              f"net={items} chest={left}")

        rcon.cmd(DEV_CMD + f"io {imp} filter 1 iron-plate")
        lua(rcon, "local c = game.surfaces[1].find_entity('steel-chest', {9.5, 0.5}) "
                  "c.insert({name = 'iron-plate', count = 30}) c.insert({name = 'coal', count = 30})")
        time.sleep(3)
        left = (chest_count(rcon, 9.5, 0.5, "iron-plate"), chest_count(rcon, 9.5, 0.5, "coal"))
        check("filtered importer leaves other items", left == (0, 30), str(left))

        rcon.cmd(DEV_CMD + f"io {exp} filter 1 copper-plate 200")
        time.sleep(4)
        cu = chest_count(rcon, 7.5, 2.5, "copper-plate")
        check("exporter keeps the amount", cu == 200 and nets(rcon)[0]["items"].get("copper-plate") == 800, f"chest={cu}")
        rcon.cmd(DEV_CMD + f"io {exp} filter 2 iron-plate")
        time.sleep(3)
        fe = chest_count(rcon, 7.5, 2.5, "iron-plate")
        check("exporter without amount pushes", fe > 0 and chest_count(rcon, 7.5, 2.5, "copper-plate") == 200, f"iron={fe}")
        rcon.cmd(DEV_CMD + f"io {exp} filter 2 none")

        lua(rcon, "game.surfaces[1].find_entity('electric-energy-interface', {-3, -3}).destroy()")
        time.sleep(2)
        rcon.cmd(DEV_CMD + "power")
        lua(rcon, "game.surfaces[1].find_entity('steel-chest', {7.5, 2.5}).remove_item({name = 'copper-plate', count = 50})")
        time.sleep(3)
        cu = chest_count(rcon, 7.5, 2.5, "copper-plate")
        check("offline: nothing moves", nets(rcon)[0]["state"] == "unpowered" and cu == 150, f"chest={cu}")
        lua(rcon, "game.surfaces[1].create_entity({name = 'electric-energy-interface', position = {-3, -3}, force = 'player'})")
        time.sleep(2)
        rcon.cmd(DEV_CMD + "power")
        time.sleep(3)
        check("back online refills", chest_count(rcon, 7.5, 2.5, "copper-plate") == 200)

        lua(rcon, "game.surfaces[1].create_entity({name = 'steel-chest', position = {8.5, -0.5}, force = 'player'})")
        j = rjson(rcon, DEV_CMD + f"io {imp} next")
        check("next target switches side", j.get("side") == 1 and j.get("target") == "steel-chest", str(j))
        j = rjson(rcon, DEV_CMD + f"io {imp} next")
        check("next target cycles back", j.get("side") == 2, str(j))

        rcon.cmd(DEV_CMD + "resync")
        ji, je = rjson(rcon, DEV_CMD + f"io {imp} json"), rjson(rcon, DEV_CMD + f"io {exp} json")
        check("settings survive a resync", ji["filters"].get("1", {}).get("name") == "iron-plate" if isinstance(ji["filters"], dict)
              else ji["filters"][0]["name"] == "iron-plate", str(ji["filters"]))
        check("exporter amount survives", json.dumps(je["filters"]).count("200") == 1 and je.get("arrow"), str(je))
    return all(checks.values())


def scenario_m3_client(exe, cfg, seed) -> bool:
    """Windowed client: exporter settings panel and the target arrows; multiplayer sync check."""
    print("== m3-client (io panel, arrows)")
    save = create_save(exe, cfg, "m3-client", seed + 61)
    shots_dir = DEV / "client-write-data" / "script-output"
    shots = ["ldg-m3-panel.png", "ldg-m3-arrows.png"]
    for name in shots:
        if (shots_dir / name).exists():
            (shots_dir / name).unlink()
    checks: dict[str, bool] = {}

    def check(name, cond, info=""):
        checks[name] = bool(cond)
        print(f"  {'OK ' if cond else 'FAIL'} {name} {info}", flush=True)

    def body(rcon):
        net, imp, exp = m3_setup(rcon)
        lua(rcon, "game.players[1].teleport({7.5, 4})")
        rcon.cmd(DEV_CMD + f"io {exp} filter 1 copper-plate 200")
        rcon.cmd(DEV_CMD + f"io {exp} filter 3 iron-gear-wheel")
        rjson(rcon, DEV_CMD + f"io {exp} open 1")
        time.sleep(2)
        panel = lua(rcon, "local f = game.players[1].gui.screen.ldg_io rcon.print(f and 1 or 0)").strip()
        check("exporter panel opens", panel == "1")
        rcon.cmd("/sc local p = game.players[1] game.take_screenshot({player = p, by_player = p, path = 'ldg-m3-panel.png', "
                 "position = {6, 1}, resolution = {1280, 720}, zoom = 1.4, show_gui = true})")
        time.sleep(3)
        check("exporter filled its chest", chest_count(rcon, 7.5, 2.5, "copper-plate") == 200)
        lua(rcon, "game.players[1].opened = nil")
        time.sleep(1)
        rcon.cmd("/sc local p = game.players[1] game.take_screenshot({player = p, by_player = p, path = 'ldg-m3-arrows.png', "
                 "position = {7, 1}, resolution = {1280, 720}, zoom = 2.5, show_gui = false})")
        time.sleep(3)

    client_session(exe, cfg, save, "m3-client", body, locale="fr")
    got = [n for n in shots if (shots_dir / n).exists()]
    check("screenshots", len(got) == len(shots), str(got))
    return all(checks.values())


def scenario_m4(exe, cfg, seed) -> bool:
    """Edge cases on a headless server: full network (puts and importers stop, nothing lost), duplicated
    cartridge counted once (same network and another network), ownership handed over when the first rack dies."""
    print("== m4 (edge cases)")
    save = create_save(exe, cfg, "m4", seed + 71)
    checks: dict[str, bool] = {}

    def check(name, cond, info=""):
        checks[name] = bool(cond)
        print(f"  {'OK ' if cond else 'FAIL'} {name} {info}", flush=True)

    with Server(exe, cfg, save, "m4") as rcon:
        for _ in range(2):
            rcon.cmd("/sc rcon.print('ack')")
        print("  ", lua(rcon, M1_LAYOUT))
        imp, _ = lua(rcon, M3_LAYOUT).strip().split()
        rcon.cmd(DEV_CMD + "scan")
        time.sleep(2)
        rcon.cmd(DEV_CMD + "power")
        net = nets(rcon)[0]["id"]
        moved = rjson(rcon, DEV_CMD + f"put {net} iron-plate 4000")["moved"]
        more = rjson(rcon, DEV_CMD + f"put {net} copper-plate 10")["moved"]
        check("network fills up, then refuses", moved == 4000 and more == 0, f"{moved} then {more}")
        lua(rcon, "game.surfaces[1].find_entity('steel-chest', {9.5, 0.5}).insert({name = 'copper-plate', count = 100})")
        time.sleep(3)
        check("importer leaves items when full", chest_count(rcon, 9.5, 0.5, "copper-plate") == 100)

        cid = lua(rcon, "local r = game.surfaces[1].find_entity('ldg-rack', {6.5, 0.5}) "
                        "rcon.print(r.get_inventory(defines.inventory.chest)[1].get_tag('ldg_id'))").strip()
        lua(rcon, "local s = game.surfaces[1] "
                  "local r2 = s.create_entity({name = 'ldg-rack', position = {6.5, -0.5}, force = 'player', raise_built = true}) "
                  "local st = r2.get_inventory(defines.inventory.chest)[1] st.set_stack({name = 'ldg-cartridge-t1', count = 1}) "
                  f"st.set_tag('ldg_id', {cid}) "
                  "local r3 = s.create_entity({name = 'ldg-rack', position = {20.5, 20.5}, force = 'player', raise_built = true}) "
                  "local st3 = r3.get_inventory(defines.inventory.chest)[1] st3.set_stack({name = 'ldg-cartridge-t1', count = 1}) "
                  f"st3.set_tag('ldg_id', {cid})")
        rcon.cmd(DEV_CMD + "scan")
        ns = nets(rcon)
        main = [n for n in ns if n["id"] == net][0]
        far = [n for n in ns if n["id"] != net]
        check("duplicate in the same network counts once", main["capacity"] == 4000 and main["carts"] == [int(cid)],
              f"cap={main['capacity']} carts={main['carts']}")
        check("duplicate in another network is ignored", len(far) == 1 and not far[0]["carts"] and not far[0]["items"],
              str(far))
        lua(rcon, "game.surfaces[1].find_entity('ldg-rack', {6.5, 0.5}).die()")
        rcon.cmd(DEV_CMD + "scan")
        ns = nets(rcon)
        holders = [n for n in ns if n["carts"] == [int(cid)]]  # empty lists come back as {} (Lua table)
        check("the next rack takes over the cartridge", len(holders) == 1 and holders[0]["items"].get("iron-plate") == 4000,
              str([(n["id"], n["carts"]) for n in ns]))
    return all(checks.values())


PERF_LAYOUT = """
local s = game.surfaces[1]
s.always_day = true
s.request_to_generate_chunks({60, 0}, 5) s.force_generate_chunk_requests()
for _, e in pairs(s.find_entities_filtered({area = {{-10, -10}, {130, 10}}})) do
  if e.valid and e.type ~= 'character' then e.destroy() end end
local tiles = {} for x = -10, 130 do for y = -10, 10 do tiles[#tiles + 1] = {name = 'refined-concrete', position = {x, y}} end end
s.set_tiles(tiles)
local function put(name, x, y) return s.create_entity({name = name, position = {x + 0.5, y + 0.5}, force = 'player', raise_built = true}) end
s.create_entity({name = 'electric-energy-interface', position = {-3, -3}, force = 'player'})
s.create_entity({name = 'medium-electric-pole', position = {-1.5, 0.5}, force = 'player'})
s.create_entity({name = 'ldg-core', position = {1, 1}, force = 'player', raise_built = true})
for x = 2, LAST do put('ldg-line', x, 0) end
put('ldg-desk', 2, 1)
for i = 0, RACKS - 1 do
  local r = put('ldg-rack', 10 + i, -1)
  for k = 1, 8 do r.get_inventory(defines.inventory.chest).insert({name = 'ldg-cartridge-t4', count = 1}) end
end
for k = 0, PAIRS - 1 do
  local x = 30 + 3 * k
  put('ldg-importer', x, 1)
  put('ldg-line', x + 1, 1)
  put('ldg-exporter', x + 1, 2)
  s.create_entity({name = 'steel-chest', position = {x + 0.5, 2.5}, force = 'player'})
end
rcon.print('perf layout ok')
"""


def scenario_perf(exe, cfg, seed) -> bool:
    """Big network: ~200 blocks, 64 T4 cartridges, 25 importer/exporter pairs looping items through 25 chests
    (constant traffic), 100 item kinds stored. Script time per tick from --benchmark-verbose (min of 3 runs)."""
    print("== perf (big network)")
    target_ms = 0.3
    save = create_save(exe, cfg, "perf-base", seed + 81)
    pairs, racks = 25, 8
    last = 2 + (200 - 1 - 1 - racks - 3 * pairs) - 1  # backbone so that the block count reaches 200
    with Server(exe, cfg, save, "perf") as rcon:
        for _ in range(2):
            rcon.cmd("/sc rcon.print('ack')")
        print("  ", lua(rcon, PERF_LAYOUT.replace("LAST", str(last)).replace("RACKS", str(racks)).replace("PAIRS", str(pairs))))
        rcon.cmd(DEV_CMD + "scan")
        time.sleep(2)
        rcon.cmd(DEV_CMD + "power")
        ns = nets(rcon)
        net = ns[0]
        print(f"  networks={len(ns)} blocks={net['size']} carts={len(net['carts'])} state={net['state']}")
        names = lua(rcon, "local out = {} for name, p in pairs(prototypes.item) do "
                          "if p.type == 'item' and not p.hidden and not p.parameter then out[#out + 1] = name end end "
                          "table.sort(out) rcon.print(table.concat(out, ' ', 1, math.min(100, #out)))").split()
        for name in names:
            rcon.cmd(DEV_CMD + f"put {net['id']} {name} 10000")
        for k in range(pairs):
            x = 30 + 3 * k
            exp_unit = lua(rcon, f"rcon.print(game.surfaces[1].find_entity('ldg-exporter', {{{x + 1.5}, 2.5}}).unit_number)").strip()
            rcon.cmd(DEV_CMD + f"io {exp_unit} filter 1 {names[k % len(names)]}")
        time.sleep(5)
        ns = nets(rcon)
        traffic = rjson(rcon, DEV_CMD + "io " + lua(rcon, "rcon.print(game.surfaces[1].find_entity('ldg-importer', {30.5, 1.5}).unit_number)").strip() + " json")
        rcon.cmd("/server-save perf-ledger")
        time.sleep(4)
    ok_layout = len(ns) == 1 and ns[0]["size"] >= 200 and len(ns[0]["carts"]) == 64 and ns[0]["state"] == "online"
    print(f"  layout: {ok_layout} blocks={ns[0]['size']} kinds={len(ns[0]['items'])} importer moved={traffic.get('moved')}")
    perf_save = DEV / "write-data" / "saves" / "perf-ledger.zip"
    ticks, whole = script_tick_ms(exe, cfg, perf_save, ticks=900, runs=3)
    mean = sum(ticks) / len(ticks)
    p99 = ticks[max(0, len(ticks) // 100 - 1)]
    print(f"  script ms/tick: mean={mean:.4f} p99={p99:.4f} max={ticks[0]:.4f} (target mean < {target_ms}); whole max={whole:.3f}")
    return ok_layout and (traffic.get("moved") or 0) > 0 and mean < target_ms


def scenario_mp(exe, cfg, seed) -> bool:
    """Multiplayer: the client joins a game where the network already runs (importer/exporter traffic, a desk
    state), then acts: withdraw, deposit, mines the rack while its terminal is open, the desk is destroyed while
    open, a line dies (split). CRC forced between steps; no desync allowed, client must stay connected."""
    print("== mp (join in progress + activity)")
    save = create_save(exe, cfg, "mp", seed + 91)
    checks: dict[str, bool] = {}
    units: dict[str, str] = {}

    def check(name, cond, info=""):
        checks[name] = bool(cond)
        print(f"  {'OK ' if cond else 'FAIL'} {name} {info}", flush=True)

    def before(rcon):
        net, imp, exp = m3_setup(rcon)
        units.update(imp=imp, exp=exp, net=str(net))
        rcon.cmd(DEV_CMD + f"io {exp} filter 1 copper-plate 200")
        rcon.cmd(DEV_CMD + f"io {exp} filter 2 iron-plate")  # push: the importer next door pulls it back -> loop
        rcon.cmd(DEV_CMD + f"put {net} iron-plate 3000")
        lua(rcon, "game.surfaces[1].find_entity('steel-chest', {9.5, 0.5}).insert({name = 'coal', count = 200})")
        time.sleep(3)

    def crc(rcon):
        rcon.cmd("/sc game.force_crc()")
        time.sleep(2)

    def body(rcon):
        lua(rcon, "local p = game.players[1] p.teleport({5.5, 3}) p.clear_items_inside()")
        desk = lua(rcon, "rcon.print(game.surfaces[1].find_entity('ldg-desk', {7.5, 0.5}).unit_number)").strip()
        rjson(rcon, DEV_CMD + f"open 1 {desk}")
        crc(rcon)
        r = rjson(rcon, DEV_CMD + "withdraw 1 copper-plate stack")
        check("withdraw while io runs", r.get("moved") == 100, str(r))
        lua(rcon, "game.players[1].cursor_stack.set_stack({name = 'stone-brick', count = 40})")
        r = rjson(rcon, DEV_CMD + "deposit 1")
        check("deposit while io runs", r.get("moved") == 40, str(r))
        crc(rcon)
        mined = lua(rcon, "local p = game.players[1] local r = game.surfaces[1].find_entity('ldg-rack', {6.5, 0.5}) "
                          "rcon.print(tostring(p.mine_entity(r, true)))").strip()
        time.sleep(1)
        tagged = lua(rcon, "local inv = game.players[1].get_main_inventory() local n = 0 for i = 1, #inv do "
                           "local st = inv[i] if st.valid_for_read and st.name:find('ldg%-cartridge') and st.get_tag('ldg_id') then n = n + 1 end end "
                           "rcon.print(n)").strip()
        frame = lua(rcon, "rcon.print(game.players[1].gui.screen.ldg_desk and 1 or 0)").strip()
        ns = nets(rcon)
        check("rack mined with the terminal open: cartridges kept, terminal alive", mined == "true" and tagged == "2"
              and frame == "1" and all(not n["items"] for n in ns), f"mined={mined} tagged={tagged} frame={frame}")
        crc(rcon)
        lua(rcon, "game.surfaces[1].find_entity('ldg-desk', {7.5, 0.5}).die()")
        time.sleep(1)
        frame = lua(rcon, "rcon.print(game.players[1].gui.screen.ldg_desk and 1 or 0)").strip()
        check("desk destroyed: its terminal closes", frame == "0", f"frame={frame}")
        lua(rcon, "game.surfaces[1].find_entity('ldg-line', {3.5, 0.5}).die()")
        check("line dies: network splits", len(nets(rcon)) >= 2)
        for _ in range(3):
            crc(rcon)

    client_session(exe, cfg, save, "mp", body, locale="fr", before=before)
    return all(checks.values())


def old_mods(rev: str) -> Path:
    """Mods folder holding the mod as it was at git revision `rev` (tag or commit), for upgrade tests."""
    import shutil
    import tarfile
    import io as _io
    root = DEV / "old-mods" / rev
    if root.exists():
        shutil.rmtree(root)
    root.mkdir(parents=True)
    rel = fc.MOD_SRC.relative_to(fc.ROOT).as_posix()
    data = subprocess.run(["git", "-C", str(fc.ROOT), "archive", "--format=tar", rev, rel], capture_output=True, check=True).stdout
    with tarfile.open(fileobj=_io.BytesIO(data)) as tar:
        tar.extractall(root / "src", filter="data")
    shutil.copytree(root / "src" / rel, root / MOD_NAME)
    shutil.rmtree(root / "src")
    (root / "mod-list.json").write_text(json.dumps({"mods": [{"name": "base", "enabled": True},
                                                             {"name": MOD_NAME, "enabled": True}]}), encoding="utf-8")
    return root


def latest_schema() -> int:
    """Current storage schema = number of migrations (scripts/core/migrations.lua: one top-level function each)."""
    import re
    src = (fc.MOD_SRC / "scripts" / "core" / "migrations.lua").read_text(encoding="utf-8")
    return len(re.findall(r"(?m)^  function\(st\)", src))


def scenario_upgrade(exe, cfg, seed) -> bool:
    """A save made with an older version of the mod (git tag, --upgrade-from) loads with the current one:
    networks, items and cartridges kept, storage at the current schema, new features work on it."""
    global MODS
    rev = UPGRADE_FROM
    print(f"== upgrade (save from {rev} -> current)")
    checks: dict[str, bool] = {}

    def check(name, cond, info=""):
        checks[name] = bool(cond)
        print(f"  {'OK ' if cond else 'FAIL'} {name} {info}", flush=True)

    current, current_check = MODS, fc.MODS_DIR
    MODS = fc.MODS_DIR = old_mods(rev)  # both the server and --create (factorio_check.run) use the old mod
    try:
        save = create_save(exe, cfg, "upgrade-base", seed + 101)
        with Server(exe, cfg, save, "upgrade-old") as rcon:
            for _ in range(2):
                rcon.cmd("/sc rcon.print('ack')")
            lua(rcon, M1_LAYOUT)
            rcon.cmd(DEV_CMD + "scan")
            time.sleep(2)
            rcon.cmd(DEV_CMD + "power")
            net = nets(rcon)[0]["id"]
            rcon.cmd(DEV_CMD + f"put {net} iron-plate 1234")
            rcon.cmd(DEV_CMD + f"put {net} copper-plate 321")
            old = nets(rcon)
            old_version = mod_storage_version(rcon)
            rcon.cmd("/server-save upgrade-old")
            time.sleep(4)
    finally:
        MODS, fc.MODS_DIR = current, current_check
    old_save = DEV / "write-data" / "saves" / "upgrade-old.zip"
    check("old save written", old_save.exists(), f"schema v{old_version}")
    with Server(exe, cfg, old_save, "upgrade-new") as rcon:
        version = mod_storage_version(rcon)
        time.sleep(2)
        new = nets(rcon)
        latest = latest_schema()  # same schema (no migration between the two versions) is a valid upgrade
        check("storage at the current schema", version.isdigit() and int(version) == latest >= int(old_version),
              f"v{old_version} -> v{version} (current v{latest})")
        check("networks, items and cartridges kept", [(n["items"], n["carts"]) for n in new] == [(n["items"], n["carts"]) for n in old],
              str(new[:1]))
        imp, _ = lua(rcon, M3_LAYOUT).strip().split()
        lua(rcon, "game.surfaces[1].find_entity('steel-chest', {9.5, 0.5}).insert({name = 'coal', count = 30})")
        time.sleep(3)
        check("new features work on the old save (importer)", nets(rcon)[0]["items"].get("coal") == 30, str(nets(rcon)[0]["items"]))
    log = (DEV / "server-upgrade-new.log").read_text(encoding="utf-8", errors="replace")
    check("selftest after migration", "selftest OK" in log)
    return all(checks.values())


REFS_LAYOUT = """
local s = game.surfaces[1]
s.request_to_generate_chunks({10, 0}, 3) s.force_generate_chunk_requests()
for _, e in pairs(s.find_entities_filtered({area = {{-14, -14}, {40, 22}}})) do
  if e.valid and e.type ~= 'character' then e.destroy() end end
local tiles = {}
for x = -14, 40 do for y = -14, 22 do tiles[#tiles + 1] = {name = 'grass-1', position = {x, y}} end end
for x = 26, 38 do for y = -6, 4 do tiles[#tiles + 1] = {name = 'refined-concrete', position = {x, y}} end end
s.set_tiles(tiles)
s.destroy_decoratives({area = {{-14, -14}, {40, 22}}})
local function put(name, x, y, raise) return s.create_entity({name = name, position = {x, y}, force = 'player', raise_built = raise ~= false}) end
s.create_entity({name = 'electric-energy-interface', position = {-10, 14}, force = 'player'})
put('substation', -8, 14, false) put('substation', 10, 14, false) put('substation', 28, 14, false)
put('ldg-core', 1, 1)
put('ldg-line', 2.5, 0.5) put('ldg-line', 3.5, 0.5)
local rack = put('ldg-rack', 4.5, 0.5)
rack.get_inventory(defines.inventory.chest).insert({name = 'ldg-cartridge-t1', count = 1})
put('ldg-desk', 5.5, 0.5)
put('steel-chest', 6.5, -0.5, false) put('steel-chest', 7.5, 1.5, false)
put('ldg-importer', 6.5, 0.5) put('ldg-exporter', 7.5, 0.5)
put('accumulator', 1, 7, false) put('steel-chest', 3.5, 6.5, false) put('constant-combinator', 5.5, 6.5, false)
put('iron-chest', 7.5, 6.5, false) put('fast-inserter', 8.5, 6.5, false)
local am = put('assembling-machine-2', 11.5, 6.5, false) am.set_recipe('iron-gear-wheel') am.insert({name = 'iron-plate', count = 200}) put('roboport', 16, 7, false) put('small-lamp', 9.5, 8.5, false)
put('heat-pipe', 13.5, 2.5, false) put('heat-pipe', 14.5, 2.5, false) put('heat-pipe', 14.5, 1.5, false)
for _, p in ipairs({{28, -4}, {27, -4}, {29, -4}, {28, -5}, {28, -3}, {33, -4}, {32, -4}, {34, -4}, {33, -3}, {37, -4}, {37, -5}, {36, -4}, {27, 1}, {28, 1}, {29, 1}, {32, 0}, {32, 1}, {32, 2}, {36, 1}}) do
  s.create_entity({name = 'ldg-line', position = {p[1] + 0.5, p[2] + 0.5}, force = 'player', raise_built = true})
end
local p = game.players[1] p.teleport({0, 30}) p.character.destructible = false
rcon.print('refs layout ok')"""


def scenario_refs(exe, cfg, seed) -> bool:
    """Windowed client: reference screenshots of every block as it looks now, next to its vanilla siblings
    (day and night), for the Nano Banana asset prompts. Copied to asset-refs/ (git-ignored: vanilla art)."""
    print("== refs (asset reference screenshots)")
    save = create_save(exe, cfg, "refs", seed + 111)
    shots_dir = DEV / "client-write-data" / "script-output"
    # name, position, zoom, daytime (0 = noon, 0.5 = midnight)
    plan = [
        ("ref-01-ledger-row", "{4.5, 1}", 2.2, 0),
        ("ref-02-vanilla-row", "{8, 7}", 1.6, 0),
        ("ref-03-core", "{1.5, 1}", 4, 0),
        ("ref-04-rack-desk", "{5, 0.6}", 5, 0),
        ("ref-05-importer-exporter", "{7, 0.6}", 5, 0),
        ("ref-06-line-shapes", "{32.5, -1.5}", 2.6, 0),
        ("ref-07-vanilla-closeup", "{11.5, 6.8}", 3.5, 0),
        ("ref-08-night", "{6, 4}", 1.6, 0.5),
        ("ref-09-whole", "{10, 3}", 1, 0),
    ]
    for name, *_ in plan:
        if (shots_dir / f"{name}.png").exists():
            (shots_dir / f"{name}.png").unlink()

    def body(rcon):
        r = lua(rcon, REFS_LAYOUT).strip()
        print("  ", r)
        if r != "refs layout ok":
            raise RuntimeError(f"refs layout failed: {r}")
        rcon.cmd(DEV_CMD + "scan")
        time.sleep(3)
        for name, pos, zoom, daytime in plan:
            rcon.cmd("/sc local p = game.players[1] game.take_screenshot({player = p, by_player = p, path = '" + name + ".png', "
                     f"position = {pos}, resolution = {{1920, 1080}}, zoom = {zoom}, daytime = {daytime}, "
                     "show_gui = false, show_entity_info = false, anti_alias = true})")
            time.sleep(3)

    client_session(exe, cfg, save, "refs", body)
    out = fc.ROOT / "asset-refs" / "screens"
    out.mkdir(parents=True, exist_ok=True)
    got = []
    for name, *_ in plan:
        src = shots_dir / f"{name}.png"
        if src.exists():
            (out / src.name).write_bytes(src.read_bytes())
            got.append(name)
    print(f"  {len(got)}/{len(plan)} screenshots -> {out}")
    return len(got) == len(plan)


def scenario_art_client(exe, cfg, seed) -> bool:
    """Windowed client with the mod's own art (use --mod-src, e.g. the ledger_art selftest copy): glow overlays
    on while the network is online, gone when it is offline; screenshots day / night / offline."""
    print("== art-client (own art, glow overlays)")
    save = create_save(exe, cfg, "art-client", seed + 121)
    shots_dir = DEV / "client-write-data" / "script-output"
    shots = [("art-day", 0), ("art-night", 0.5)]
    checks: dict[str, bool] = {}

    def check(name, cond, info=""):
        checks[name] = bool(cond)
        print(f"  {'OK ' if cond else 'FAIL'} {name} {info}", flush=True)

    def overlays(rcon) -> int:
        return int(lua(rcon, "local n = 0 for _, o in pairs(rendering.get_all_objects('" + MOD_NAME + "')) do "
                             "if o.type == 'animation' then n = n + 1 end end rcon.print(n)").strip())

    def shot(rcon, name, daytime):
        rcon.cmd("/sc local p = game.players[1] game.take_screenshot({player = p, by_player = p, path = '" + name + ".png', "
                 f"position = {{4.5, 0.8}}, resolution = {{1600, 900}}, zoom = 3, daytime = {daytime}, "
                 "show_gui = false, show_entity_info = false, anti_alias = true})")
        time.sleep(3)

    def body(rcon):
        r = lua(rcon, REFS_LAYOUT).strip()
        if r != "refs layout ok":
            raise RuntimeError(f"refs layout failed: {r}")
        lua(rcon, "local s = game.surfaces[1] s.create_entity({name = 'electric-energy-interface', position = {-3, -3}, force = 'player'}) "
                  "s.create_entity({name = 'medium-electric-pole', position = {-1.5, 0.5}, force = 'player'})")
        rcon.cmd(DEV_CMD + "scan")
        time.sleep(3)
        rcon.cmd(DEV_CMD + "power")
        time.sleep(1)
        state = nets(rcon)[0]["state"]
        n_on = overlays(rcon)
        check("online: one overlay per block with art (5)", state == "online" and n_on == 5, f"state={state} overlays={n_on}")
        for name, daytime in shots:
            shot(rcon, name, daytime)
        lua(rcon, "game.surfaces[1].find_entity('electric-energy-interface', {-3, -3}).destroy()")
        time.sleep(2)
        rcon.cmd(DEV_CMD + "power")
        time.sleep(1)
        n_off = overlays(rcon)
        check("offline: overlays gone", nets(rcon)[0]["state"] != "online" and n_off == 0, f"overlays={n_off}")
        shot(rcon, "art-offline", 0.5)

    client_session(exe, cfg, save, "art-client", body)
    names = [n for n, _ in shots] + ["art-offline"]
    got = [n for n in names if (shots_dir / f"{n}.png").exists()]
    check("screenshots", len(got) == len(names), str(got))
    return all(checks.values())


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("scenario", nargs="?", default="all",
                    help="all, or one or more (comma separated) of the scenario names below")
    ap.add_argument("--seed", type=int, default=424242)
    ap.add_argument("--mod-src", type=Path, default=None, help="run with this copy of the mod folder instead of mod/<name>")
    ap.add_argument("--upgrade-from", default="m1", help="git tag or commit of the old version (upgrade scenario)")
    args = ap.parse_args()
    global UPGRADE_FROM
    UPGRADE_FROM = args.upgrade_from
    env = fc.load_env()
    if not env.get("FACTORIO_PATH"):
        print("FACTORIO_PATH missing", file=sys.stderr)
        return 2
    exe, cfg = fc.ensure_layout(Path(env["FACTORIO_PATH"]))
    global MODS
    MODS = freeze_mods()
    if args.mod_src:  # e.g. .dev/art-selftest/<name> (tools/assets/ledger_art.py selftest --keep)
        import shutil
        shutil.rmtree(MODS / MOD_NAME, ignore_errors=True)
        shutil.copytree(args.mod_src.resolve(), MODS / MOD_NAME)
        fc.MODS_DIR = MODS  # --create uses the same copy
        print(f"mod source: {args.mod_src}")
    runs = {"smoke": scenario_smoke, "existing": scenario_existing, "capture": scenario_capture,
            "mp-probe": scenario_mp_probe, "m1": scenario_m1, "m1-client": scenario_m1_client, "m2-client": scenario_m2_client, "m3": scenario_m3, "m3-client": scenario_m3_client, "m4": scenario_m4, "perf": scenario_perf, "mp": scenario_mp, "upgrade": scenario_upgrade, "refs": scenario_refs, "art-client": scenario_art_client}
    headless = ["smoke", "existing", "upgrade", "m1", "m3", "m4", "perf"]
    names = []
    for n in args.scenario.split(","):  # "all" expands to the headless set, and may be combined: all,mp
        names += headless if n == "all" else [n]
    unknown = [n for n in names if n not in runs]
    if unknown:
        print("unknown scenario(s):", unknown, "- known:", sorted(runs), file=sys.stderr)
        return 2
    results = {}
    try:
        for n in names:
            try:
                fails = len(MP_FAILS)
                results[n] = runs[n](exe, cfg, args.seed)
                if len(MP_FAILS) > fails:
                    print("  multiplayer sync FAIL:", MP_FAILS[fails:], flush=True)
                    results[n] = False
            except Exception:  # one scenario crashing must not hide the next ones
                import traceback
                traceback.print_exc()
                results[n] = False
            print(f"  -> {'OK' if results[n] else 'FAIL'}", flush=True)
    finally:
        fc.ensure_layout(Path(env["FACTORIO_PATH"]), enable_mod=True)
    print("\nRESULT:", "OK" if all(results.values()) else "FAIL", results)
    return 0 if all(results.values()) else 1


if __name__ == "__main__":
    sys.exit(main())
