local T = MiniTest.new_set()

local tracker = require("annotator.tracker")
local actions = require("annotator.actions")
local undo = require("annotator.undo")
local store = require("annotator.store")
local model = require("annotator.model")
local extmarks = require("annotator.extmarks")
local annotator = require("annotator")

local sample = {
  "local function foo()", -- 1
  "  local a = 1", -- 2
  "  local b = 2", -- 3
  "  local c = 3", -- 4
  "  local d = 4", -- 5
  "  return a + b + c + d", -- 6
  "end", -- 7
}

local function make_buf(name)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, sample)
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_buf_set_name(bufnr, name)
  vim.api.nvim_set_current_buf(bufnr)
  tracker.attach(bufnr)
  return bufnr
end

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      annotator.setup({
        anchor = { criterion_opts = { min_unique_bytes = 8 }, live_rebuild_debounce_ms = 20 },
        explorer = { auto_open = false }, -- these tests don't exercise the explorer
      })
      store.global = store.Store.new()
      undo.clear()
    end,
  },
})

T["setup"]["inserting lines above an annotation live-syncs its cached zone"] = function()
  local bufnr = make_buf("/tmp/annotator_tracker_a.lua")
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 3, end_line = 3 })
  MiniTest.expect.equality(a.zone, { start_line = 3, end_line = 3 })

  vim.api.nvim_buf_set_lines(bufnr, 0, 0, false, { "-- header 1", "-- header 2" })

  MiniTest.expect.equality(a.zone, { start_line = 5, end_line = 5 })
  MiniTest.expect.equality(store.global:get(a.id).zone, { start_line = 5, end_line = 5 })
end

T["setup"]["deleting lines above an annotation live-syncs its cached zone"] = function()
  local bufnr = make_buf("/tmp/annotator_tracker_b.lua")
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 5, end_line = 5 })

  vim.api.nvim_buf_set_lines(bufnr, 0, 2, false, {})

  MiniTest.expect.equality(a.zone, { start_line = 3, end_line = 3 })
end

T["setup"]["editing text inside the zone schedules an anchor rebuild"] = function()
  local bufnr = make_buf("/tmp/annotator_tracker_c.lua")
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 2 })
  local original_anchor_content = vim.deepcopy(a.anchor.content)

  vim.api.nvim_buf_set_lines(bufnr, 1, 2, false, { "  local a = 999999999" })

  vim.wait(200, function()
    return not vim.deep_equal(a.anchor.content, original_anchor_content)
  end, 10)

  MiniTest.expect.equality(vim.deep_equal(a.anchor.content, original_anchor_content), false)
end

T["setup"]["editing text outside the zone does not rebuild its anchor"] = function()
  local bufnr = make_buf("/tmp/annotator_tracker_d.lua")
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 5, end_line = 5 })
  local original_anchor_content = vim.deepcopy(a.anchor.content)

  vim.api.nvim_buf_set_lines(bufnr, 1, 2, false, { "  local a = 999999999" })
  vim.wait(60) -- let any (unwanted) debounced rebuild have a chance to fire

  MiniTest.expect.equality(a.anchor.content, original_anchor_content)
end

T["setup"]["undo() of a shrink correctly rides along an edit that happened above it"] = function()
  local bufnr = make_buf("/tmp/annotator_tracker_e.lua")
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 6 })

  -- shrink the end boundary from 6 down to 4
  vim.api.nvim_win_set_cursor(0, { 4, 0 })
  actions.shrink_backward(bufnr)
  MiniTest.expect.equality(store.global:get(a.id).zone, { start_line = 2, end_line = 4 })

  -- an unrelated edit happens *outside* annotator: two lines inserted above
  vim.api.nvim_buf_set_lines(bufnr, 0, 0, false, { "-- inserted 1", "-- inserted 2" })
  MiniTest.expect.equality(store.global:get(a.id).zone, { start_line = 4, end_line = 6 })

  -- undoing the shrink should restore the *logical* pre-shrink end boundary
  -- (6 - 4 = 2 lines were shrunk off), now correctly offset by the +2 insert,
  -- i.e. end_line = 6 + 2 = 8 — not the stale absolute "6" from record time
  undo.undo()
  MiniTest.expect.equality(store.global:get(a.id).zone, { start_line = 4, end_line = 8 })
end

T["setup"]["undo() ignores the change when the edit removed the annotation's extmark region entirely"] = function()
  local bufnr = make_buf("/tmp/annotator_tracker_f.lua")
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 6 })
  vim.api.nvim_win_set_cursor(0, { 4, 0 })
  actions.shrink_backward(bufnr)

  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "only one line left" })

  local ok = undo.undo()
  MiniTest.expect.equality(ok, true) -- undo() itself doesn't error
  MiniTest.expect.equality(store.global:get(a.id) ~= nil, true) -- annotation still exists, just not repositioned
end

return T
