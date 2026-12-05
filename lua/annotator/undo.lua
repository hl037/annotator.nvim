local store = require("annotator.store")
local extmarks = require("annotator.extmarks")

local M = {}

---Primitive undo operations. Three kinds of *change* to an existing
---annotation are possible — its zone (line numbers), its comment (text),
---or its agent-feedback fields (type/comment) — plus create/delete for the
---annotation's own lifecycle:
---  { kind = "create", bufnr, relpath, id, annotation }
---  { kind = "delete", bufnr, relpath, id, annotation }
---  { kind = "zone",    bufnr, relpath, id, start_delta, end_delta }
---  { kind = "comment", bufnr, relpath, id, before, after }  -- strings
---  { kind = "fields",  id, before, after }  -- { type, comment } tables; no
---     bufnr/relpath: feedback may touch annotations of files with no buffer
---
---"zone" ops are stored as a *delta*, not an absolute before/after
---position: applying them adds/subtracts that delta from the
---annotation's current *live* extmark position (kept in sync with the
---buffer by `annotator.tracker`), rather than jumping to a position
---captured at record time. That way, if lines were inserted/deleted
---elsewhere in the buffer between the action and the undo/redo, the
---delta still lands in the right place instead of applying a stale
---absolute line number. create/delete can't do this (there's no live
---extmark for an annotation that doesn't currently exist), so they fall
---back to the absolute position captured at record time.

---@type table[][] each entry is a transaction: an ordered list of primitive ops
M._undo_stack = {}
---@type table[][]
M._redo_stack = {}

---@type table[]|nil the transaction currently being built by `record()`
local current = nil

---@param bufnr integer
---@param zone { start_line: integer, end_line: integer }
---@return boolean
local function zone_valid(bufnr, zone)
  return vim.api.nvim_buf_is_valid(bufnr)
    and zone.start_line >= 1
    and zone.start_line <= zone.end_line
    and zone.end_line <= vim.api.nvim_buf_line_count(bufnr)
end

---@param bufnr integer
---@param a Annotation
local function rebuild_anchor(bufnr, a)
  local ok_anchor, anchor = pcall(require, "annotator.anchor")
  local ok_cfg, annotator = pcall(require, "annotator")
  if ok_anchor and ok_cfg and annotator.config then
    a.anchor = anchor.build(bufnr, a.zone, annotator.config.anchor)
  end
end

---Apply one primitive op in the given direction. Returns false (and
---leaves state untouched) when the op can't be safely applied — e.g. a
---"zone"/"create"/"delete" op whose recorded line numbers no longer fit
---the buffer because its text changed since the op was recorded.
---@param op table
---@param direction "undo"|"redo"
---@return boolean applied
local function apply_op(op, direction)
  if op.kind == "create" then
    if direction == "undo" then
      store.global:remove(op.id)
      extmarks.detach(op.id)
      return true
    else
      if not zone_valid(op.bufnr, op.annotation.zone) then return false end
      local a = vim.deepcopy(op.annotation)
      store.global:add(a)
      extmarks.attach(op.bufnr, a)
      return true
    end
  elseif op.kind == "delete" then
    if direction == "undo" then
      if not zone_valid(op.bufnr, op.annotation.zone) then return false end
      local a = vim.deepcopy(op.annotation)
      store.global:add(a)
      extmarks.attach(op.bufnr, a)
      return true
    else
      store.global:remove(op.id)
      extmarks.detach(op.id)
      return true
    end
  elseif op.kind == "zone" then
    local a = store.global:get(op.id)
    local live = a and extmarks.current_zone(op.id)
    if not live then return false end
    local sign = direction == "undo" and -1 or 1
    local target_zone = {
      start_line = live.start_line + sign * op.start_delta,
      end_line = live.end_line + sign * op.end_delta,
    }
    if not zone_valid(op.bufnr, target_zone) then return false end
    a.zone = target_zone
    rebuild_anchor(op.bufnr, a)
    extmarks.reattach(op.bufnr, a)
    return true
  elseif op.kind == "comment" then
    local a = store.global:get(op.id)
    if not a then return false end
    store.global:update_comment(op.id, direction == "undo" and op.before or op.after)
    return true
  elseif op.kind == "fields" then
    local a = store.global:get(op.id)
    if not a then return false end
    store.global:update_feedback(op.id, direction == "undo" and op.before or op.after)
    -- the type drives the zone's highlight: refresh the live extmark, if any
    extmarks.refresh(a)
    return true
  end
  return false
