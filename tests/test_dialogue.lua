local T = MiniTest.new_set()

local dialogue = require("annotator.dialogue")

T["marker"] = MiniTest.new_set()

T["marker"]["recognises >>> and <<< at the start of a line, alone or followed by whitespace"] = function()
  MiniTest.expect.equality({ dialogue.marker(">>> hello") }, { "ai", "hello" })
  MiniTest.expect.equality({ dialogue.marker(">>>") }, { "ai", "" })
  MiniTest.expect.equality({ dialogue.marker("<<< hi there") }, { "user", "hi there" })
  MiniTest.expect.equality({ dialogue.marker("<<<\tx") }, { "user", "x" })
end

T["marker"]["does not take other lines for markers"] = function()
  MiniTest.expect.equality({ dialogue.marker(">>>glued") }, { nil, nil })
  MiniTest.expect.equality({ dialogue.marker(" >>> indented") }, { nil, nil })
  MiniTest.expect.equality({ dialogue.marker("a >>> b") }, { nil, nil })
  MiniTest.expect.equality({ dialogue.marker(">> two") }, { nil, nil })
  MiniTest.expect.equality({ dialogue.marker("") }, { nil, nil })
end

T["parse"] = MiniTest.new_set()

T["parse"]["a text without markers is a single user block"] = function()
  MiniTest.expect.equality(dialogue.parse("just a\ncomment"), { { role = "user", text = "just a\ncomment" } })
  MiniTest.expect.equality(dialogue.parse(""), { { role = "user", text = "" } })
end

T["parse"]["splits into the initial comment then one block per marker, multi-line"] = function()
  local blocks = dialogue.parse("why?\n>>> because\nof this\n<<< ok\n\n>>> done")
  MiniTest.expect.equality(blocks, {
    { role = "user", text = "why?" },
    { role = "ai", text = "because\nof this" },
    { role = "user", text = "ok\n" },
    { role = "ai", text = "done" },
  })
end

T["ends_with_ai"] = MiniTest.new_set()

T["ends_with_ai"]["is true only when the last block is an AI one"] = function()
  MiniTest.expect.equality(dialogue.ends_with_ai("q"), false)
  MiniTest.expect.equality(dialogue.ends_with_ai("q\n>>> a"), true)
  MiniTest.expect.equality(dialogue.ends_with_ai("q\n>>> a\n<<< b"), false)
  MiniTest.expect.equality(dialogue.ends_with_ai("q\n>>> a\n<<< b\n>>> c\nmore c"), true)
  MiniTest.expect.equality(dialogue.ends_with_ai("q\n>>> a\n<<<"), false) -- an (empty) user block still follows
end

T["exportable"] = MiniTest.new_set()

T["exportable"]["needs content and the user having the last word"] = function()
  MiniTest.expect.equality(dialogue.exportable(""), false)
  MiniTest.expect.equality(dialogue.exportable("  \n "), false)
  MiniTest.expect.equality(dialogue.exportable("a question"), true)
  MiniTest.expect.equality(dialogue.exportable("a question\n>>> answered"), false)
  MiniTest.expect.equality(dialogue.exportable("a question\n>>> answered\n<<< but why"), true)
end

T["has_ai"] = MiniTest.new_set()

T["has_ai"]["tells whether the AI ever spoke"] = function()
  MiniTest.expect.equality(dialogue.has_ai("q"), false)
  MiniTest.expect.equality(dialogue.has_ai("q\n>>> a\n<<< b"), true)
end

return T
