local store = require("annotator.store")
local model = require("annotator.model")
local anchor = require("annotator.anchor")
local extmarks = require("annotator.extmarks")
local types = require("annotator.types")
local merge = require("annotator.merge")
local comment = require("annotator.comment")
local undo = require("annotator.undo")
local util = require("annotator.util")

local M = {}

---Resolve the special "current buffer" value (`0`) to a concrete buffer
---number immediately. Needed because actions can run later against a
---different current buffer (e.g. `undo`/`redo` triggered from the
---explorer window) — storing/attaching against a stale `0` would then
---silently target the wrong buffer.
---@param bufnr integer
---@return integer
local function resolve_bufnr(bufnr)
  return bufnr == 0 and vim.api.nvim_get_current_buf() or bufnr
end

---@param bufnr integer
---@param cb fun(type_name: string)
local function prompt_type(bufnr, cb)
  local annotator = require("annotator")
  local style = annotator.config and annotator.config.type_menu_style or "select"
  local items = types.list()
  if #items == 0 then return end

  if style == "getchar" then
    local by_shortcut = {}
    local labels = {}
    for _, t in ipairs(items) do
      if t.shortcut then
        by_shortcut[t.shortcut] = t.name
        table.insert(labels, string.format("%s=%s", t.shortcut, t.name))
      end
    end
    vim.api.nvim_echo({ { "Annotator type? " .. table.concat(labels, "  ") .. "  <CR>=toggle explorer", "ModeMsg" } }, false, {})
    vim.cmd("redraw")

    local ok, char = pcall(vim.fn.getcharstr)
    vim.api.nvim_echo({ { "" } }, false, {}) -- clear the prompt
    if not ok then return end

    if char == "\r" then
      local ok2, explorer = pcall(require, "annotator.explorer")
      if ok2 then explorer.toggle(bufnr) end
      return
    end

    local chosen = by_shortcut[char]
    if chosen then
      cb(chosen)
    else
      vim.api.nvim_echo({ { "Annotator: no type bound to " .. vim.inspect(char) .. ", cancelled", "WarningMsg" } }, true, {})
    end
    return
  end

  vim.ui.select(items, {
    prompt = "Annotation type",
    format_item = function(t) return string.format("[%s] %s", t.shortcut or "?", t.name) end,
  }, function(choice)
    if choice then cb(choice.name) end
  end)
end

---Open the comment editor for `a` and record the edit as a single undo
---step once committed.
---@param bufnr integer
---@param a Annotation
local function open_comment_editor(bufnr, a)
  local relpath = a.file
  comment.edit_inline(a, function(new_comment)
    local before_comment = a.comment
    undo.record(function()
      store.global:update_comment(a.id, new_comment)
      undo.push_comment_change(bufnr, relpath, a.id, before_comment, new_comment)
    end)
    util.schedule_save()
  end)
end

---@param bufnr integer
---@param annotation_type string
---@param zone { start_line: integer, end_line: integer }
local function finish_create(bufnr, annotation_type, zone)
  local annotator = require("annotator")
  annotator.activate() -- first real annotation action: load the store before adding to it
  local relpath = model.relpath(bufnr)
  local created
  undo.record(function()
    local a = model.new_annotation({ file = relpath, type = annotation_type, zone = zone })
    a.anchor = anchor.build(bufnr, zone, annotator.config.anchor)
    store.global:add(a)
    extmarks.attach(bufnr, a)
    undo.push_create(bufnr, relpath, a)
    created = a
  end)
  util.schedule_save()

  local type_def = types.get(annotation_type)
  if type_def and type_def.comment_at_creation then
    open_comment_editor(bufnr, created)
  end

  return created
end

---NOTE on lazy activation: the plugin only does real work (store load,
---live tracking, relocation, persistence hooks) once `annotator.activate()`
---has run. `create` deliberately does NOT activate by itself: merely opening
---the type menu (and cancelling it) must stay free. It activates when a type
---is actually chosen (`finish_create`) or when <CR> toggles the explorer
---(`explorer.open`); every other entry point below activates on entry.