end

---Re-render the explorer if it is open (on its own target when the
---transaction has no buffer, e.g. feedback), or auto-open it for a
---buffer-bound transaction.
---@param txn table[]
local function ensure_explorer(txn)
  local bufnr = txn[1] and txn[1].bufnr
  local ok, explorer = pcall(require, "annotator.explorer")
  if not ok then return end

  if explorer.is_open() then
    local target = explorer.state.target_bufnr
    if target and vim.api.nvim_buf_is_valid(target) and (not bufnr or target == bufnr) then
      explorer.render(target)
    end
    return
  end
  if not bufnr then return end

  local ok2, annotator = pcall(require, "annotator")
  if ok2 and annotator.config and annotator.config.explorer.auto_open then
    explorer.open(bufnr)
  end
end

---Run `fn`, collecting whatever `push_*` calls it makes into a single
---undoable transaction. Nested `record()` calls join the outer
---transaction rather than creating a separate undo step.
---@param fn fun()
function M.record(fn)
  local is_outermost = current == nil
  if is_outermost then current = {} end
  if not is_outermost then
    fn()
    return
  end

  -- `current` must never outlive this call: if `fn` (or the explorer
  -- refresh) raised and left it set, every later record() would think it
  -- is nested, and so never push an undo step nor refresh the explorer
  local txn = current
  local ok, err = pcall(fn)
  current = nil
  if #txn > 0 then
    table.insert(M._undo_stack, txn)
    M._redo_stack = {}
  end
  if not ok then error(err, 0) end
  if #txn > 0 then ensure_explorer(txn) end
end

---@param bufnr integer
---@param relpath string
---@param annotation Annotation
function M.push_create(bufnr, relpath, annotation)
  if not current then return end
  table.insert(current, { kind = "create", bufnr = bufnr, relpath = relpath, id = annotation.id, annotation = vim.deepcopy(annotation) })
end

---@param bufnr integer
---@param relpath string
---@param annotation Annotation
function M.push_delete(bufnr, relpath, annotation)
  if not current then return end
  table.insert(current, { kind = "delete", bufnr = bufnr, relpath = relpath, id = annotation.id, annotation = vim.deepcopy(annotation) })
end

---@param bufnr integer
---@param relpath string
---@param id string
---@param before { start_line: integer, end_line: integer }
---@param after { start_line: integer, end_line: integer }
function M.push_zone_change(bufnr, relpath, id, before, after)
  if not current then return end
  local start_delta = after.start_line - before.start_line
  local end_delta = after.end_line - before.end_line
  if start_delta == 0 and end_delta == 0 then return end
  table.insert(current, { kind = "zone", bufnr = bufnr, relpath = relpath, id = id, start_delta = start_delta, end_delta = end_delta })
end

---@param bufnr integer
---@param relpath string
---@param id string
---@param before string
---@param after string
function M.push_comment_change(bufnr, relpath, id, before, after)
  if not current then return end
  if before == after then return end
  table.insert(current, { kind = "comment", bufnr = bufnr, relpath = relpath, id = id, before = before, after = after })
end

---@param id string
---@param before { type: string, comment: string }
---@param after { type: string, comment: string }
function M.push_fields_change(id, before, after)
  if not current then return end
  if before.type == after.type and before.comment == after.comment then return end
  table.insert(current, { kind = "fields", id = id, before = before, after = after })
end

---@return boolean undone
function M.undo()
  local txn = table.remove(M._undo_stack)
  if not txn then return false end
  for i = #txn, 1, -1 do
    apply_op(txn[i], "undo")
  end
  table.insert(M._redo_stack, txn)
  ensure_explorer(txn)
  return true
end

---@return boolean redone
function M.redo()
  local txn = table.remove(M._redo_stack)
  if not txn then return false end
  for i = 1, #txn do
    apply_op(txn[i], "redo")
  end
  table.insert(M._undo_stack, txn)
  ensure_explorer(txn)
  return true
end

---Clear both stacks (used in tests; not needed in normal plugin usage).
function M.clear()
  M._undo_stack = {}
  M._redo_stack = {}
  current = nil
end

return M
