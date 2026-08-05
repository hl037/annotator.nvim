local util = require("annotator.util")

local M = {}

---@class AnnotationTypeDef
---@field name string
---@field hl string|nil resolved highlight group name, or nil for no highlight
---@field shortcut string|nil
---@field keymap string|nil
---@field comment_at_creation boolean|nil

---@type table<string, AnnotationTypeDef>
M.registry = {}

---@param types_cfg table<string, table>
function M.setup(types_cfg)
  M.registry = {}
  for name, def in pairs(types_cfg) do
    M.registry[name] = {
      name = name,
      hl = util.resolve_hl(name, def.hl),
      shortcut = def.shortcut,
      keymap = def.keymap,
      comment_at_creation = def.comment_at_creation,
    }
  end
end

---@param name string
---@return AnnotationTypeDef|nil
function M.get(name)
  return M.registry[name]
end

---@return AnnotationTypeDef[]
function M.list()
  local items = {}
  for _, def in pairs(M.registry) do
    table.insert(items, def)
  end
  table.sort(items, function(a, b) return a.name < b.name end)
  return items
end

return M
