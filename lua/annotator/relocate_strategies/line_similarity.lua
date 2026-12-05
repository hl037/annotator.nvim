---@param a string
---@param b string
---@return integer edit distance (Levenshtein)
local function levenshtein(a, b)
  local la, lb = #a, #b
  if la == 0 then return lb end
  if lb == 0 then return la end

  local prev = {}
  for j = 0, lb do
    prev[j] = j
  end

  for i = 1, la do
    local cur = { [0] = i }
    local ai = a:byte(i)
    for j = 1, lb do
      local cost = (ai == b:byte(j)) and 0 or 1
      cur[j] = math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
    end
    prev = cur
  end

  return prev[lb]
end

---@param a string
---@param b string
---@return number similarity in [0, 1], 1 = identical
local function line_similarity(a, b)
  local maxlen = math.max(#a, #b, 1)
  return 1 - (levenshtein(a, b) / maxlen)
end

---Cumulative (averaged) per-line edit-distance similarity over a sliding
---window the size of the anchor, tolerating small in-line edits (e.g. an
---added function argument) that would make an exact match fail even
---though most of the anchor's lines are still there verbatim.
---
---opts:
---  min_similarity (0..1, default 0.75): minimum average per-line
---    similarity for the best window to be accepted at all.
---  min_margin (0..1, default 0.1): minimum gap between the best and
---    second-best window's score, so a genuinely ambiguous file (several
---    near-identical candidates) is rejected rather than guessed at.
---@type RelocateStrategy
return function(anchor, buf_lines, opts)
  opts = opts or {}
  local min_similarity = opts.min_similarity or 0.75
  local min_margin = opts.min_margin or 0.1

  local window = #anchor.content
  if window == 0 or #buf_lines < window then return nil end

  local best_score, best_pos, second_best = -1, nil, -1

  for start0 = 0, #buf_lines - window do
    local total = 0
    for i = 1, window do
      total = total + line_similarity(anchor.content[i], buf_lines[start0 + i])
    end
    local score = total / window
    if score > best_score then
      second_best = best_score
      best_score = score
      best_pos = start0
    elseif score > second_best then
      second_best = score
    end
  end

  if not best_pos then return nil end
  if best_score < min_similarity then return nil end
  if (best_score - second_best) < min_margin then return nil end -- too ambiguous

  return {
    start_line = best_pos + anchor.zone_offset.start + 1,
    end_line = best_pos + anchor.zone_offset["end"] + 1,
  }
end
