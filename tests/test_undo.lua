local T = MiniTest.new_set()

local undo = require("annotator.undo")
local store = require("annotator.store")
local model = require("annotator.model")
local extmarks = require("annotator.extmarks")

local function make_buf(lines, name)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.api.nvim_buf_set_name(bufnr, name)
  return bufnr
end

local sample = { "one", "two", "three", "four", "five" }

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      store.global = store.Store.new()
      undo.clear()
    end,
  },
})

T["setup"]["undo() with an empty stack is a no-op, returns false"] = function()
  MiniTest.expect.equality(undo.undo(), false)
end

T["setup"]["redo() with an empty stack is a no-op, returns false"] = function()
  MiniTest.expect.equality(undo.redo(), false)
end

T["setup"]["push_create()/undo()/redo() round-trips a create"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_undo_a.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })

  undo.record(function()
    store.global:add(a)
    extmarks.attach(bufnr, a)
    undo.push_create(bufnr, relpath, a)
  end)

  MiniTest.expect.equality(#store.global:for_file(relpath), 1)
  MiniTest.expect.equality(undo.undo(), true)
  MiniTest.expect.equality(store.global:get(a.id), nil)
  MiniTest.expect.equality(extmarks.current_zone(a.id), nil)

  MiniTest.expect.equality(undo.redo(), true)
  local restored = store.global:for_file(relpath)[1]
  MiniTest.expect.equality(restored.id, a.id)
  MiniTest.expect.equality(extmarks.current_zone(a.id), { start_line = 1, end_line = 1 })
end

T["setup"]["push_delete()/undo()/redo() round-trips a delete"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_undo_b.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 2, end_line = 2 } })
  store.global:add(a)
  extmarks.attach(bufnr, a)

  undo.record(function()
    undo.push_delete(bufnr, relpath, a)
    store.global:remove(a.id)
    extmarks.detach(a.id)
  end)
  MiniTest.expect.equality(store.global:get(a.id), nil)

  undo.undo()
  MiniTest.expect.equality(store.global:for_file(relpath)[1].id, a.id)
  MiniTest.expect.equality(extmarks.current_zone(a.id), { start_line = 2, end_line = 2 })

  undo.redo()
  MiniTest.expect.equality(store.global:get(a.id), nil)
end

T["setup"]["push_zone_change() is a no-op entry when before == after"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_undo_c.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 2, end_line = 2 } })
  store.global:add(a)

  undo.record(function()
    undo.push_zone_change(bufnr, relpath, a.id, { start_line = 2, end_line = 2 }, { start_line = 2, end_line = 2 })
  end)
  -- nothing was pushed, so there's nothing to undo
  MiniTest.expect.equality(undo.undo(), false)
end

T["setup"]["push_comment_change()/undo()/redo() round-trips a comment edit"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_undo_d.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "before"
  store.global:add(a)

  undo.record(function()
    store.global:update_comment(a.id, "after")
    undo.push_comment_change(bufnr, relpath, a.id, "before", "after")
  end)
  MiniTest.expect.equality(store.global:get(a.id).comment, "after")

  undo.undo()
  MiniTest.expect.equality(store.global:get(a.id).comment, "before")

  undo.redo()
  MiniTest.expect.equality(store.global:get(a.id).comment, "after")
end

T["setup"]["record() groups multiple pushes into one undo step"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_undo_e.lua")
  local relpath = model.relpath(bufnr)
  local kept = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 2 } })
  local absorbed = model.new_annotation({ file = relpath, type = "question", zone = { start_line = 4, end_line = 5 } })
  store.global:add(kept)
  store.global:add(absorbed)
  extmarks.attach(bufnr, kept)
  extmarks.attach(bufnr, absorbed)

  -- simulate a merge: kept's zone grows to absorb `absorbed`, which gets deleted
  undo.record(function()
    undo.push_zone_change(bufnr, relpath, kept.id, { start_line = 1, end_line = 2 }, { start_line = 1, end_line = 5 })
    undo.push_delete(bufnr, relpath, absorbed)
    kept.zone = { start_line = 1, end_line = 5 }
    extmarks.reattach(bufnr, kept) -- real code always reattaches after mutating .zone
    store.global:remove(absorbed.id)
    extmarks.detach(absorbed.id)
  end)

  MiniTest.expect.equality(#store.global:for_file(relpath), 1)

  -- one undo() reverts BOTH the zone change and the resurrection of `absorbed`
  undo.undo()
  MiniTest.expect.equality(#store.global:for_file(relpath), 2)
  MiniTest.expect.equality(store.global:get(kept.id).zone, { start_line = 1, end_line = 2 })
  MiniTest.expect.equality(store.global:get(absorbed.id) ~= nil, true)

  undo.redo()
  MiniTest.expect.equality(#store.global:for_file(relpath), 1)
  MiniTest.expect.equality(store.global:get(kept.id).zone, { start_line = 1, end_line = 5 })
end

T["setup"]["undo() ignores a zone/create/delete op whose recorded line numbers no longer fit the buffer"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_undo_f.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 2, end_line = 2 } })
  store.global:add(a)
  extmarks.attach(bufnr, a)

  undo.record(function()
    undo.push_zone_change(bufnr, relpath, a.id, { start_line = 2, end_line = 2 }, { start_line = 5, end_line = 5 })
    a.zone = { start_line = 5, end_line = 5 }
    extmarks.reattach(bufnr, a)
  end)

  -- buffer text changed independently of annotator: now too short for the
  -- recorded "before" zone (start_line = 2 no longer fits after truncation
  -- to a single line)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "only one line left" })

  local ok = undo.undo()
  MiniTest.expect.equality(ok, true) -- undo() itself doesn't fail...
  -- ...but the impossible op was silently skipped: zone left untouched
  MiniTest.expect.equality(store.global:get(a.id).zone, { start_line = 5, end_line = 5 })
end

T["setup"]["a comment change is still undoable even when the buffer shrank"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_undo_g.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 4, end_line = 4 } })
  a.comment = "before"
  store.global:add(a)

  undo.record(function()
    store.global:update_comment(a.id, "after")
    undo.push_comment_change(bufnr, relpath, a.id, "before", "after")
  end)

  -- comment changes carry no buffer coordinates, so they're unaffected by
  -- the buffer having shrunk in the meantime
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "only one line left" })

  undo.undo()
  MiniTest.expect.equality(store.global:get(a.id).comment, "before")
end

T["setup"]["a fresh record() clears the redo stack"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_undo_h.lua")
  local relpath = model.relpath(bufnr)
  local a1 = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  local a2 = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 2, end_line = 2 } })

  undo.record(function()
    store.global:add(a1)
    undo.push_create(bufnr, relpath, a1)
  end)
  undo.undo()
  undo.record(function()
    store.global:add(a2)
    undo.push_create(bufnr, relpath, a2)
  end)

  MiniTest.expect.equality(undo.redo(), false)
  MiniTest.expect.equality(#store.global:for_file(relpath), 1)
end

return T
