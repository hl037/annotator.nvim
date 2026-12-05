local M = {}

---@class Anchor
---@field content string[]
---@field zone_offset { start: integer, ["end"]: integer }
---@field confidence "normal"|"low"
---@field criterion string
---@field criterion_opts table
---@field built_at integer

---@class Annotation
---@field id string
---@field file string
---@field type string
---@field state "active"|"orphan"|"handled"|"dismissed"
---@field comment string the whole dialogue: the user's comment, then `>>>` / `<<<` blocks (see dialogue.lua)
---@field zone { start_line: integer, end_line: integer }
---@field anchor Anchor|nil
---@field created_at integer
---@field updated_at integer

local id_counter = 0

---@return string
function M.new_id()
  id_counter = id_counter + 1
  return string.format("a_%x%06x%x", os.time(), math.random(0, 0xffffff), id_counter)
end

---@param bufnr integer
---@return string
function M.relpath(bufnr)
  local name = vim.api.nvim_buf_get_name(bufnr)
  local rel = vim.fn.fnamemodify(name, ":.")
  return (rel:gsub("\\", "/"))
end

---@param opts { file: string, type: string, zone: table, comment: string|nil }
---@return Annotation
function M.new_annotation(opts)
  local now = os.time()
  return {
    id = M.new_id(),
    file = opts.file,
    type = opts.type,
    state = "active",
    comment = opts.comment or "",
    zone = { start_line = opts.zone.start_line, end_line = opts.zone.end_line },
    anchor = nil,
    created_at = now,
    updated_at = now,
  }
end

return M
