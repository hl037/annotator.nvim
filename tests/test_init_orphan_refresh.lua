-- Regression: relocate_stale_annotations (run on BufReadPost) mutates an
-- annotation's `state` (e.g. to "orphan") directly, bypassing the
-- undo.record pipeline that normally triggers an explorer re-render on
-- any mutation. Without an explicit re-render call there, an explorer
-- already open when the buffer gets (re)loaded kept showing stale
-- content — cursor-based sync still "found" the annotation correctly
-- (it re-reads the store fresh every time), but the rendered virt_text
-- badge/highlight never updated to reflect the new orphan state.
local T = MiniTest.new_set()

local explorer = require("annotator.explorer")
local store = require("annotator.store")
local model = require("annotator.model")
local extmarks = require("annotator.extmarks")
local annotator = require("annotator")

local function make_buf(name)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "one", "two", "three", "four" })
  vim.api.nvim_buf_set_name(bufnr, name)
  vim.api.nvim_set_current_buf(bufnr)
  return bufnr
end

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      annotator.setup({ explorer = { auto_open = false } })
      annotator.activate() -- the lazy plugin: switch it on, these tests exercise its live behavior
      store.global = store.Store.new()
      require("annotator.undo").clear()
    end,
    post_case = function()
      explorer.close()
    end,
  },
})

T["setup"]["explorer re-renders the orphan badge after BufReadPost marks an annotation orphan"] = function()
  local bufnr = make_buf("/tmp/annotator_init_orphan_a.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 2, end_line = 2 } })
  a.comment = "will go orphan"
  -- an anchor that won't match anything in the buffer once it's replaced,
  -- so try_relocate is guaranteed to fail and mark it orphan
  a.anchor = { content = { "this text will never appear in the buffer" }, zone_offset = { start = 0, ["end"] = 0 },
    confidence = "normal", criterion = "unique_bytes", criterion_opts = {}, built_at = os.time() }
  store.global:add(a)
  extmarks.attach(bufnr, a)

  explorer.open(bufnr)
  -- confirm it does NOT show the orphan badge yet (still "active")
  local marks = vim.api.nvim_buf_get_extmarks(explorer.state.bufnr, -1, 0, -1, { details = true })
  MiniTest.expect.equality(marks[1][4].virt_text[1][1]:find("[ORPHAN]", 1, true), nil)

  -- simulate losing the live extmark (e.g. the session's buffer state is
  -- gone) and reloading the file, triggering BufReadPost
  extmarks.detach(a.id)
  vim.cmd("doautocmd BufReadPost")
  vim.wait(0) -- flush the vim.schedule()d relocation callback

  MiniTest.expect.equality(store.global:get(a.id).state, "orphan")

  marks = vim.api.nvim_buf_get_extmarks(explorer.state.bufnr, -1, 0, -1, { details = true })
  MiniTest.expect.equality(marks[1][4].virt_text[1][1]:find("[ORPHAN]", 1, true) ~= nil, true)
end

return T
