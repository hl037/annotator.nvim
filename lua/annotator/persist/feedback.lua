local store = require("annotator.store")

local M = {}

---Apply pending agent feedback: a JSON file of `[{id, type}, ...]` entries,
---each transitioning an existing annotation's type. Consumes (deletes) the
---feedback file once applied so a fresh agent run doesn't double-apply.
---@param cfg table config.store
---@return integer applied count of entries successfully applied
function M.apply(cfg)
  if vim.fn.filereadable(cfg.feedback_path) == 0 then return 0 end
  local raw = vim.fn.readfile(cfg.feedback_path)
  if vim.tbl_isempty(raw) then return 0 end

  local ok, entries = pcall(vim.json.decode, table.concat(raw, "\n"))
  if not ok or type(entries) ~= "table" then
    vim.notify("annotator: invalid feedback file: " .. cfg.feedback_path, vim.log.levels.WARN)
    return 0
  end

  local applied = 0
  for _, entry in ipairs(entries) do
    local a = store.global:get(entry.id)
    if a then
      a.type = entry.type
      a.updated_at = os.time()
      applied = applied + 1
    else
      vim.notify(string.format("annotator: feedback referenced unknown id %s", tostring(entry.id)), vim.log.levels.WARN)
    end
  end

  if applied > 0 then
    local ok2, persist = pcall(require, "annotator.persist")
    if ok2 then
      persist.schedule_save(cfg)
    end
    vim.fn.delete(cfg.feedback_path)
  end

  return applied
end

return M
