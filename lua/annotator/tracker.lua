local store = require("annotator.store")
local model = require("annotator.model")
local extmarks = require("annotator.extmarks")

local M = {}

---@type table<integer, boolean> bufnr -> already attached
local attached = {}
---@type table<string, userdata> annotation id -> pending anchor-rebuild timer
local pending_rebuild = {}

---Rebuild `a`'s anchor from the buffer's current live content, debounced
---per-annotation so a burst of edits (e.g. fast typing) only rebuilds
---once things settle.
---@param bufnr integer
---@param a Annotation
local function schedule_anchor_rebuild(bufnr, a)
  local existing = pending_rebuild[a.id]
  if existing then
    existing:stop()
    existing:close()
  end

  local ok, annotator = pcall(require, "annotator")
  local debounce_ms = (ok and annotator.config and annotator.config.anchor.live_rebuild_debounce_ms) or 250

  local uv = vim.uv or vim.loop
  local timer = uv.new_timer()
  pending_rebuild[a.id] = timer
  timer:start(debounce_ms, 0, vim.schedule_wrap(function()
    timer:stop()
    timer:close()
    pending_rebuild[a.id] = nil
    if not vim.api.nvim_buf_is_valid(bufnr) then return end
    local ok2, annotator2 = pcall(require, "annotator")
    if not ok2 or not annotator2.config then return end
    local zone = extmarks.current_zone(a.id)
    if not zone then return end
    local anchor = require("annotator.anchor")
    a.anchor = anchor.build(bufnr, zone, annotator2.config.anchor)
  end))
end

---@param bufnr integer
---@param firstline integer 0-indexed, first line of the OLD edited range
---@param lastline integer 0-indexed, exclusive end of the OLD edited range
---@param new_lastline integer 0-indexed, exclusive end of the NEW edited range
local function on_lines(bufnr, firstline, lastline, new_lastline)
  local relpath = model.relpath(bufnr)
  local edited_end = math.max(lastline, new_lastline)
  for _, a in ipairs(store.global:for_file(relpath)) do
    -- the extmark already auto-adjusted to the edit; pull that live
    -- position into the cache immediately so every other read path
    -- (cursor lookup, explorer render, persistence, undo) stays accurate
    local zone = extmarks.current_zone(a.id)
    if zone then
      a.zone = zone
      local zone0_start, zone0_end = zone.start_line - 1, zone.end_line
      if firstline < zone0_end and zone0_start < edited_end then
        -- the edit touched this annotation's own lines, not just shifted
        -- it: the anchor's captured text is now stale
        schedule_anchor_rebuild(bufnr, a)
      end
    end
  end
end

---Start live-tracking `bufnr`'s annotations against buffer edits. Safe to
---call repeatedly (idempotent per buffer).
---@param bufnr integer
function M.attach(bufnr)
  if attached[bufnr] then return end
  attached[bufnr] = true

  vim.api.nvim_buf_attach(bufnr, false, {
    on_lines = function(_, buf, _, firstline, lastline, new_lastline)
      on_lines(buf, firstline, lastline, new_lastline)
    end,
    on_detach = function()
      attached[bufnr] = nil
    end,
  })
end

return M
