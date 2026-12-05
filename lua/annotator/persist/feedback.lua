local store = require("annotator.store")
local undo = require("annotator.undo")
local types = require("annotator.types")
local dialogue = require("annotator.dialogue")

local M = {}

local HEADER = "^## %[([%w_]+)%]"

---@param lines string[]
---@return integer[] indexes of every section header line
local function section_starts(lines)
  local starts = {}
  for i, line in ipairs(lines) do
    if line:match(HEADER) then table.insert(starts, i) end
  end
  return starts
end

---Drop leading and trailing whitespace-only lines.
---@param lines string[]
---@return string[]
local function trim_blank(lines)
  local first, last = 1, #lines
  while first <= last and not lines[first]:match("%S") do first = first + 1 end
  while last >= first and not lines[last]:match("%S") do last = last - 1 end
  return vim.list_slice(lines, first, last)
end

---@param lines string[]
---@return string[]
local function nonblank(lines)
  return vim.tbl_filter(function(l) return l:match("%S") ~= nil end, lines)
end

---Whether `body` starts with `stored` (both compared without their blank
---lines: the export separates the dialogue from what the agent appends with
---a blank line the store doesn't keep).
---@param body string[]
---@param stored string[] non-blank lines
---@return integer|nil index of the last `body` line belonging to `stored`, nil if it doesn't start with it
local function consume_prefix(body, stored)
  local k = 0
  for i, l in ipairs(body) do
    if k == #stored then return i - 1 end
    if l:match("%S") then
      if l ~= stored[k + 1] then return nil end
      k = k + 1
    end
  end
  return k == #stored and #body or nil
end

---@class FeedbackSection
---@field appended string|nil the AI block(s) the agent added after the exported dialogue
---@field type string|nil the type asked by a `[TYPE]:` line
---@field answered boolean the section carries an AI message (new or already stored)
---@field problem string|nil why the section can't be imported

---Read what the agent added to one section of the markdown export.
---
---A section is `## [id] type (file:a-b)`, a blank line, then the
---annotation's dialogue exactly as stored (`dialogue.lua`). The agent
---appends below it a block starting with `>>>`, and optionally a
---`[TYPE]: x` line. The section is compared with the stored dialogue:
---  - it starts with it           -> whatever follows is the agent's input;
---  - it is the beginning of it   -> already imported (or the user went on
---                                   since): nothing to do;
---  - otherwise                   -> the dialogue changed since the export
---                                   (or the agent edited it): not imported.
---@param lines string[]
---@param first integer header line index
---@param last integer last line index of the section
---@param comment string the annotation's current dialogue
---@return FeedbackSection
local function parse_section(lines, first, last, comment)
  local body = trim_blank(vim.list_slice(lines, first + 1, last))
  local stored = nonblank(vim.split(comment, "\n", { plain = true }))

  local result = { answered = dialogue.has_ai(comment) }
  local consumed = consume_prefix(body, stored)
  if not consumed then
    local body_nb = nonblank(body)
    for i, l in ipairs(body_nb) do
      if stored[i] ~= l then
        result.problem = "its dialogue changed since the export (re-export, or answer again from a fresh export)"
        break
      end
    end
    return result -- else: the file is just older than the dialogue, nothing to import
  end

  local added = {}
  for i = consumed + 1, #body do
    local type_name = body[i]:match("^%[TYPE%]:%s*(%S+)%s*$")
    if type_name then
      result.type = type_name
    else
      table.insert(added, body[i])
    end
  end
  added = trim_blank(added)
  if #added == 0 then return result end

  if dialogue.marker(added[1]) ~= "ai" then
    result.problem = "text added after the dialogue must start with a `>>>` line"
    return result
  end
  for _, l in ipairs(added) do
    if dialogue.marker(l) == "user" then
      result.problem = "a `<<<` block is the user's: the agent may only add `>>>` blocks"
      return result
    end
  end
  result.appended = table.concat(added, "\n")
  result.answered = true
  return result
end

---Apply the agent's answers found in the markdown export file
---(`export_path`): for each section where the agent appended a `>>>` block
---and/or a `[TYPE]:` line, append the block to the annotation's dialogue
---and/or change its type. The whole batch is one undo step
---(`undo.record`), which also re-renders the explorer. Idempotent: a
---section already included in the stored dialogue changes nothing, so
---re-reading an already-applied file is harmless. Only ever called
---explicitly (`:AnnotatorApplyFeedback`): nothing triggers it on its own.
---@param cfg table config.store
---@return integer applied count of annotations changed
---@return integer found count of sections carrying an AI message or a type (applied or already up to date)
function M.apply(cfg)
  if cfg.export_format ~= "markdown" then
    vim.notify("annotator: feedback requires export_format = \"markdown\"", vim.log.levels.WARN)
    return 0, 0
  end
  if vim.fn.filereadable(cfg.export_path) == 0 then return 0, 0 end
  local lines = vim.fn.readfile(cfg.export_path)

  local starts = section_starts(lines)
  local applied, found_count = 0, 0
  undo.record(function()
    for n, first in ipairs(starts) do
      local last = (starts[n + 1] or (#lines + 1)) - 1
      local id = lines[first]:match(HEADER)
      local a = store.global:get(id)
      if not a then
        vim.notify(string.format("annotator: feedback referenced unknown id %s", id), vim.log.levels.WARN)
      else
        local found = parse_section(lines, first, last, a.comment)
        if found.problem then
          vim.notify(string.format("annotator: feedback for %s not imported: %s", id, found.problem), vim.log.levels.WARN)
        else
          if found.answered or found.type then found_count = found_count + 1 end
          if found.type and not types.get(found.type) then
            vim.notify(string.format("annotator: feedback for %s asks for type %q, not an allowed type: type kept",
              id, found.type), vim.log.levels.WARN)
            found.type = nil
          end
          local before = { type = a.type, comment = a.comment }
          local after = {
            type = found.type or before.type,
            comment = found.appended
              and ((before.comment:gsub("%s+$", "")) .. (before.comment:match("%S") and "\n" or "") .. found.appended)
              or before.comment,
          }
          if after.type ~= before.type or after.comment ~= before.comment then
            store.global:update_feedback(id, after)
            undo.push_fields_change(id, before, after)
            require("annotator.extmarks").refresh(a)
            applied = applied + 1
          end
        end
      end
    end
  end)

  if applied > 0 then
    require("annotator.util").schedule_save()
    vim.notify(string.format("annotator: %d feedback applied", applied))
  end
  return applied, found_count
end

return M
