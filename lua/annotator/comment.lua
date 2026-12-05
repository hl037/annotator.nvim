local M = {}

---Open a floating scratch buffer pre-filled with `annotation.comment`.
---Leaving the window (or leaving Insert mode) commits the edited text back
---via `on_change(new_comment)`.
---@param annotation Annotation
---@param on_change fun(new_comment: string)
function M.edit_inline(annotation, on_change)
  local origin_win = vim.api.nvim_get_current_win()
  local origin_mode = vim.api.nvim_get_mode().mode

  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].swapfile = false

  local lines = annotation.comment ~= "" and vim.split(annotation.comment, "\n", { plain = true }) or { "" }
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)

  local width = math.min(60, math.max(vim.o.columns - 4, 20))
  local height = math.min(10, math.max(vim.o.lines - 4, 3))
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "cursor",
    row = 1,
    col = 0,
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = "Annotator comment",
  })

  local committed = false
  local function commit()
    if committed or not vim.api.nvim_buf_is_valid(buf) then return end
    committed = true
    local cur_lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    on_change(table.concat(cur_lines, "\n"))
  end

  -- Restore whatever window/mode was active before the popup opened, so
  -- e.g. finishing a comment started from Insert mode drops you back into
  -- Insert mode (not left stuck in Normal in the popup's wake).
  local function restore_origin_mode()
    if vim.api.nvim_get_mode().mode:match("^i") then
      vim.cmd("stopinsert")
    end
    if vim.api.nvim_win_is_valid(origin_win) then
      vim.api.nvim_set_current_win(origin_win)
    end
    if origin_mode:match("^i") then
      vim.schedule(function() vim.cmd("startinsert") end)
    end
  end

  local group = vim.api.nvim_create_augroup("AnnotatorCommentEdit_" .. buf, { clear = true })
  vim.api.nvim_create_autocmd("BufLeave", {
    buffer = buf,
    group = group,
    once = true,
    callback = function()
      commit()
      vim.schedule(function()
        if vim.api.nvim_win_is_valid(win) then
          vim.api.nvim_win_close(win, true)
        end
        restore_origin_mode()
      end)
    end,
  })
  vim.api.nvim_create_autocmd("InsertLeave", {
    buffer = buf,
    group = group,
    callback = commit,
  })

  local function close_and_commit()
    commit()
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
    restore_origin_mode()
  end
  vim.keymap.set({ "n", "i" }, "<C-c>", close_and_commit, { buffer = buf })

  return { bufnr = buf, winid = win }
end

return M