---Create an annotation at the cursor (normal mode) or over `zone` (visual
---mode, resolved by the caller before this is invoked).
---@param bufnr integer
---@param opts { type: string|nil }|nil
---@param zone { start_line: integer, end_line: integer }|nil
function M.create(bufnr, opts, zone)
  bufnr = resolve_bufnr(bufnr)
  opts = opts or {}
  zone = zone or (function()
    local line = vim.api.nvim_win_get_cursor(0)[1]
    return { start_line = line, end_line = line }
  end)()

  if opts.type then
    return finish_create(bufnr, opts.type, zone)
  end
  prompt_type(bufnr, function(chosen_type)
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
---anchor, and reattach its extmark. Records a "delete" undo primitive for
---each absorbed annotation. Assumes it is called from inside an
---`undo.record` closure.
---@param bufnr integer
---@param target Annotation
local function finalize_zone_change(bufnr, target)
  local annotator = require("annotator")
  local relpath = target.file
  local overlapped = merge.find_overlapping(store.global, relpath, target.zone, target.id)
  while overlapped do
    merge.merge(target, overlapped, annotator.config.merge.comment_separator)
    undo.push_delete(bufnr, relpath, overlapped)
    extmarks.detach(overlapped.id)
    store.global:remove(overlapped.id)
    overlapped = merge.find_overlapping(store.global, relpath, target.zone, target.id)
  end
  target.anchor = anchor.build(bufnr, target.zone, annotator.config.anchor)
  extmarks.reattach(bufnr, target)
end

---Extend the *previous* annotation's end boundary forward to the cursor.
---@param bufnr integer
function M.extend_forward(bufnr)
  require("annotator").activate()
  bufnr = resolve_bufnr(bufnr)
  local cursor_line = vim.api.nvim_win_get_cursor(0)[1]
  local relpath = model.relpath(bufnr)
  local target = merge.find_previous(store.global, relpath, cursor_line)
  if not target then return end
  if cursor_line > target.zone.end_line then
    undo.record(function()
      local before_zone, before_comment = vim.deepcopy(target.zone), target.comment
      target.zone.end_line = cursor_line
      finalize_zone_change(bufnr, target)
      undo.push_zone_change(bufnr, relpath, target.id, before_zone, target.zone)
      undo.push_comment_change(bufnr, relpath, target.id, before_comment, target.comment)
    end)
    util.schedule_save()
  end
end

---Extend the *next* annotation's start boundary backward to the cursor.
---@param bufnr integer
function M.extend_backward(bufnr)
  require("annotator").activate()
  bufnr = resolve_bufnr(bufnr)
  local cursor_line = vim.api.nvim_win_get_cursor(0)[1]
  local relpath = model.relpath(bufnr)
  local target = merge.find_next(store.global, relpath, cursor_line)
  if not target then return end
  if cursor_line < target.zone.start_line then
    undo.record(function()
      local before_zone, before_comment = vim.deepcopy(target.zone), target.comment
      target.zone.start_line = cursor_line
      finalize_zone_change(bufnr, target)
      undo.push_zone_change(bufnr, relpath, target.id, before_zone, target.zone)
      undo.push_comment_change(bufnr, relpath, target.id, before_comment, target.comment)
    end)
    util.schedule_save()
  end
end

---Find the annotation in `bufnr` whose zone contains `cursor_line`
---(annotations never overlap in the store, so at most one matches).
---Orphans are never matched: their `.zone` is a frozen last-known
---position, not a live one, so cursor-based edit/delete/shrink/extend
---would silently act on stale coordinates that may no longer correspond
---to anything related. Use `delete_by_id`/`relocate`/`relocate_to` for
---orphans instead (see :help annotator-anchors).
---@param bufnr integer
---@param cursor_line integer
---@return Annotation|nil
function M.find_at_cursor(bufnr, cursor_line)
  require("annotator").activate()
  bufnr = resolve_bufnr(bufnr)
  local relpath = model.relpath(bufnr)
  for _, a in ipairs(store.global:for_file(relpath)) do
    if a.state ~= "orphan" and a.zone.start_line <= cursor_line and cursor_line <= a.zone.end_line then
      return a
    end
  end
  return nil
end

---Shrink the annotation under the cursor by moving its start boundary
---forward (down) to the cursor line. No-op if the cursor is already at
---(or before) the start.
---@param bufnr integer
function M.shrink_forward(bufnr)
  require("annotator").activate()
  bufnr = resolve_bufnr(bufnr)
  local cursor_line = vim.api.nvim_win_get_cursor(0)[1]
  local a = M.find_at_cursor(bufnr, cursor_line)
  if not a then return end
  if cursor_line <= a.zone.start_line then return end
  local relpath = a.file
  undo.record(function()
    local before_zone = vim.deepcopy(a.zone)
    a.zone.start_line = cursor_line
    a.anchor = anchor.build(bufnr, a.zone, require("annotator").config.anchor)
    extmarks.reattach(bufnr, a)
    undo.push_zone_change(bufnr, relpath, a.id, before_zone, a.zone)
  end)
  util.schedule_save()
end

---Shrink the annotation under the cursor by moving its end boundary
---backward (up) to the cursor line. No-op if the cursor is already at (or
---after) the end.
---@param bufnr integer
function M.shrink_backward(bufnr)
  require("annotator").activate()
  bufnr = resolve_bufnr(bufnr)
  local cursor_line = vim.api.nvim_win_get_cursor(0)[1]
  local a = M.find_at_cursor(bufnr, cursor_line)
  if not a then return end
  if cursor_line >= a.zone.end_line then return end
  local relpath = a.file
  undo.record(function()
    local before_zone = vim.deepcopy(a.zone)
    a.zone.end_line = cursor_line
    a.anchor = anchor.build(bufnr, a.zone, require("annotator").config.anchor)
    extmarks.reattach(bufnr, a)
    undo.push_zone_change(bufnr, relpath, a.id, before_zone, a.zone)
  end)
  util.schedule_save()
end

---Open the comment editor for the annotation under/around the cursor.
---@param bufnr integer
function M.edit_comment(bufnr)
  require("annotator").activate()
  bufnr = resolve_bufnr(bufnr)
  local cursor_line = vim.api.nvim_win_get_cursor(0)[1]
  local a = M.find_at_cursor(bufnr, cursor_line)
  if not a then return end
  open_comment_editor(bufnr, a)
end

---Delete the annotation with `id` outright: removes it from the store and
---detaches its extmark (a no-op `pcall` inside `extmarks.detach` if it had
---none, e.g. an orphan). Unlike `delete`, this doesn't depend on cursor
---position or a live extmark, so it works for orphaned annotations too —
---e.g. from the explorer, which knows the block's id directly.
---@param id string
---@param bufnr integer buffer to (re-)attach an extmark into if this delete is later undone
---@return boolean deleted
function M.delete_by_id(id, bufnr)
  require("annotator").activate()
  bufnr = resolve_bufnr(bufnr)
  local a = store.global:get(id)
  if not a then return false end
  local relpath = a.file
  undo.record(function()
    undo.push_delete(bufnr, relpath, a)
    store.global:remove(a.id)
    extmarks.detach(a.id)
  end)
  util.schedule_save()
  return true
end

---Delete the annotation under/around the cursor. No-op if there's none
---there (or if it's an orphan with no live position at the cursor — use
---`delete_by_id` for those, e.g. from the explorer).
---@param bufnr integer
---@return boolean deleted
function M.delete(bufnr)
  require("annotator").activate()
  bufnr = resolve_bufnr(bufnr)
  local cursor_line = vim.api.nvim_win_get_cursor(0)[1]
  local a = M.find_at_cursor(bufnr, cursor_line)
  if not a then return false end
  return M.delete_by_id(a.id, bufnr)
end

---Move annotation `id` to `zone` in `bufnr`: rebuilds its anchor there,
---(re)attaches its extmark, clears any `orphan` state, and records it as
---an undoable zone change. Used both to recover an orphan (relocate it to
---where its zone actually is now) and to manually move any annotation.
---@param id string
---@param bufnr integer
---@param zone { start_line: integer, end_line: integer }
---@return boolean relocated
function M.relocate_to(id, bufnr, zone)
  require("annotator").activate()
  bufnr = resolve_bufnr(bufnr)
  local a = store.global:get(id)
  if not a then return false end
  local annotator = require("annotator")

  undo.record(function()
    local before_zone = vim.deepcopy(a.zone)
    local had_live_extmark = extmarks.current_zone(id) ~= nil
    a.zone = { start_line = zone.start_line, end_line = zone.end_line }
    a.anchor = anchor.build(bufnr, a.zone, annotator.config.anchor)
    a.state = "active"
    if had_live_extmark then
      extmarks.reattach(bufnr, a)
    else
      extmarks.attach(bufnr, a)
    end
    undo.push_zone_change(bufnr, a.file, id, before_zone, a.zone)
  end)
  util.schedule_save()
  return true
end

---Prompt (via `annotator.picker`, Telescope if available) for which of
---`bufnr`'s file's existing annotations — orphaned or not — to relocate to
---`zone` (defaults to the cursor line, or pass a visual-mode zone via
---`relocate_visual`).
---@param bufnr integer
---@param zone { start_line: integer, end_line: integer }|nil
function M.relocate(bufnr, zone)
  require("annotator").activate()
  bufnr = resolve_bufnr(bufnr)
  zone = zone or (function()
    local line = vim.api.nvim_win_get_cursor(0)[1]
    return { start_line = line, end_line = line }
  end)()

  local relpath = model.relpath(bufnr)
  local candidates = store.global:for_file(relpath)
  require("annotator.picker").pick_annotation(candidates, function(chosen)
    M.relocate_to(chosen.id, bufnr, zone)
  end)
end

---Invoked from the visual-mode `relocate` mapping after `<Esc>` has ended
---Visual mode (so '< / '> marks are valid) — see `create_visual`.
function M.relocate_visual()
  local bufnr = vim.api.nvim_get_current_buf()
  local s = vim.fn.getpos("'<")[2]
  local e = vim.fn.getpos("'>")[2]
  M.relocate(bufnr, { start_line = math.min(s, e), end_line = math.max(s, e) })
end

return M
