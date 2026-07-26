local criteria = require("annotator.anchor.criteria")
local ceiling = require("annotator.anchor.ceiling")

local M = {}

---Build an Anchor for the given zone by growing context outward until the
---configured stop criterion is satisfied, never past the enclosing
---treesitter node (if available).
---@param bufnr integer
---@param zone { start_line: integer, end_line: integer } 1-indexed inclusive
---@param anchor_cfg table config.anchor
---@return Anchor
function M.build(bufnr, zone, anchor_cfg)
  local criterion = criteria.get(anchor_cfg.criterion)
  assert(criterion, "annotator: unknown anchor criterion '" .. tostring(anchor_cfg.criterion) .. "'")

  local orig_lo = zone.start_line - 1 -- 0-indexed inclusive
  local orig_hi = zone.end_line - 1 -- 0-indexed inclusive

  local node_range = ceiling.enclosing_node_range(bufnr, orig_lo, orig_hi + 1, anchor_cfg.ceiling_node_types)
  local buf_last_line = vim.api.nvim_buf_line_count(bufnr) - 1
  local ceil_lo = node_range and node_range.start or 0
  local ceil_hi = node_range and node_range["end"] or buf_last_line

  local lo, hi = orig_lo, orig_hi
  local grow_step = math.max(anchor_cfg.grow_step or 1, 1)
  local confidence = "normal"

  local function current_lines()
    return vim.api.nvim_buf_get_lines(bufnr, lo, hi + 1, false)
  end

  while not criterion(current_lines(), anchor_cfg.criterion_opts) do
    local grew = false
    for _ = 1, grow_step do
      if lo > ceil_lo then
        lo = lo - 1
        grew = true
      end
    end
    for _ = 1, grow_step do
      if hi < ceil_hi then
        hi = hi + 1
        grew = true
      end
    end
    if not grew then
      confidence = "low"
      break
    end
  end

  local content = current_lines()
  local zone_offset_start = orig_lo - lo
  local zone_offset_end = zone_offset_start + (orig_hi - orig_lo)

  return {
    content = content,
    zone_offset = { start = zone_offset_start, ["end"] = zone_offset_end },
    confidence = confidence,
    criterion = anchor_cfg.criterion,
    criterion_opts = anchor_cfg.criterion_opts,
    built_at = os.time(),
  }
end

return M
