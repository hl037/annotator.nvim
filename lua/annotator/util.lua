local M = {}

---Persist a mutation, if the persistence module has been wired up
---(a safe no-op before `annotator.setup()` has run, e.g. in isolated tests,
---and before activation: the store isn't loaded yet, saving would overwrite
---the file on disk with an empty one).
function M.schedule_save()
  local ok, annotator = pcall(require, "annotator")
  if not ok or not annotator.config or not annotator.active then return end
  local ok2, persist = pcall(require, "annotator.persist")
  if ok2 then
    persist.schedule_save(annotator.config.store)
  end
end

---@param name string e.g. "to_change"
---@return string e.g. "ToChange"
function M.pascal_case(name)
  local cased = name:gsub("[_%-](%l)", function(c) return c:upper() end)
  return (cased:gsub("^%l", string.upper))
end

---Resolve an `hl` config field to a highlight group name, declaring one if
---needed:
---  nil                      -> no highlight (returns nil)
---  "ExistingGroupName"      -> use as-is, don't declare
---  { ...attrs }             -> declare a group named "Annotator<Name>"
---                              (Name = pascal_case(key)) with these attrs
---  { name = "X", ...attrs } -> declare group `X` with these attributes
---@param key string used to auto-generate a group name when `hl` has none
---@param hl string|table|nil
---@return string|nil
function M.resolve_hl(key, hl)
  if hl == nil then
    return nil
  elseif type(hl) == "string" then
    return hl
  end

  local hl_def = vim.deepcopy(hl)
  local group_name = hl_def.name or ("Annotator" .. M.pascal_case(key))
  hl_def.name = nil
  vim.api.nvim_set_hl(0, group_name, hl_def)
  return group_name
end

return M
