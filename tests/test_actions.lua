local T = MiniTest.new_set()

local actions = require("annotator.actions")
local store = require("annotator.store")
local extmarks = require("annotator.extmarks")
local model = require("annotator.model")
local annotator = require("annotator")

local function make_buf(lines, name)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  if name then
    vim.api.nvim_buf_set_name(bufnr, name)
  end
  return bufnr
end

local sample = {
  "local function foo()",
  "  local a = 1",
  "  local b = 2",
  "  local c = 3",
  "  local d = 4",
  "  local e = 5",
  "  return a + b + c + d + e",
  "end",
}

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      annotator.setup({
        anchor = { criterion_opts = { min_unique_bytes = 8 } },
        -- only needed by the type_menu_style="getchar" prompt tests below;
        -- other tests pass an explicit type and don't depend on this
        types = { todo = { shortcut = "t" }, question = { shortcut = "q" } },
        explorer = { auto_open = false }, -- these tests don't exercise the explorer
      })
      store.global = store.Store.new()
      require("annotator.undo").clear()
    end,
  },
})

T["setup"]["create() with explicit type stores annotation with anchor + extmark"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_a.lua")
  vim.bo[bufnr].filetype = "lua"
  actions.create(bufnr, { type = "todo" }, { start_line = 3, end_line = 3 })

  local relpath = model.relpath(bufnr)
  local list = store.global:for_file(relpath)
  MiniTest.expect.equality(#list, 1)
  MiniTest.expect.equality(list[1].type, "todo")
  MiniTest.expect.equality(list[1].zone, { start_line = 3, end_line = 3 })
  MiniTest.expect.equality(type(list[1].anchor), "table")
  MiniTest.expect.equality(list[1].anchor.content ~= nil, true)
end

T["setup"]["create() defaults to cursor line in normal mode"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_b.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_win_set_cursor(0, { 4, 0 })
  actions.create(bufnr, { type = "question" })

  local relpath = model.relpath(bufnr)
  MiniTest.expect.equality(store.global:for_file(relpath)[1].zone, { start_line = 4, end_line = 4 })
end

T["setup"]["create() with no type prompts via the configured menu style"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_c.lua")
  vim.bo[bufnr].filetype = "lua"
  local orig_style = annotator.config.type_menu_style
  annotator.config.type_menu_style = "getchar"
  vim.fn.getcharstr = function() return "t" end
  actions.create(bufnr, nil, { start_line = 2, end_line = 2 })
  annotator.config.type_menu_style = orig_style

  local relpath = model.relpath(bufnr)
  MiniTest.expect.equality(store.global:for_file(relpath)[1].type, "todo")
end

T["setup"]["getchar prompt echoes the available shortcuts before blocking"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_c2.lua")
  vim.bo[bufnr].filetype = "lua"
  local orig_style = annotator.config.type_menu_style
  annotator.config.type_menu_style = "getchar"
  vim.fn.getcharstr = function() return "t" end

  local echoed = {}
  local orig_echo = vim.api.nvim_echo
  vim.api.nvim_echo = function(chunks, ...) table.insert(echoed, chunks[1][1]) end

  actions.create(bufnr, nil, { start_line = 2, end_line = 2 })

  vim.api.nvim_echo = orig_echo
  annotator.config.type_menu_style = orig_style

  MiniTest.expect.equality(echoed[1]:find("t=todo", 1, true) ~= nil, true)
  MiniTest.expect.equality(echoed[1]:find("q=question", 1, true) ~= nil, true)
end

T["setup"]["getchar prompt warns and cancels on an unbound key"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_c3.lua")
  vim.bo[bufnr].filetype = "lua"
  local orig_style = annotator.config.type_menu_style
  annotator.config.type_menu_style = "getchar"
  vim.fn.getcharstr = function() return "z" end

  local warned = false
  local orig_echo = vim.api.nvim_echo
  vim.api.nvim_echo = function(chunks, ...)
    if chunks[1][1]:find("cancelled", 1, true) then warned = true end
  end

  actions.create(bufnr, nil, { start_line = 2, end_line = 2 })

  vim.api.nvim_echo = orig_echo
  annotator.config.type_menu_style = orig_style

  MiniTest.expect.equality(warned, true)
  MiniTest.expect.equality(#store.global:for_file(model.relpath(bufnr)), 0)
end

T["setup"]["getchar prompt toggles the explorer on <CR> instead of creating"] = function()
  local explorer = require("annotator.explorer")
  explorer.close()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_c4.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local orig_style = annotator.config.type_menu_style
  annotator.config.type_menu_style = "getchar"
  vim.fn.getcharstr = function() return "\r" end

  actions.create(bufnr, nil, { start_line = 2, end_line = 2 })

  annotator.config.type_menu_style = orig_style

  MiniTest.expect.equality(explorer.is_open(), true)
  MiniTest.expect.equality(#store.global:for_file(model.relpath(bufnr)), 0) -- no annotation created
  explorer.close()
end

T["setup"]["create_visual() with an explicit type skips the prompt"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_d.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  vim.fn.setpos("'<", { bufnr, 2, 1, 0 })
  vim.fn.setpos("'>", { bufnr, 4, 1, 0 })
  actions.create_visual("reviewed")

  local relpath = model.relpath(bufnr)
  local list = store.global:for_file(relpath)
  MiniTest.expect.equality(list[1].zone, { start_line = 2, end_line = 4 })
  MiniTest.expect.equality(list[1].type, "reviewed")
end

T["setup"]["create_visual() with no type prompts via the configured menu style"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_e.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  vim.fn.setpos("'<", { bufnr, 2, 1, 0 })
  vim.fn.setpos("'>", { bufnr, 4, 1, 0 })
  local orig_style = annotator.config.type_menu_style
  annotator.config.type_menu_style = "getchar"
  vim.fn.getcharstr = function() return "q" end
  actions.create_visual()
  annotator.config.type_menu_style = orig_style

  local relpath = model.relpath(bufnr)
  local list = store.global:for_file(relpath)
  MiniTest.expect.equality(list[1].zone, { start_line = 2, end_line = 4 })
  MiniTest.expect.equality(list[1].type, "question")
end

T["setup"]["extend_forward extends the previous annotation without merging when no overlap"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_f.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local relpath = model.relpath(bufnr)
  actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 2 })
  vim.api.nvim_win_set_cursor(0, { 4, 0 })
  actions.extend_forward(bufnr)

  local list = store.global:for_file(relpath)
  MiniTest.expect.equality(#list, 1)
  MiniTest.expect.equality(list[1].zone, { start_line = 2, end_line = 4 })
end

T["setup"]["extend_forward into an overlap merges the two annotations"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_g.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local relpath = model.relpath(bufnr)
  actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 2 })
  actions.create(bufnr, { type = "question" }, { start_line = 5, end_line = 6 })
  local first_id = store.global:for_file(relpath)[1].id
  local second_id = store.global:for_file(relpath)[2].id

  vim.api.nvim_win_set_cursor(0, { 5, 0 })
  actions.extend_forward(bufnr)

  local list = store.global:for_file(relpath)
  MiniTest.expect.equality(#list, 1)
  MiniTest.expect.equality(list[1].zone, { start_line = 2, end_line = 6 })
  MiniTest.expect.equality(list[1].type, "todo") -- acted-from annotation's type retained
  MiniTest.expect.equality(store.global:get(second_id), nil)
  MiniTest.expect.equality(extmarks.current_zone(second_id), nil)
  MiniTest.expect.equality(extmarks.current_zone(first_id), { start_line = 2, end_line = 6 })
end

T["setup"]["extend_backward extends the next annotation and merges on overlap"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_h.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local relpath = model.relpath(bufnr)
  actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 3 })
  actions.create(bufnr, { type = "reviewed" }, { start_line = 6, end_line = 6 })
  local second_id = store.global:for_file(relpath)[2].id

  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  actions.extend_backward(bufnr)

  local list = store.global:for_file(relpath)
  MiniTest.expect.equality(#list, 1)
  MiniTest.expect.equality(list[1].zone, { start_line = 2, end_line = 6 })
  MiniTest.expect.equality(list[1].type, "reviewed") -- acted-from (the "next" one) keeps its type
  MiniTest.expect.equality(store.global:get(second_id) ~= nil, true)
end

T["setup"]["find_at_cursor() returns the annotation containing the given line"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_i.lua")
  vim.bo[bufnr].filetype = "lua"
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 4 })
  MiniTest.expect.equality(actions.find_at_cursor(bufnr, 3).id, a.id)
  MiniTest.expect.equality(actions.find_at_cursor(bufnr, 5), nil)
end

T["setup"]["find_at_cursor() ignores an orphan even if the cursor is within its stale zone"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_orphan_cursor.lua")
  vim.bo[bufnr].filetype = "lua"
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 4 })
  store.global:set_state(a.id, "orphan")
  MiniTest.expect.equality(actions.find_at_cursor(bufnr, 3), nil)
end

T["setup"]["edit_comment()/delete()/shrink_forward() are no-ops on an orphan under the cursor"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_orphan_ops.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 4 })
  store.global:set_state(a.id, "orphan")
  vim.api.nvim_win_set_cursor(0, { 3, 0 })

  MiniTest.expect.equality(actions.delete(bufnr), false)
  actions.shrink_forward(bufnr) -- no-op, must not throw
  MiniTest.expect.equality(store.global:get(a.id).state, "orphan")
  MiniTest.expect.equality(store.global:get(a.id).zone, { start_line = 2, end_line = 4 })
end

T["setup"]["edit_comment() opens the comment editor for the annotation under the cursor"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_j.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 2 })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  actions.edit_comment(bufnr)

  local win = vim.api.nvim_get_current_win()
  MiniTest.expect.equality(vim.bo[vim.api.nvim_win_get_buf(win)].buftype, "nofile")
  vim.api.nvim_win_close(win, true)
end

T["setup"]["create() opens the comment editor immediately when comment_at_creation is true"] = function()
  annotator.setup({
    anchor = { criterion_opts = { min_unique_bytes = 8 } },
    types = { todo = { shortcut = "t", comment_at_creation = true } },
    explorer = { auto_open = false },
  })
  local bufnr = make_buf(sample, "/tmp/annotator_actions_j2.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)

  actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 2 })

  local win = vim.api.nvim_get_current_win()
  MiniTest.expect.equality(vim.bo[vim.api.nvim_win_get_buf(win)].buftype, "nofile")

  -- typing a comment and leaving the float commits it to the annotation
  vim.api.nvim_buf_set_lines(vim.api.nvim_win_get_buf(win), 0, -1, false, { "written right after creation" })
  vim.api.nvim_set_current_buf(bufnr)

  local relpath = model.relpath(bufnr)
  MiniTest.expect.equality(store.global:for_file(relpath)[1].comment, "written right after creation")
end

T["setup"]["create() does not open the comment editor when comment_at_creation is unset"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_j3.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local win_before = vim.api.nvim_get_current_win()

  actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 2 })

  MiniTest.expect.equality(vim.api.nvim_get_current_win(), win_before)
end

T["setup"]["delete() removes the annotation under the cursor and its extmark"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_k.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 3 })
  vim.api.nvim_win_set_cursor(0, { 3, 0 })

  local deleted = actions.delete(bufnr)

  MiniTest.expect.equality(deleted, true)
  MiniTest.expect.equality(store.global:get(a.id), nil)
  MiniTest.expect.equality(extmarks.current_zone(a.id), nil)
end

T["setup"]["delete() is a no-op when there is no annotation under the cursor"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_l.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  MiniTest.expect.equality(actions.delete(bufnr), false)
end

T["setup"]["shrink_forward() moves the start boundary forward to the cursor"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_m.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 5 })
  vim.api.nvim_win_set_cursor(0, { 4, 0 })
  actions.shrink_forward(bufnr)

  MiniTest.expect.equality(a.zone, { start_line = 4, end_line = 5 })
  MiniTest.expect.equality(extmarks.current_zone(a.id), { start_line = 4, end_line = 5 })
end

T["setup"]["shrink_forward() is a no-op when the cursor is at or before the start"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_n.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 5 })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  actions.shrink_forward(bufnr)
  MiniTest.expect.equality(a.zone, { start_line = 2, end_line = 5 })
end

T["setup"]["shrink_backward() moves the end boundary backward to the cursor"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_o.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 5 })
  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  actions.shrink_backward(bufnr)

  MiniTest.expect.equality(a.zone, { start_line = 2, end_line = 3 })
  MiniTest.expect.equality(extmarks.current_zone(a.id), { start_line = 2, end_line = 3 })
end

T["setup"]["shrink_backward() is a no-op when the cursor is at or after the end"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_p.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 5 })
  vim.api.nvim_win_set_cursor(0, { 5, 0 })
  actions.shrink_backward(bufnr)
  MiniTest.expect.equality(a.zone, { start_line = 2, end_line = 5 })
