local M = {}

---@class AnnotationTypeDef
---@field hl string
---@field shortcut string

---@type table<string, AnnotationTypeDef>
M.registry = {}

local fallback_hl_links = {
  todo = "Todo",
  question = "DiagnosticWarn",
  reviewed = "DiagnosticOk",
  handled = "Comment",
}

---@param types_cfg table<string, AnnotationTypeDef>
function M.setup(types_cfg)
  M.registry = {}
  for name, def in pairs(types_cfg) do
    M.registry[name] = { name = name, hl = def.hl, shortcut = def.shortcut }
    local ok = pcall(vim.api.nvim_get_hl, 0, { name = def.hl })
    if not ok or vim.tbl_isempty(vim.api.nvim_get_hl(0, { name = def.hl })) then
      vim.api.nvim_set_hl(0, def.hl, { link = fallback_hl_links[name] or "Comment", default = true })
    end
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
