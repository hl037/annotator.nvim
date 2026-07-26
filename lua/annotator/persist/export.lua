local store = require("annotator.store")

local M = {}

---@param annotation_type string
---@param filter string[]|nil
---@return boolean
local function type_allowed(annotation_type, filter)
  if not filter or vim.tbl_isempty(filter) then return true end
  for _, t in ipairs(filter) do
    if t == annotation_type then return true end
  end
  return false
end

---Regenerate the agent export file from the current in-memory store.
---@param cfg table config.store
---@param opts { types: string[]|nil }|nil overrides `cfg.export_types` when given
function M.regenerate(cfg, opts)
  opts = opts or {}
  local filter = opts.types or cfg.export_types
  local lines = {}

  local relpaths = {}
  for relpath in pairs(store.global:all_by_file()) do
    table.insert(relpaths, relpath)
  end
  table.sort(relpaths)

  for _, relpath in ipairs(relpaths) do
    for _, a in ipairs(store.global:for_file(relpath)) do
      if type_allowed(a.type, filter) then
        if cfg.export_format == "json" then
          table.insert(lines, vim.json.encode({
            id = a.id,
            type = a.type,
            state = a.state,
            file = relpath,
            start_line = a.zone.start_line,
            end_line = a.zone.end_line,
            comment = a.comment,
          }))
        else
          table.insert(lines, string.format("## [%s] %s (%s:%d-%d)", a.id, a.type, relpath, a.zone.start_line, a.zone.end_line))
          table.insert(lines, "")
          table.insert(lines, a.comment)
          table.insert(lines, "")
        end
      end
    end
  end

  local dir = vim.fn.fnamemodify(cfg.export_path, ":h")
  if vim.fn.isdirectory(dir) == 0 then
    vim.fn.mkdir(dir, "p")
  end
  vim.fn.writefile(lines, cfg.export_path)
end

return M
