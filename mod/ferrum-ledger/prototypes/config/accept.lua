-- Item stacks the network refuses (they stay with the player). Prototype types:
return {
  quality = "normal",
  rejected_types = {
    ["armor"] = true, ["blueprint"] = true, ["blueprint-book"] = true, ["deconstruction-item"] = true,
    ["upgrade-item"] = true, ["copy-paste-tool"] = true, ["selection-tool"] = true, ["spidertron-remote"] = true,
    ["item-with-tags"] = true, ["item-with-inventory"] = true, ["item-with-label"] = true,
    ["item-with-entity-data"] = true,
  },
}
