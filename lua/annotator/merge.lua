local M = {}

---Nearest annotation in `relpath` whose end_line <= cursor_line, preferring
---the one with the greatest end_line (i.e. immediately preceding the cursor).
---@param store AnnotatorStore
---@param relpath string
---@param cursor_line integer
---@return Annotation|nil
function M.find_previous(store, relpath, cursor_line)
  local best = nil
  for _, a in ipairs(store:for_file(relpath)) do
    if a.zone.end_line <= cursor_line then
      if not best or a.zone.end_line > best.zone.end_line then
        best = a
      end
    end
  end
  return best
end

---Nearest annotation in `relpath` whose start_line >= cursor_line, preferring
---the one with the smallest start_line (i.e. immediately following the cursor).
---@param store AnnotatorStore
---@param relpath string
---@param cursor_line integer
---@return Annotation|nil
function M.find_next(store, relpath, cursor_line)
  local best = nil
  for _, a in ipairs(store:for_file(relpath)) do
    if a.zone.start_line >= cursor_line then
      if not best or a.zone.start_line < best.zone.start_line then
        best = a
      end
    end
  end
  return best
end

---@param a Annotation
---@param b Annotation
---@return boolean
local function zones_overlap(a, b)
  return a.zone.start_line <= b.zone.end_line and b.zone.start_line <= a.zone.end_line
end

---Find an annotation in `relpath` (other than `exclude_id`) whose zone
---overlaps `zone`.
---@param store AnnotatorStore
---@param relpath string
---@param zone { start_line: integer, end_line: integer }
---@param exclude_id string
---@return Annotation|nil
function M.find_overlapping(store, relpath, zone, exclude_id)
  for _, a in ipairs(store:for_file(relpath)) do
    if a.id ~= exclude_id and zones_overlap(a, { zone = zone }) then
      return a
    end
  end
  return nil
end

---Merge `other` into `acted`: union zone, concatenated comments, `acted`
---keeps its own type. Caller is responsible for removing `other` from the
---store and detaching its extmark.
---@param acted Annotation
---@param other Annotation
---@param separator string
---@return Annotation acted (mutated)
function M.merge(acted, other, separator)
  acted.zone.start_line = math.min(acted.zone.start_line, other.zone.start_line)
  acted.zone.end_line = math.max(acted.zone.end_line, other.zone.end_line)
  if acted.comment ~= "" and other.comment ~= "" then
    acted.comment = acted.comment .. separator .. other.comment
  else
    acted.comment = acted.comment .. other.comment
  end
  acted.updated_at = os.time()
  return acted
end

return M