end

T["setup"]["undo()/redo() reverses and reapplies create()"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_q.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local relpath = model.relpath(bufnr)
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 3 })

  require("annotator.undo").undo()
  MiniTest.expect.equality(store.global:get(a.id), nil)
  MiniTest.expect.equality(#store.global:for_file(relpath), 0)
  MiniTest.expect.equality(extmarks.current_zone(a.id), nil)

  require("annotator.undo").redo()
  local restored = store.global:for_file(relpath)[1]
  MiniTest.expect.equality(restored.id, a.id)
  MiniTest.expect.equality(restored.zone, { start_line = 2, end_line = 3 })
  MiniTest.expect.equality(extmarks.current_zone(a.id), { start_line = 2, end_line = 3 })
end

T["setup"]["undo() reverses shrink_forward(), redo() reapplies it"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_r.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 5 })
  vim.api.nvim_win_set_cursor(0, { 4, 0 })
  actions.shrink_forward(bufnr)
  MiniTest.expect.equality(store.global:get(a.id).zone, { start_line = 4, end_line = 5 })

  require("annotator.undo").undo()
  MiniTest.expect.equality(store.global:get(a.id).zone, { start_line = 2, end_line = 5 })

  require("annotator.undo").redo()
  MiniTest.expect.equality(store.global:get(a.id).zone, { start_line = 4, end_line = 5 })
