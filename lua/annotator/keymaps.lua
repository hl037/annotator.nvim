local store = require("annotator.store")
local model = require("annotator.model")
local anchor = require("annotator.anchor")
local extmarks = require("annotator.extmarks")
local types = require("annotator.types")
local merge = require("annotator.merge")
local comment = require("annotator.comment")

local M = {}

---Persist a mutation, if the persistence module has been wired up
---(stages before persistence lands, this is a safe no-op).
local function schedule_save()
  local ok, annotator = pcall(require, "annotator")
  if not ok or not annotator.config then return end
  local ok2, persist = pcall(require, "annotator.persist")
  if ok2 then
    persist.schedule_save(annotator.config.store)
  end
end

---@param cb fun(type_name: string)
local function prompt_type(cb)
  local annotator = require("annotator")
  local style = annotator.config and annotator.config.type_menu_style or "select"
  local items = types.list()
  if #items == 0 then return end

  if style == "getchar" then
    local by_shortcut = {}
    for _, t in ipairs(items) do
      by_shortcut[t.shortcut] = t.name
    end
    local ok, char = pcall(vim.fn.getcharstr)
    if not ok then return end
    local chosen = by_shortcut[char]
    if chosen then cb(chosen) end
    return
  end

  vim.ui.select(items, {
    prompt = "Annotation type",
    format_item = function(t) return string.format("[%s] %s", t.shortcut, t.name) end,
  }, function(choice)
    if choice then cb(choice.name) end
  end)
end

---@param bufnr integer
---@param annotation_type string
---@param zone { start_line: integer, end_line: integer }
local function finish_create(bufnr, annotation_type, zone)
  local annotator = require("annotator")
  local a = model.new_annotation({
    file = model.relpath(bufnr),
    type = annotation_type,
    zone = zone,
  })
  a.anchor = anchor.build(bufnr, zone, annotator.config.anchor)
  store.global:add(a)
  extmarks.attach(bufnr, a)
  schedule_save()
  return a
end

---Create an annotation at the cursor (normal mode) or over `zone` (visual
---mode, resolved by the caller before this is invoked).
---@param bufnr integer
---@param opts { type: string|nil }|nil
---@param zone { start_line: integer, end_line: integer }|nil
function M.create(bufnr, opts, zone)
  opts = opts or {}
  zone = zone or (function()
    local line = vim.api.nvim_win_get_cursor(0)[1]
    return { start_line = line, end_line = line }
  end)()

  if opts.type then
    return finish_create(bufnr, opts.type, zone)
  end
  prompt_type(function(chosen_type)
    finish_create(bufnr, chosen_type, zone)
  end)
end

---Invoked from the visual-mode mapping after `<Esc>` has ended Visual mode
---(so '< / '> marks are valid).
---@param type_name string|nil fixed type to use; nil prompts as usual
function M.create_visual(type_name)
  local bufnr = vim.api.nvim_get_current_buf()
  local s = vim.fn.getpos("'<")[2]
  local e = vim.fn.getpos("'>")[2]
  local zone = { start_line = math.min(s, e), end_line = math.max(s, e) }
  M.create(bufnr, type_name and { type = type_name } or nil, zone)
end

---After a target annotation's zone has changed, absorb any now-overlapping
---annotations into it (chain-merges while overlaps remain), rebuild its
---anchor, and reattach its extmark.
---@param bufnr integer
---@param target Annotation
local function finalize_extend(bufnr, target)
  local annotator = require("annotator")
  local relpath = target.file
  local overlapped = merge.find_overlapping(store.global, relpath, target.zone, target.id)
  while overlapped do
    merge.merge(target, overlapped, annotator.config.merge.comment_separator)
    extmarks.detach(overlapped.id)
    store.global:remove(overlapped.id)
    overlapped = merge.find_overlapping(store.global, relpath, target.zone, target.id)
  end
  target.anchor = anchor.build(bufnr, target.zone, annotator.config.anchor)
  extmarks.reattach(bufnr, target)
  schedule_save()
end

---Extend the *previous* annotation's end boundary forward to the cursor.
---@param bufnr integer
function M.extend_forward(bufnr)
  local cursor_line = vim.api.nvim_win_get_cursor(0)[1]
  local relpath = model.relpath(bufnr)
  local target = merge.find_previous(store.global, relpath, cursor_line)
  if not target then return end
  if cursor_line > target.zone.end_line then
    target.zone.end_line = cursor_line
  end
  finalize_extend(bufnr, target)
end

---Extend the *next* annotation's start boundary backward to the cursor.
---@param bufnr integer
function M.extend_backward(bufnr)
  local cursor_line = vim.api.nvim_win_get_cursor(0)[1]
  local relpath = model.relpath(bufnr)
  local target = merge.find_next(store.global, relpath, cursor_line)
  if not target then return end
  if cursor_line < target.zone.start_line then
    target.zone.start_line = cursor_line
  end
  finalize_extend(bufnr, target)
end

---Find the annotation in `bufnr` whose zone contains `cursor_line`
---(annotations never overlap in the store, so at most one matches).
---@param bufnr integer
---@param cursor_line integer
---@return Annotation|nil
function M.find_at_cursor(bufnr, cursor_line)
  local relpath = model.relpath(bufnr)
  for _, a in ipairs(store.global:for_file(relpath)) do
    if a.zone.start_line <= cursor_line and cursor_line <= a.zone.end_line then
      return a
    end
  end
  return nil
end

---Open the comment editor for the annotation under/around the cursor.
---@param bufnr integer
function M.edit_comment(bufnr)
  local cursor_line = vim.api.nvim_win_get_cursor(0)[1]
  local a = M.find_at_cursor(bufnr, cursor_line)
  if not a then return end
  comment.edit_inline(a, function(new_comment)
    store.global:update_comment(a.id, new_comment)
    schedule_save()
  end)
end

---Install buffer-local keymaps for `bufnr` per `cfg.keymaps`.
---@param bufnr integer
---@param cfg table full annotator config
function M.setup(bufnr, cfg)
  vim.keymap.set("n", cfg.keymaps.create, function()
    M.create(bufnr)
  end, { buffer = bufnr, desc = "Annotator: create annotation" })

  vim.keymap.set("x", cfg.keymaps.create, "<Esc><Cmd>lua require('annotator.keymaps').create_visual()<CR>",
    { buffer = bufnr, desc = "Annotator: create annotation" })

  vim.keymap.set("n", cfg.keymaps.extend_forward, function()
    M.extend_forward(bufnr)
  end, { buffer = bufnr, desc = "Annotator: extend previous annotation forward" })

  vim.keymap.set("n", cfg.keymaps.extend_backward, function()
    M.extend_backward(bufnr)
  end, { buffer = bufnr, desc = "Annotator: extend next annotation backward" })

  vim.keymap.set("n", cfg.keymaps.edit_comment, function()
    M.edit_comment(bufnr)
  end, { buffer = bufnr, desc = "Annotator: edit comment" })

  -- Per-type keymaps: create an annotation of that type directly, no
  -- type-selection prompt (normal mode: cursor line, visual mode: selection).
  for name, type_def in pairs(cfg.types) do
    if type_def.keymap then
      vim.keymap.set("n", type_def.keymap, function()
        M.create(bufnr, { type = name })
      end, { buffer = bufnr, desc = "Annotator: create " .. name })

      vim.keymap.set("x", type_def.keymap,
        ("<Esc><Cmd>lua require('annotator.keymaps').create_visual(%q)<CR>"):format(name),
        { buffer = bufnr, desc = "Annotator: create " .. name })
    end
  end
end

return M
