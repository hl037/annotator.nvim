local M = {}

---Find the smallest treesitter node that encloses [start_line, end_line),
---then optionally walk up to a matching ancestor type. 0-indexed lines,
---end_line exclusive (matches nvim_buf_get_lines conventions).
---@param bufnr integer
---@param start_line integer 0-indexed
---@param end_line integer 0-indexed, exclusive
---@param node_types table<string, boolean>|nil set of node type names to walk up to; nil = immediate enclosing node
---@return { start: integer, ["end"]: integer }|nil 0-indexed inclusive line range, nil if no parser/node available
function M.enclosing_node_range(bufnr, start_line, end_line, node_types)
  local ok, parser = pcall(vim.treesitter.get_parser, bufnr)
  if not ok or not parser then
    return nil
  end

  local ok_tree, trees = pcall(function() return parser:parse() end)
  if not ok_tree or not trees or not trees[1] then
    return nil
  end

  local root = trees[1]:root()
  local last_line = math.max(end_line - 1, start_line)
  local node = root:named_descendant_for_range(start_line, 0, last_line, 0)
  if not node then
    return nil
  end

  if node_types and not vim.tbl_isempty(node_types) then
    local walker = node
    while walker do
      if node_types[walker:type()] then
        node = walker
        break
      end
      walker = walker:parent()
    end
  end

  local sr, _, er, ec = node:range()
  -- if the node ends exactly at column 0 of `er`, that line isn't really
  -- part of the node's content; treat the last content line as er - 1
  if ec == 0 and er > sr then
    er = er - 1
  end
  return { start = sr, ["end"] = er }
end

return M