end

T["setup"]["undo() reverses delete() (restores the annotation and extmark)"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_s.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local relpath = model.relpath(bufnr)
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 3 })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  actions.delete(bufnr)
  MiniTest.expect.equality(store.global:get(a.id), nil)

  require("annotator.undo").undo()
  local restored = store.global:for_file(relpath)[1]
  MiniTest.expect.equality(restored.id, a.id)
  MiniTest.expect.equality(extmarks.current_zone(a.id), { start_line = 2, end_line = 3 })
end

T["setup"]["a new action clears the redo stack"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_t.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local relpath = model.relpath(bufnr)
  actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 2 })
  require("annotator.undo").undo()
  actions.create(bufnr, { type = "question" }, { start_line = 4, end_line = 4 })

  MiniTest.expect.equality(require("annotator.undo").redo(), false)
  MiniTest.expect.equality(#store.global:for_file(relpath), 1)
end

T["setup"]["relocate_to() moves an active annotation, rebuilds its anchor, keeps it active"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_relocate_a.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local a = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 2 })
  local old_anchor_content = vim.deepcopy(a.anchor.content)

  local ok = actions.relocate_to(a.id, bufnr, { start_line = 5, end_line = 6 })

  MiniTest.expect.equality(ok, true)
  MiniTest.expect.equality(store.global:get(a.id).zone, { start_line = 5, end_line = 6 })
  MiniTest.expect.equality(store.global:get(a.id).state, "active")
  MiniTest.expect.equality(extmarks.current_zone(a.id), { start_line = 5, end_line = 6 })
  MiniTest.expect.equality(vim.deep_equal(store.global:get(a.id).anchor.content, old_anchor_content), false)
