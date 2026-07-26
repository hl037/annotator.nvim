local store = require("annotator.store")

local M = {}

M._timer = nil

---@param path string
local function ensure_parent_dir(path)
  local dir = vim.fn.fnamemodify(path, ":h")
  if vim.fn.isdirectory(dir) == 0 then
    vim.fn.mkdir(dir, "p")
  end
end

---Load the store file into `store.global`, tolerant of a missing or
---corrupt file (warns and leaves the in-memory store untouched/empty).
---@param cfg table config.store
function M.load(cfg)
  if vim.fn.filereadable(cfg.path) == 0 then return end
  local raw = vim.fn.readfile(cfg.path)
  if vim.tbl_isempty(raw) then return end
  local ok, decoded = pcall(vim.json.decode, table.concat(raw, "\n"))
  if not ok then
    vim.notify("annotator: failed to parse store file, starting empty: " .. cfg.path, vim.log.levels.WARN)
    return
  end
  store.global:load_from_json(decoded)
end

---Write the store to disk immediately and regenerate the agent export file.
---@param cfg table config.store
function M.save_now(cfg)
  ensure_parent_dir(cfg.path)
  local encoded = vim.json.encode(store.global:to_json())
  vim.fn.writefile(vim.split(encoded, "\n", { plain = true }), cfg.path)
  require("annotator.persist.export").regenerate(cfg)
end

---Debounced save: coalesces rapid mutations into a single disk write.
---@param cfg table config.store
function M.schedule_save(cfg)
  if M._timer then
    M._timer:stop()
    M._timer:close()
    M._timer = nil
  end
  local uv = vim.uv or vim.loop
  M._timer = uv.new_timer()
  M._timer:start(cfg.debounce_ms, 0, vim.schedule_wrap(function()
    M.save_now(cfg)
  end))
end

return M
