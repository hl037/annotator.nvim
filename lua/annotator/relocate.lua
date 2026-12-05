local extmarks = require("annotator.extmarks")
local strategies = require("annotator.relocate_strategies")

local M = {}

---Try to relocate `annotation` in `bufnr`: runs each strategy named in
---`config.relocate.strategies` in order (default `{"exact",
---"line_similarity"}`) and uses the first one that proposes a zone. On
---success, rebuilds the anchor from the buffer's *current* content at that
---zone (so a strategy that matched imperfectly, e.g. `line_similarity`,
---leaves behind an anchor that's accurate again, not the old one) and
---reattaches the extmark. If every strategy declines, marks `orphan`
---(needs manual re-anchoring — see `annotator.actions.relocate`).
---@param bufnr integer
---@param annotation Annotation
---@return boolean relocated
function M.try_relocate(bufnr, annotation)
  if not annotation.anchor or not annotation.anchor.content or #annotation.anchor.content == 0 then
    annotation.state = "orphan"
    return false
  end

  local ok, annotator = pcall(require, "annotator")
  local cfg = (ok and annotator.config and annotator.config.relocate) or {}
  local strategy_names = cfg.strategies or { "exact" }
  local strategy_opts = cfg.strategy_opts or {}

  local buf_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)

  for _, name in ipairs(strategy_names) do
    local strategy = strategies.get(name)
    if strategy then
      local zone = strategy(annotation.anchor, buf_lines, strategy_opts[name])
      if zone then
        annotation.zone = zone
        annotation.state = "active"
        annotation.updated_at = os.time()
        if ok and annotator.config then
          local anchor_mod = require("annotator.anchor")
          annotation.anchor = anchor_mod.build(bufnr, zone, annotator.config.anchor)
        end
        extmarks.reattach(bufnr, annotation)
        return true
      end
    end
  end

  annotation.state = "orphan"
  return false
end

return M
