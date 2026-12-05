local M = {}

---An annotation's text is a dialogue between the user and an AI agent,
---written as plain text with marker lines:
---  the user's initial comment (everything before the first marker)
---  >>> an AI message ... (runs to the next marker line)
---  <<< the user's answer ...
---A marker is `>>>` or `<<<` at the very start of a line, alone or followed
---by whitespace and the message's first line. (So a comment line that
---itself starts that way, e.g. a REPL transcript, is read as a marker.)
M.AI = ">>>"
M.USER = "<<<"

---@param line string
---@return "ai"|"user"|nil role
---@return string|nil rest the message text on the marker line itself
function M.marker(line)
  for role, tag in pairs({ ai = M.AI, user = M.USER }) do
    if line == tag then return role, "" end
    if line:sub(1, #tag) == tag and line:sub(#tag + 1, #tag + 1):match("%s") then
      return role, line:sub(#tag + 2)
    end
  end
  return nil, nil
end

---@class DialogueBlock
---@field role "ai"|"user"
---@field text string

---Split a dialogue into its blocks: the initial comment (always present,
---possibly empty, role "user") then one block per marker.
---@param text string
---@return DialogueBlock[]
function M.parse(text)
  local blocks = { { role = "user", lines = {} } }
  for _, line in ipairs(vim.split(text, "\n", { plain = true })) do
    local role, rest = M.marker(line)
    if role then
      table.insert(blocks, { role = role, lines = { rest } })
    else
      table.insert(blocks[#blocks].lines, line)
    end
  end
  for _, b in ipairs(blocks) do
    b.text = table.concat(b.lines, "\n")
    b.lines = nil
  end
  return blocks
end

---@param text string
---@return boolean
function M.has_content(text)
  return text:match("%S") ~= nil
end

---Whether the AI has the last word: the last block is an AI message (a
---`>>>` block not followed by a `<<<` block).
---@param text string
---@return boolean
function M.ends_with_ai(text)
  local blocks = M.parse(text)
  return blocks[#blocks].role == "ai"
end

---@param text string
---@return boolean
function M.has_ai(text)
  for _, b in ipairs(M.parse(text)) do
    if b.role == "ai" then return true end
  end
  return false
end

---What goes to the agent: annotations with some content, except those it
---has already answered last (nothing for it to do until the user replies).
---@param text string
---@return boolean
function M.exportable(text)
  return M.has_content(text) and not M.ends_with_ai(text)
end

return M
