local store = require("annotator.store")
local model = require("annotator.model")

local M = {}

---@class ExplorerBlock
---@field id string
---@field header_line integer 0-indexed, purely decorative (virtual text), never part of the comment
---@field body_first integer 0-indexed, first line of the editable comment body
---@field body_last integer 0-indexed, last line of the editable comment body
---@field sep_line integer 0-indexed blank separator line after the block

M.state = {
  bufnr = nil,
  winid = nil,
  target_bufnr = nil,
  target_winid = nil,
  ---@type ExplorerBlock[]
  blocks = {},
  suppress = false,
}

local ns = vim.api.nvim_create_namespace("annotator_explorer")
local BODY_INDENT = "    "

local function ensure_buffer()
  if M.state.bufnr and vim.api.nvim_buf_is_valid(M.state.bufnr) then
    return M.state.bufnr
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].swapfile = false
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].filetype = "annotator-explorer"
  M.state.bufnr = buf
  return buf
end

---@return boolean
function M.is_open()
  return M.state.winid ~= nil and vim.api.nvim_win_is_valid(M.state.winid)
end

---@param target_bufnr integer
function M.open(target_bufnr)
  if M.is_open() then return end
  local annotator = require("annotator")
  local cfg = annotator.config.explorer
  M.state.target_bufnr = target_bufnr or vim.api.nvim_get_current_buf()
  M.state.target_winid = vim.api.nvim_get_current_win()

  local buf = ensure_buffer()
  local side = cfg.position == "left" and "leftabove" or "rightbelow"
  vim.cmd(side .. " vertical " .. cfg.width .. "split")
  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(win, buf)
  M.state.winid = win

  M.render(M.state.target_bufnr)
  require("annotator.explorer.sync").attach()

  if vim.api.nvim_win_is_valid(M.state.target_winid) then
    vim.api.nvim_set_current_win(M.state.target_winid)
  end
end

function M.close()
  require("annotator.explorer.sync").detach()
  if M.is_open() then
    vim.api.nvim_win_close(M.state.winid, true)
  end
  M.state.winid = nil
end

---@param target_bufnr integer|nil
function M.toggle(target_bufnr)
  if M.is_open() then
    M.close()
  else
    M.open(target_bufnr)
  end
end

---Render all annotations of `target_bufnr` into the explorer buffer.
---@param target_bufnr integer
function M.render(target_bufnr)
  local buf = ensure_buffer()
  local relpath = model.relpath(target_bufnr)
  local annotations = store.global:for_file(relpath)

  local lines = {}
  local blocks = {}
  local virt = {}

  for _, a in ipairs(annotations) do
    local comment_lines = a.comment ~= "" and vim.split(a.comment, "\n", { plain = true }) or { "" }
    local title = comment_lines[1] or ""

    local header_line = #lines -- 0-indexed
    table.insert(lines, "")
    table.insert(virt, { header_line, string.format("[%s] %s:%d,%d", title, relpath, a.zone.start_line, a.zone.end_line) })

    local body_first = #lines
    for _, cline in ipairs(comment_lines) do
      table.insert(lines, BODY_INDENT .. cline)
    end
    local body_last = #lines - 1

    local sep_line = #lines
    table.insert(lines, "")

    table.insert(blocks, {
      id = a.id,
      header_line = header_line,
      body_first = body_first,
      body_last = body_last,
      sep_line = sep_line,
    })
  end

  M.state.suppress = true
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, v in ipairs(virt) do
    vim.api.nvim_buf_set_extmark(buf, ns, v[1], 0, {
      virt_text = { { v[2], "Comment" } },
      virt_text_pos = "overlay",
    })
  end
  M.state.blocks = blocks
  M.state.suppress = false
end

---@param annotation_id string
---@return ExplorerBlock|nil
function M.block_for(annotation_id)
  for _, b in ipairs(M.state.blocks) do
    if b.id == annotation_id then return b end
  end
  return nil
end

---@param line0 integer 0-indexed explorer buffer line
---@return ExplorerBlock|nil
function M.block_at_line(line0)
  for _, b in ipairs(M.state.blocks) do
    if line0 >= b.header_line and line0 <= b.sep_line then
      return b
    end
  end
  return nil
end

---Reconstruct the comment text for `block` from its current body lines.
---@param block ExplorerBlock
---@return string
function M.read_comment(block)
  if not M.state.bufnr then return "" end
  local body_lines = vim.api.nvim_buf_get_lines(M.state.bufnr, block.body_first, block.body_last + 1, false)
  for i, l in ipairs(body_lines) do
    body_lines[i] = l:sub(#BODY_INDENT + 1)
  end
  return table.concat(body_lines, "\n")
end

return M