end

T["setup"]["relocate_to() recovers an orphan: attaches a fresh extmark and clears the orphan state"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_relocate_b.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local a = model.new_annotation({ file = model.relpath(bufnr), type = "todo", zone = { start_line = 99, end_line = 99 } })
  a.state = "orphan"
  store.global:add(a) -- deliberately never attached: simulates a failed relocation

  MiniTest.expect.equality(extmarks.current_zone(a.id), nil)

  local ok = actions.relocate_to(a.id, bufnr, { start_line = 3, end_line = 3 })

  MiniTest.expect.equality(ok, true)
  MiniTest.expect.equality(store.global:get(a.id).state, "active")
  MiniTest.expect.equality(store.global:get(a.id).zone, { start_line = 3, end_line = 3 })
  MiniTest.expect.equality(extmarks.current_zone(a.id), { start_line = 3, end_line = 3 })
end

T["setup"]["relocate_to() returns false for an unknown id"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_relocate_c.lua")
  MiniTest.expect.equality(actions.relocate_to("a_doesnotexist", bufnr, { start_line = 1, end_line = 1 }), false)
end

T["setup"]["relocate() opens the picker with only the current file's annotations"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_actions_relocate_d.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  local a1 = actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 2 })
  local other_bufnr = make_buf(sample, "/tmp/annotator_actions_relocate_other.lua")
  local a2 = actions.create(other_bufnr, { type = "todo" }, { start_line = 3, end_line = 3 })
  vim.api.nvim_set_current_buf(bufnr)

  local seen
  local orig_pick = require("annotator.picker").pick_annotation
  require("annotator.picker").pick_annotation = function(candidates, _)
    seen = candidates
  end
  actions.relocate(bufnr, { start_line = 4, end_line = 4 })
  require("annotator.picker").pick_annotation = orig_pick

  MiniTest.expect.equality(#seen, 1)
  MiniTest.expect.equality(seen[1].id, a1.id)
end

return T
