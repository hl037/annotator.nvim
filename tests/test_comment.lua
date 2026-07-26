local T = MiniTest.new_set()

local comment = require("annotator.comment")
local model = require("annotator.model")

T["edit_inline() commits edited text on BufLeave"] = function()
  local a = model.new_annotation({ file = "f", type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "original"
  local original_win = vim.api.nvim_get_current_win()

  local received
  local handles = comment.edit_inline(a, function(new_comment)
    received = new_comment
  end)

  vim.api.nvim_buf_set_lines(handles.bufnr, 0, -1, false, { "edited line 1", "edited line 2" })
  -- leaving the float's buffer triggers BufLeave -> commit
  vim.api.nvim_set_current_win(original_win)

  MiniTest.expect.equality(received, "edited line 1\nedited line 2")
end

T["edit_inline() pre-fills the float with the existing comment"] = function()
  local a = model.new_annotation({ file = "f", type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "line one\nline two"
  local handles = comment.edit_inline(a, function() end)
  local lines = vim.api.nvim_buf_get_lines(handles.bufnr, 0, -1, false)
  MiniTest.expect.equality(lines, { "line one", "line two" })
  vim.api.nvim_win_close(handles.winid, true)
end

return T
