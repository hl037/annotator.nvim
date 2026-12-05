---Exact-byte-match: the anchor's content found verbatim exactly once in
---the buffer. Zero or multiple matches -> no confident proposal (`nil`).
---@type RelocateStrategy
return function(anchor, buf_lines, _opts)
  local anchor_text = table.concat(anchor.content, "\n")
  local buf_text = table.concat(buf_lines, "\n")

  local first_s = buf_text:find(anchor_text, 1, true)
  if not first_s then return nil end
  local second_s = buf_text:find(anchor_text, first_s + 1, true)
  if second_s then return nil end -- ambiguous

  -- byte offset -> 0-indexed line number of the match start
  local prefix = buf_text:sub(1, first_s - 1)
  local _, newline_count = prefix:gsub("\n", "")
  local start0 = newline_count

  return {
    start_line = start0 + anchor.zone_offset.start + 1,
    end_line = start0 + anchor.zone_offset["end"] + 1,
  }
end
