local T = MiniTest.new_set()

local explorer = require("annotator.explorer")
local store = require("annotator.store")
local model = require("annotator.model")
local annotator = require("annotator")

local function make_buf(name)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "one", "two", "three", "four", "five", "six" })
  vim.api.nvim_buf_set_name(bufnr, name)
  vim.api.nvim_set_current_buf(bufnr)
  return bufnr
end

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      annotator.setup({ explorer = { auto_open = false } }) -- these tests manage the explorer window explicitly
      annotator.activate() -- the lazy plugin: switch it on, these tests exercise its live behavior
      store.global = store.Store.new()
      require("annotator.undo").clear()
    end,
    post_case = function()
      explorer.close()
    end,
  },
})

T["setup"]["render() shows the whole dialogue as the block's editable body"] = function()
  local bufnr = make_buf("/tmp/annotator_explorer_dialogue.lua")
  local a = model.new_annotation({ file = model.relpath(bufnr), type = "todo", zone = { start_line = 2, end_line = 3 } })
  a.comment = "My title\n>>> first\nsecond\n<<< a user answer"
  store.global:add(a)

  explorer.open(bufnr)

  MiniTest.expect.equality(vim.api.nvim_buf_get_lines(explorer.state.bufnr, 0, -1, false),
    { "", "    My title", ">>> first", "    second", "<<< a user answer", "" })
  MiniTest.expect.equality(explorer.read_comment(explorer.block_for(a.id)), a.comment)
end

