local T = MiniTest.new_set()

local picker = require("annotator.picker")
local model = require("annotator.model")

T["_display_line() includes type, title, file:range"] = function()
  local a = model.new_annotation({ file = "foo.lua", type = "todo", zone = { start_line = 3, end_line = 5 } })
  a.comment = "fix this\nmore detail"
  local line = picker._display_line(a)
  MiniTest.expect.equality(line:find("todo", 1, true) ~= nil, true)
  MiniTest.expect.equality(line:find("fix this", 1, true) ~= nil, true)
  MiniTest.expect.equality(line:find("foo.lua:3-5", 1, true) ~= nil, true)
  MiniTest.expect.equality(line:find("[ORPHAN]", 1, true), nil)
end

T["_display_line() flags an orphan"] = function()
  local a = model.new_annotation({ file = "foo.lua", type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.state = "orphan"
  local line = picker._display_line(a)
  MiniTest.expect.equality(line:find("[ORPHAN]", 1, true) ~= nil, true)
end

T["_preview_lines() splits a multi-line comment"] = function()
  local a = model.new_annotation({ file = "foo.lua", type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "line one\nline two\nline three"
  MiniTest.expect.equality(picker._preview_lines(a), { "line one", "line two", "line three" })
end

T["_preview_lines() returns a single empty line for an empty comment"] = function()
  local a = model.new_annotation({ file = "foo.lua", type = "todo", zone = { start_line = 1, end_line = 1 } })
  MiniTest.expect.equality(picker._preview_lines(a), { "" })
end

T["pick_annotation() warns and does not call on_choice when there are no candidates"] = function()
  local warned = false
  local orig_echo = vim.api.nvim_echo
  vim.api.nvim_echo = function(chunks)
    if chunks[1][1]:find("no annotations", 1, true) then warned = true end
  end
  local called = false
  picker.pick_annotation({}, function() called = true end)
  vim.api.nvim_echo = orig_echo

  MiniTest.expect.equality(warned, true)
  MiniTest.expect.equality(called, false)
end

local telescope_modules = {
  "telescope",
  "telescope.pickers",
  "telescope.finders",
  "telescope.config",
  "telescope.actions",
  "telescope.actions.state",
  "telescope.previewers",
}

---Stub out `telescope.*` for the duration of `fn()`, guaranteeing full
---cleanup of `package.loaded`/`package.preload` afterward even if `fn()`
---errors (an uncaught error would otherwise abort the test function
---early and leak the stubs into later, unrelated tests).
---@param fn fun(): boolean used_telescope
local function with_telescope_stub(fn)
  package.loaded["telescope"] = { dummy = true }
  local used_telescope = false
  package.preload["telescope.pickers"] = function()
    used_telescope = true
    return { new = function() return { find = function() end } end }
  end
  package.preload["telescope.finders"] = function() return { new_table = function() return {} end } end
  package.preload["telescope.config"] = function() return { values = { generic_sorter = function() return {} end } } end
  package.preload["telescope.actions"] = function() return { select_default = { replace = function() end } } end
  package.preload["telescope.actions.state"] = function() return {} end
  package.preload["telescope.previewers"] = function() return { new_buffer_previewer = function() return {} end } end

  local ok, err = pcall(fn)

  for _, name in ipairs(telescope_modules) do
    package.loaded[name] = nil
    package.preload[name] = nil
  end

  if not ok then error(err) end
  return used_telescope
end

T["pick_annotation() uses telescope when available"] = function()
  local a = model.new_annotation({ file = "foo.lua", type = "todo", zone = { start_line = 1, end_line = 1 } })
  local used_telescope = with_telescope_stub(function()
    picker.pick_annotation({ a }, function() end)
  end)

  MiniTest.expect.equality(used_telescope, true)
end

T["pick_annotation() falls back to the floating picker when telescope is unavailable"] = function()
  local a = model.new_annotation({ file = "foo.lua", type = "todo", zone = { start_line = 1, end_line = 1 } })
  picker.pick_annotation({ a }, function() end)

  -- the floating picker opened two windows; close them so the test doesn't
  -- leak floating windows into later tests
  local closed = 0
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local cfg = vim.api.nvim_win_get_config(win)
    if cfg.relative ~= "" then
      vim.api.nvim_win_close(win, true)
      closed = closed + 1
    end
  end
  MiniTest.expect.equality(closed, 2)
end

return T
