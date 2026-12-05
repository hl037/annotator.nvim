local types = require("annotator.types")

local M = {}

M.ns = vim.api.nvim_create_namespace("annotator")

---@type table<string, { bufnr: integer, mark_id: integer }>
M._by_id = {}

---@param bufnr integer
---@param annotation Annotation
function M.attach(bufnr, annotation)
  local type_def = types.get(annotation.type)
  local mark_id = vim.api.nvim_buf_set_extmark(bufnr, M.ns, annotation.zone.start_line - 1, 0, {
    end_row = annotation.zone.end_line,
    end_col = 0,
    hl_group = type_def and type_def.hl or nil,
    hl_eol = true,
    -- Without explicit gravity, Neovim's defaults (right_gravity=true,
    -- end_right_gravity=false) can make the start/end positions *cross*
    -- when a line strictly inside the zone is replaced in place (a
    -- same-line-count `nvim_buf_set_lines` edit deletes+reinserts that
    -- line, and both marks gravitate toward the insertion point from
    -- opposite sides). Pinning the start left and the end right keeps
    -- the zone stable across in-place edits and correctly growing/
    -- shrinking across edits outside it.
    right_gravity = false,
    end_right_gravity = true,
  })
  M._by_id[annotation.id] = { bufnr = bufnr, mark_id = mark_id }
end

---@param annotation_id string
function M.detach(annotation_id)
  local entry = M._by_id[annotation_id]
  if not entry then return end
  pcall(vim.api.nvim_buf_del_extmark, entry.bufnr, M.ns, entry.mark_id)
  M._by_id[annotation_id] = nil
end

---Delete and recreate the extmark for `annotation` at its current `zone`
---(use after the zone has been mutated, e.g. by extend/merge).
---@param bufnr integer
---@param annotation Annotation
function M.reattach(bufnr, annotation)
  M.detach(annotation.id)
  M.attach(bufnr, annotation)
end

---Recreate `annotation`'s extmark in whatever buffer it currently lives in
---(use after a change that affects its look, e.g. its type's highlight).
---No-op for an annotation with no live extmark (orphan, buffer not loaded).
---@param annotation Annotation
function M.refresh(annotation)
  local entry = M._by_id[annotation.id]
  if entry and vim.api.nvim_buf_is_valid(entry.bufnr) then
    M.reattach(entry.bufnr, annotation)
  end
end

---Read the extmark's live position and return it as a 1-indexed inclusive
---zone, or nil if the annotation has no live extmark.
---@param annotation_id string
---@return { start_line: integer, end_line: integer }|nil
function M.current_zone(annotation_id)
  local entry = M._by_id[annotation_id]
  if not entry then return nil end
  local ok, pos = pcall(vim.api.nvim_buf_get_extmark_by_id, entry.bufnr, M.ns, entry.mark_id, { details = true })
  if not ok or not pos or vim.tbl_isempty(pos) then return nil end
  local start_row, details = pos[1], pos[3]
  local end_row = details and details.end_row or start_row
  -- end_row is exclusive (end_col = 0 semantics), convert back to inclusive 1-indexed
  local end_line = (details and details.end_col == 0) and end_row or (end_row + 1)
  return { start_line = start_row + 1, end_line = end_line }
end

---Sync `annotation.zone` from its live extmark position, if any.
---@param annotation Annotation
function M.sync_zone_from_extmark(annotation)
  local zone = M.current_zone(annotation.id)
  if zone then
    annotation.zone = zone
  end
end

return M
