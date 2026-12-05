-- Regression: relocate_stale_annotations was only wired to BufReadPost and
-- skipped any annotation that already had a live extmark. BufReadPost
-- actually *does* fire for a reload too (both a manual `:e[!]` and an
-- autoread/`:checktime`-triggered external reload), so the real gap was
-- the extmark guard: an extmark can survive a reload (remapped by
-- Neovim's own line-diff heuristic) while still ending up pointing at the
-- wrong content after a larger external rewrite, and the old "skip if it
-- already has a live extmark" check would never catch that.
--
-- NOTE: an earlier fix attempt also added a BufReadCmd autocmd to catch
-- this, which was itself a regression — BufReadCmd is a *Cmd event*, and
-- registering any autocmd on it makes Neovim treat *your* callback as
-- fully responsible for reading the file, silently disabling its own
-- default file load. Do not reintroduce it.
local T = MiniTest.new_set()

local store = require("annotator.store")
local model = require("annotator.model")
local extmarks = require("annotator.extmarks")
local annotator = require("annotator")
local anchor = require("annotator.anchor")
local types = require("annotator.types")

local function make_buf(name, lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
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
      types.setup({ todo = { hl = "AnnotatorExtReloadTodo", shortcut = "t" } })
    end,
  },
})

T["setup"]["BufReadPost re-relocates an extmark left pointing at stale content"] = function()
  local bufnr = make_buf("/tmp/annotator_ext_reload_a.lua", {
    "local function foo()",
    "  local a = 1",
    "  local target = 2",
    "  return a + target",
    "end",
  })
  local zone = { start_line = 3, end_line = 3 }
  local a = model.new_annotation({ file = model.relpath(bufnr), type = "todo", zone = zone })
  a.anchor = anchor.build(bufnr, zone, { criterion = "unique_bytes", criterion_opts = { min_unique_bytes = 8 }, grow_step = 1 })
  store.global:add(a)
  extmarks.attach(bufnr, a)

  -- simulate an external tool rewriting the file (e.g. a formatter/agent),
  -- but nvim's extmark-remap heuristic leaves the extmark on the *old*
  -- line number, whose content no longer matches the anchor at all
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
    "completely",
    "different",
    "content",
    "now",
  })

  MiniTest.expect.equality(store.global:get(a.id).state, "active")

  vim.cmd("doautocmd BufReadPost")
  vim.wait(0)

  MiniTest.expect.equality(store.global:get(a.id).state, "orphan")
end

T["setup"]["FileChangedShellPost re-relocates on an external shift"] = function()
  local original = {
    "local function foo()",
    "  local a = 1",
    "  local target = 2",
    "  return a + target",
    "end",
  }
  local bufnr = make_buf("/tmp/annotator_ext_reload_b.lua", original)
  local zone = { start_line = 3, end_line = 3 }
  local a = model.new_annotation({ file = model.relpath(bufnr), type = "todo", zone = zone })
  a.anchor = anchor.build(bufnr, zone, { criterion = "unique_bytes", criterion_opts = { min_unique_bytes = 8 }, grow_step = 1 })
  store.global:add(a)
  extmarks.attach(bufnr, a)

  -- extmark gets detached (as if the diff-remap on reload dropped it) and
  -- the file now has two extra header lines above the original content
  extmarks.detach(a.id)
  local shifted = vim.list_extend({ "-- header 1", "-- header 2" }, original)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, shifted)

  vim.cmd("doautocmd FileChangedShellPost")
  vim.wait(0)

  MiniTest.expect.equality(store.global:get(a.id).state, "active")
  MiniTest.expect.equality(store.global:get(a.id).zone, { start_line = zone.start_line + 2, end_line = zone.end_line + 2 })
end

T["setup"]["a correctly-remapped extmark is left untouched (no needless relocate)"] = function()
  local bufnr = make_buf("/tmp/annotator_ext_reload_c.lua", {
    "local function foo()",
    "  local a = 1",
    "  local target = 2",
    "  return a + target",
    "end",
  })
  local zone = { start_line = 3, end_line = 3 }
  local a = model.new_annotation({ file = model.relpath(bufnr), type = "todo", zone = zone })
  a.anchor = anchor.build(bufnr, zone, { criterion = "unique_bytes", criterion_opts = { min_unique_bytes = 8 }, grow_step = 1 })
  local built_at = a.anchor.built_at
  store.global:add(a)
  extmarks.attach(bufnr, a)

  -- no actual content change at all
  vim.cmd("doautocmd BufReadPost")
  vim.wait(0)

  MiniTest.expect.equality(store.global:get(a.id).state, "active")
  -- anchor wasn't rebuilt (try_relocate never ran for it)
  MiniTest.expect.equality(store.global:get(a.id).anchor.built_at, built_at)
end

T["setup"]["opening a real file from disk still loads its content (no BufReadCmd hijack)"] = function()
  local path = "/tmp/annotator_real_open_regression.lua"
  vim.fn.writefile({ "line one", "line two", "line three" }, path)

  vim.cmd("edit " .. path)
  local bufnr = vim.api.nvim_get_current_buf()
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)

  MiniTest.expect.equality(lines, { "line one", "line two", "line three" })

  vim.cmd("bwipeout! " .. bufnr)
  vim.fn.delete(path)
end

return T
