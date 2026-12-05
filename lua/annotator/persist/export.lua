local store = require("annotator.store")
local dialogue = require("annotator.dialogue")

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

---Write the agent export file from the current in-memory store,
---overwriting the previous one. Runs only on an explicit export
---(`:AnnotatorExport`), never on save: the file is a stable snapshot the
---agent answers in (see `persist/feedback.lua`). Pending, not-yet-applied
---answers in the old file are overwritten.
---
---Only annotations the agent has something to do with are exported: those
---with some content, except the ones whose dialogue ends with an AI message
---(`>>>` not followed by a `<<<`), which wait for the user (`dialogue.lua`).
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
      if type_allowed(a.type, filter) and dialogue.exportable(a.comment) then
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
          -- one table item per line: writefile() turns a "\n" inside an item into a NUL byte
          vim.list_extend(lines, vim.split(a.comment, "\n", { plain = true }))
          table.insert(lines, "")
        end
      end
    end
  end

  if cfg.export_format ~= "json" then
    local names = {}
    for _, def in ipairs(require("annotator.types").list()) do
      table.insert(names, "`" .. def.name .. "`")
    end
    table.insert(lines, 1, "# Annotator export")
    table.insert(lines, 2, "")
    table.insert(lines, 3, "Allowed types for `[TYPE]:` " .. (#names > 0 and table.concat(names, ", ") or "(none)")
      .. ". Change a type only when relevant; any other type is rejected.")
    table.insert(lines, 4, "Answer by appending, at the end of an annotation's section, a block starting with `>>>` (a line "
      .. "`>>> text`, the message may continue on the following lines), optionally followed by `[TYPE]: <allowed type>`. "
      .. "`<<<` blocks are the user's: never write one, never edit what is above your block.")
    table.insert(lines, 5, "Only annotations waiting for you are listed (the ones whose last message is yours are left out).")
    table.insert(lines, 6, "")
  end

  local dir = vim.fn.fnamemodify(cfg.export_path, ":h")
  if vim.fn.isdirectory(dir) == 0 then
    vim.fn.mkdir(dir, "p")
  end
  vim.fn.writefile(lines, cfg.export_path)
end

return M