T["setup"]["editing a dialogue in the explorer (typing >>> / <<< blocks) writes it back as is"] = function()
  local bufnr = make_buf("/tmp/annotator_explorer_dialogue2.lua")
  local a = model.new_annotation({ file = model.relpath(bufnr), type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "title\n>>> old"
  store.global:add(a)
  explorer.open(bufnr)
  vim.api.nvim_set_current_win(explorer.state.winid)

  vim.api.nvim_buf_set_lines(explorer.state.bufnr, 2, 3, false, { "    >>> new answer", "    on two lines", "    <<< typed by hand" })
  vim.api.nvim_win_set_cursor(explorer.state.winid, { 3, 0 })
  require("annotator.explorer.sync").on_explorer_text_changed()

  MiniTest.expect.equality(store.global:get(a.id).comment, "title\n>>> new answer\non two lines\n<<< typed by hand")
end

T["setup"]["the display indent never reaches the store, the saved json or the export"] = function()
  local bufnr = make_buf("/tmp/annotator_explorer_indent_store.lua")
  local a = model.new_annotation({ file = model.relpath(bufnr), type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "title\n\tcode()\n>>> answer\n  two spaces\n\n<<<\nlast"
  store.global:add(a)
  explorer.open(bufnr)

  -- shown: text indented, markers at column 0, a marker alone followed by a space
  MiniTest.expect.equality(vim.api.nvim_buf_get_lines(explorer.state.bufnr, 0, -1, false), {
    "", "    title", "    \tcode()", ">>> answer", "      two spaces", "    ", "<<< ", "    last", "" })

  vim.api.nvim_set_current_win(explorer.state.winid)
  vim.api.nvim_buf_set_lines(explorer.state.bufnr, 1, 2, false, { "    title edited" })
  vim.api.nvim_win_set_cursor(explorer.state.winid, { 2, 0 })
  require("annotator.explorer.sync").on_explorer_text_changed()

  local expected = "title edited\n\tcode()\n>>> answer\n  two spaces\n\n<<<\nlast"
  MiniTest.expect.equality(store.global:get(a.id).comment, expected)
  local cfg = annotator.config.store
  require("annotator.persist").save_now(cfg)
  local on_disk = vim.json.decode(table.concat(vim.fn.readfile(cfg.path), "\n"))
  MiniTest.expect.equality(on_disk.files[model.relpath(bufnr)].annotations[1].comment, expected)
end

T["setup"]["text typed or pasted without the display indent is re-indented, nothing lost"] = function()
  local bufnr = make_buf("/tmp/annotator_explorer_noindent.lua")
  local a = model.new_annotation({ file = model.relpath(bufnr), type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "title\n>>> answer"
  store.global:add(a)
  explorer.open(bufnr)
  vim.api.nvim_set_current_win(explorer.state.winid)

  vim.api.nvim_buf_set_lines(explorer.state.bufnr, 3, 3, false, {
    "<<< my reply", "", "second paragraph", "  two spaces", "      six spaces" })
  vim.api.nvim_win_set_cursor(explorer.state.winid, { 4, 0 })
  require("annotator.explorer.sync").on_explorer_text_changed()

  MiniTest.expect.equality(vim.api.nvim_buf_get_lines(explorer.state.bufnr, 0, -1, false), {
    "", "    title", ">>> answer", "<<< my reply", "    ", "    second paragraph",
    "      two spaces", "      six spaces", "" })
  MiniTest.expect.equality(store.global:get(a.id).comment,
    "title\n>>> answer\n<<< my reply\n\nsecond paragraph\n  two spaces\n  six spaces")
end

T["setup"]["markers: moved to column 0, a space added when missing, but only real markers"] = function()
  local bufnr = make_buf("/tmp/annotator_explorer_markers.lua")
  local a = model.new_annotation({ file = model.relpath(bufnr), type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "title"
  store.global:add(a)
  explorer.open(bufnr)
  vim.api.nvim_set_current_win(explorer.state.winid)

  vim.api.nvim_buf_set_lines(explorer.state.bufnr, 2, 2, false, {
    "    <<< autoindented marker", -- the indent `o` would copy
    "  >>> partial indent",
    "<<<glued",
    "<<<",
    "<<<<<<< HEAD", -- not a marker (merge conflict text)
    "        >>> text that merely looks like a marker",
  })
  vim.api.nvim_win_set_cursor(explorer.state.winid, { 3, 0 })
  require("annotator.explorer.sync").on_explorer_text_changed()

  MiniTest.expect.equality(vim.api.nvim_buf_get_lines(explorer.state.bufnr, 0, -1, false), {
    "", "    title",
    "<<< autoindented marker",
    ">>> partial indent",
    "<<< glued",
    "<<< ",
    "    <<<<<<< HEAD",
    "        >>> text that merely looks like a marker",
    "" })
  MiniTest.expect.equality(store.global:get(a.id).comment,
    "title\n<<< autoindented marker\n>>> partial indent\n<<< glued\n<<<\n<<<<<<< HEAD\n    >>> text that merely looks like a marker")
end

T["setup"]["the cursor stays on its text when a line is re-indented"] = function()
  local bufnr = make_buf("/tmp/annotator_explorer_cursor.lua")
  local a = model.new_annotation({ file = model.relpath(bufnr), type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "title"
  store.global:add(a)
  explorer.open(bufnr)
  vim.api.nvim_set_current_win(explorer.state.winid)

  vim.api.nvim_buf_set_lines(explorer.state.bufnr, 2, 2, false, { "hello world" })
  vim.api.nvim_win_set_cursor(explorer.state.winid, { 3, 6 }) -- on the "w"
  require("annotator.explorer.sync").on_explorer_text_changed()

  local pos = vim.api.nvim_win_get_cursor(explorer.state.winid)
  MiniTest.expect.equality(pos[1], 3)
  MiniTest.expect.equality(vim.api.nvim_get_current_line():sub(pos[2] + 1, pos[2] + 1), "w")
end

T["setup"]["`o` on the last line of an AI message opens a `<<< ` answer; elsewhere it is a plain `o`"] = function()
  local bufnr = make_buf("/tmp/annotator_explorer_o.lua")
  local a = model.new_annotation({ file = model.relpath(bufnr), type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "title\n>>> line one\nline two\n<<< user\n>>> last ai"
  store.global:add(a)
  explorer.open(bufnr)
  vim.api.nvim_set_current_win(explorer.state.winid)
  local o = vim.fn.maparg("o", "n", false, true).callback
  local function buffer() return vim.api.nvim_buf_get_lines(explorer.state.bufnr, 0, -1, false) end
  local function typeahead_clear() vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false) end
  -- 1 header, 2 title, 3 ">>> line one", 4 "line two", 5 "<<< user", 6 ">>> last ai", 7 separator

  vim.api.nvim_win_set_cursor(explorer.state.winid, { 6, 0 }) -- last line of the last AI block
  o()
  MiniTest.expect.equality(buffer()[7], "<<< ")
  MiniTest.expect.equality(vim.api.nvim_win_get_cursor(explorer.state.winid), { 7, 4 })
  typeahead_clear()
  vim.api.nvim_buf_set_lines(explorer.state.bufnr, 6, 7, false, {}) -- take it back

  -- elsewhere: a real `o` (a new, empty line), never a `<<< ` line
  vim.api.nvim_win_set_cursor(explorer.state.winid, { 3, 0 }) -- first line of an AI block that goes on
  o()
  typeahead_clear()
  MiniTest.expect.equality(#buffer(), 8)
  MiniTest.expect.equality(vim.tbl_contains(buffer(), "<<< "), false)

  vim.api.nvim_win_set_cursor(explorer.state.winid, { 6, 0 }) -- a user line ("<<< user", after the new line above)
  o()
  typeahead_clear()
  MiniTest.expect.equality(#buffer(), 9)
  MiniTest.expect.equality(vim.tbl_contains(buffer(), "<<< "), false)
end

T["setup"]["`o` also opens the answer after a single-line AI block that ends the dialogue (mid-dialogue too)"] = function()
  local bufnr = make_buf("/tmp/annotator_explorer_o2.lua")
  local a = model.new_annotation({ file = model.relpath(bufnr), type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "title\n>>> ai\n<<< user"
  store.global:add(a)
  explorer.open(bufnr)
  vim.api.nvim_set_current_win(explorer.state.winid)
  vim.api.nvim_win_set_cursor(explorer.state.winid, { 3, 0 }) -- ">>> ai", followed by a "<<<" block
  vim.fn.maparg("o", "n", false, true).callback()
  vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
  MiniTest.expect.equality(vim.api.nvim_buf_get_lines(explorer.state.bufnr, 0, -1, false),
    { "", "    title", ">>> ai", "<<< ", "<<< user", "" })
end

T["setup"]["AI and user blocks are highlighted to the next marker; the >>> marker is concealed"] = function()
  vim.cmd("syntax on")
  local bufnr = make_buf("/tmp/annotator_explorer_syntax.lua")
  local a = model.new_annotation({ file = model.relpath(bufnr), type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "a comment >>> inline is not a marker\n>>> ai one\n\nafter a blank\n<<< user answer\nmore user\n>>> ai again"
  store.global:add(a)
  explorer.open(bufnr)

  local win = explorer.state.winid
  MiniTest.expect.equality({ vim.wo[win].conceallevel, vim.wo[win].wrap }, { 2, true })
  -- the concealed "↳" is drawn with `Conceal`: that group is remapped, in this window, to the marker's
  MiniTest.expect.equality(vim.wo[win].winhighlight, "Conceal:AnnotatorExplorerAiTag")
  MiniTest.expect.equality(vim.api.nvim_get_hl(0, { name = "AnnotatorExplorerAiTag", link = true }).link, "Special")
  vim.api.nvim_set_current_win(win)
  local function at(lnum, col)
    local id = vim.fn.synID(lnum, col, 1)
    return vim.fn.synIDattr(id, "name"), vim.fn.synconcealed(lnum, col)
  end
  -- 1 header, 2 comment, 3 ">>> ai one" (marker at column 0), 4 blank (indent only),
  -- 5 "    after a blank", 6 "<<< user answer", 7 "    more user", 8 ">>> ai again", 9 separator
  MiniTest.expect.equality((at(2, 16)), "") -- the user's initial comment is plain, even with ">>>" inside it
  local tag_name, tag_conceal = at(3, 1)
  MiniTest.expect.equality(tag_name, "AnnotatorExplorerAiTag")
  MiniTest.expect.equality({ tag_conceal[1], tag_conceal[2] }, { 1, "↳" })
  MiniTest.expect.equality((at(3, 8)), "AnnotatorExplorerAi")
  MiniTest.expect.equality((at(5, 6)), "AnnotatorExplorerAi") -- past a blank line of the same message
  MiniTest.expect.equality((at(6, 1)), "AnnotatorExplorerUserTag")
  MiniTest.expect.equality(({ at(6, 1) })[2][1], 0) -- <<< is not concealed
  MiniTest.expect.equality((at(6, 8)), "AnnotatorExplorerUser")
  MiniTest.expect.equality((at(7, 6)), "AnnotatorExplorerUser")
  MiniTest.expect.equality((at(8, 8)), "AnnotatorExplorerAi")
  MiniTest.expect.equality((at(9, 1)), "")
end

T["setup"]["render() produces header virt text and indented body per annotation"] = function()
  local bufnr = make_buf("/tmp/annotator_explorer_a.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 2, end_line = 3 } })
  a.comment = "My title\nmore detail"
  store.global:add(a)

  explorer.open(bufnr)
  MiniTest.expect.equality(explorer.is_open(), true)

  local buflines = vim.api.nvim_buf_get_lines(explorer.state.bufnr, 0, -1, false)
  -- header line is blank in the real buffer (decorated via virtual text)
  MiniTest.expect.equality(buflines[1], "")
  MiniTest.expect.equality(buflines[2], "    My title")
  MiniTest.expect.equality(buflines[3], "    more detail")
  MiniTest.expect.equality(buflines[4], "")

  local marks = vim.api.nvim_buf_get_extmarks(explorer.state.bufnr, -1, 0, -1, { details = true })
  MiniTest.expect.equality(#marks, 1)
  local virt_text = marks[1][4].virt_text[1][1]
  MiniTest.expect.equality(virt_text, string.format("[My title] %s:2,3", relpath))
end

T["setup"]["render() lists multiple annotations in start_line order"] = function()
  local bufnr = make_buf("/tmp/annotator_explorer_b.lua")
  local relpath = model.relpath(bufnr)
  local a1 = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 5, end_line = 5 } })
  a1.comment = "second"
  local a2 = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a2.comment = "first"
  store.global:add(a1)
  store.global:add(a2)

  explorer.open(bufnr)
  local buflines = vim.api.nvim_buf_get_lines(explorer.state.bufnr, 0, -1, false)
  MiniTest.expect.equality(buflines[2], "    first")
  MiniTest.expect.equality(buflines[5], "    second")
end

T["setup"]["render() marks an orphan annotation's header with the orphan hl and a text badge"] = function()
  local bufnr = make_buf("/tmp/annotator_explorer_orphan.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 2, end_line = 3 } })
  a.comment = "lost annotation"
  a.state = "orphan"
  store.global:add(a)

  explorer.open(bufnr)
  local marks = vim.api.nvim_buf_get_extmarks(explorer.state.bufnr, -1, 0, -1, { details = true })
  MiniTest.expect.equality(#marks, 1)
  local chunk = marks[1][4].virt_text[1]
  MiniTest.expect.equality(chunk[1]:find("[ORPHAN]", 1, true) ~= nil, true)
  MiniTest.expect.equality(chunk[1]:find("lost annotation", 1, true) ~= nil, true)
  MiniTest.expect.equality(chunk[2], annotator.config.orphan.hl)
  MiniTest.expect.equality(chunk[2] ~= "Comment", true)
end

T["setup"]["toggle() opens then closes"] = function()
  local bufnr = make_buf("/tmp/annotator_explorer_c.lua")
  explorer.toggle(bufnr)
  MiniTest.expect.equality(explorer.is_open(), true)
  explorer.toggle(bufnr)
  MiniTest.expect.equality(explorer.is_open(), false)
end

return T
