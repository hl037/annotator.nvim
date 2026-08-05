local M = {}

---@param a Annotation
---@return string
local function display_line(a)
  local title = a.comment ~= "" and vim.split(a.comment, "\n", { plain = true })[1] or ""
  local badge = a.state == "orphan" and " [ORPHAN]" or ""
  return string.format("[%s]%s %s (%s:%d-%d)", a.type, badge, title, a.file, a.zone.start_line, a.zone.end_line)
end
M._display_line = display_line -- exposed for tests

---@param a Annotation
---@return string[]
local function preview_lines(a)
  if a.comment == "" then return { "" } end
  return vim.split(a.comment, "\n", { plain = true })
end
M._preview_lines = preview_lines -- exposed for tests

---@param annotations Annotation[]
---@param on_choice fun(a: Annotation)
local function pick_with_telescope(annotations, on_choice)
  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values
  local telescope_actions = require("telescope.actions")
  local action_state = require("telescope.actions.state")
  local previewers = require("telescope.previewers")

  pickers.new({}, {
    prompt_title = "Annotator: relocate to",
    finder = finders.new_table({
      results = annotations,
      entry_maker = function(a)
        return {
          value = a,
          display = display_line(a),
          ordinal = display_line(a),
        }
      end,
    }),
    sorter = conf.generic_sorter({}),
    previewer = previewers.new_buffer_previewer({
      title = "Comment",
      define_preview = function(self, entry)
        vim.api.nvim_buf_set_lines(self.state.bufnr, 0, -1, false, preview_lines(entry.value))
      end,
    }),
    attach_mappings = function(prompt_bufnr, _)
      telescope_actions.select_default:replace(function()
        local selection = action_state.get_selected_entry()
        telescope_actions.close(prompt_bufnr)
        if selection then on_choice(selection.value) end
      end)
      return true
    end,
  }):find()
end

---Default picker: a floating list window (one line per annotation) beside
---a floating preview window showing the full comment of whichever entry
---the cursor is on, updated live as you navigate with `j`/`k`.
---@param annotations Annotation[]
---@param on_choice fun(a: Annotation)
local function pick_with_floating(annotations, on_choice)
  local total_width = math.min(math.floor(vim.o.columns * 0.8), 140)
  local list_width = math.floor(total_width * 0.4)
  local preview_width = total_width - list_width - 1
  local height = math.min(#annotations + 1, math.floor(vim.o.lines * 0.6))
  local row = math.floor((vim.o.lines - height) / 2)
  local col = math.floor((vim.o.columns - total_width) / 2)

  local list_buf = vim.api.nvim_create_buf(false, true)
  local lines = {}
  for i, a in ipairs(annotations) do
    lines[i] = display_line(a)
  end
  vim.api.nvim_buf_set_lines(list_buf, 0, -1, false, lines)
  vim.bo[list_buf].modifiable = false
  vim.bo[list_buf].buftype = "nofile"

  local list_win = vim.api.nvim_open_win(list_buf, true, {
    relative = "editor",
    row = row,
    col = col,
    width = list_width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = "Relocate to annotation",
  })

  local preview_buf = vim.api.nvim_create_buf(false, true)
  vim.bo[preview_buf].buftype = "nofile"
  local preview_win = vim.api.nvim_open_win(preview_buf, false, {
    relative = "editor",
    row = row,
    col = col + list_width + 1,
    width = preview_width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = "Comment preview",
  })

  local group = vim.api.nvim_create_augroup("AnnotatorRelocatePicker", { clear = true })

  local function update_preview()
    if not vim.api.nvim_win_is_valid(list_win) then return end
    local idx = vim.api.nvim_win_get_cursor(list_win)[1]
    local a = annotations[idx]
    vim.bo[preview_buf].modifiable = true
    vim.api.nvim_buf_set_lines(preview_buf, 0, -1, false, a and preview_lines(a) or {})
    vim.bo[preview_buf].modifiable = false
  end
  update_preview()

  vim.api.nvim_create_autocmd("CursorMoved", { group = group, buffer = list_buf, callback = update_preview })

  local function close()
    pcall(vim.api.nvim_del_augroup_by_name, "AnnotatorRelocatePicker")
    if vim.api.nvim_win_is_valid(preview_win) then vim.api.nvim_win_close(preview_win, true) end
    if vim.api.nvim_win_is_valid(list_win) then vim.api.nvim_win_close(list_win, true) end
  end

  vim.keymap.set("n", "<CR>", function()
    local idx = vim.api.nvim_win_get_cursor(list_win)[1]
    local a = annotations[idx]
    close()
    if a then on_choice(a) end
  end, { buffer = list_buf })
  vim.keymap.set("n", "<Esc>", close, { buffer = list_buf })
  vim.keymap.set("n", "q", close, { buffer = list_buf })
end

---Show a picker of `annotations` with a live comment preview while
---navigating, calling `on_choice(annotation)` once one is confirmed.
---Uses Telescope if available, a built-in floating list+preview otherwise.
---@param annotations Annotation[]
---@param on_choice fun(a: Annotation)
function M.pick_annotation(annotations, on_choice)
  if #annotations == 0 then
    vim.api.nvim_echo({ { "Annotator: no annotations to relocate to", "WarningMsg" } }, true, {})
    return
  end

  local ok_telescope = pcall(require, "telescope")
  if ok_telescope then
    pick_with_telescope(annotations, on_choice)
  else
    pick_with_floating(annotations, on_choice)
  end
end

return M
