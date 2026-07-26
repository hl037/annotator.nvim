local extmarks = require("annotator.extmarks")

local M = {}

---Try to relocate `annotation` in `bufnr` using the exact-byte-match fast
---path: search for its anchor content verbatim in the current buffer text.
---One match -> relocate (recompute zone, reattach extmark, state="active").
---Zero or multiple matches -> mark "orphan" (needs manual re-anchoring).
---@param bufnr integer
---@param annotation Annotation
---@return boolean relocated
function M.try_relocate(bufnr, annotation)
  if not annotation.anchor or not annotation.anchor.content or #annotation.anchor.content == 0 then
    annotation.state = "orphan"
    return false
  end

  local anchor_text = table.concat(annotation.anchor.content, "\n")
  local buf_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local buf_text = table.concat(buf_lines, "\n")

  local first_s = buf_text:find(anchor_text, 1, true)
  if not first_s then
    annotation.state = "orphan"
    return false
  end
  local second_s = buf_text:find(anchor_text, first_s + 1, true)
  if second_s then
    annotation.state = "orphan"
    return false
  end

  -- byte offset -> 0-indexed line number of the match start
  local prefix = buf_text:sub(1, first_s - 1)
  local _, newline_count = prefix:gsub("\n", "")
  local anchor_start_line0 = newline_count

  local zone_start0 = anchor_start_line0 + annotation.anchor.zone_offset.start
  local zone_end0 = anchor_start_line0 + annotation.anchor.zone_offset["end"]

  annotation.zone = { start_line = zone_start0 + 1, end_line = zone_end0 + 1 }
  annotation.state = "active"
  annotation.updated_at = os.time()
  extmarks.reattach(bufnr, annotation)
  return true
end

return M
