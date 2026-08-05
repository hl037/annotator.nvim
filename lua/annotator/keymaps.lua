local actions = require("annotator.actions")

local M = {}

---Install buffer-local keymaps for `bufnr` per `cfg.keymaps` and each
---type's `keymap` (see `lua/annotator/config.lua`). None are bound by
---default — only entries actually set in the config produce a mapping.
---Pure binding layer: the actual behavior lives in `annotator.actions`.
---@param bufnr integer
---@param cfg table full annotator config
function M.setup(bufnr, cfg)
  if cfg.keymaps.create then
    vim.keymap.set("n", cfg.keymaps.create, function()
      actions.create(bufnr)
    end, { buffer = bufnr, desc = "Annotator: create annotation" })

    vim.keymap.set("x", cfg.keymaps.create, "<Esc><Cmd>lua require('annotator.actions').create_visual()<CR>",
      { buffer = bufnr, desc = "Annotator: create annotation" })
  end

  if cfg.keymaps.extend_forward then
    vim.keymap.set("n", cfg.keymaps.extend_forward, function()
      actions.extend_forward(bufnr)
    end, { buffer = bufnr, desc = "Annotator: extend previous annotation forward" })
  end

  if cfg.keymaps.extend_backward then
    vim.keymap.set("n", cfg.keymaps.extend_backward, function()
      actions.extend_backward(bufnr)
    end, { buffer = bufnr, desc = "Annotator: extend next annotation backward" })
  end

  if cfg.keymaps.shrink_forward then
    vim.keymap.set("n", cfg.keymaps.shrink_forward, function()
      actions.shrink_forward(bufnr)
    end, { buffer = bufnr, desc = "Annotator: shrink annotation from the start" })
  end

  if cfg.keymaps.shrink_backward then
    vim.keymap.set("n", cfg.keymaps.shrink_backward, function()
      actions.shrink_backward(bufnr)
    end, { buffer = bufnr, desc = "Annotator: shrink annotation from the end" })
  end

  if cfg.keymaps.edit_comment then
    vim.keymap.set("n", cfg.keymaps.edit_comment, function()
      actions.edit_comment(bufnr)
    end, { buffer = bufnr, desc = "Annotator: edit comment" })
  end

  if cfg.keymaps.delete then
    vim.keymap.set("n", cfg.keymaps.delete, function()
      actions.delete(bufnr)
    end, { buffer = bufnr, desc = "Annotator: delete annotation" })
  end

  if cfg.keymaps.relocate then
    vim.keymap.set("n", cfg.keymaps.relocate, function()
      actions.relocate(bufnr)
    end, { buffer = bufnr, desc = "Annotator: relocate an annotation here" })

    vim.keymap.set("x", cfg.keymaps.relocate, "<Esc><Cmd>lua require('annotator.actions').relocate_visual()<CR>",
      { buffer = bufnr, desc = "Annotator: relocate an annotation here" })
  end

  -- Per-type keymaps: create an annotation of that type directly, no
  -- type-selection prompt (normal mode: cursor line, visual mode: selection).
  for name, type_def in pairs(cfg.types) do
    if type_def.keymap then
      vim.keymap.set("n", type_def.keymap, function()
        actions.create(bufnr, { type = name })
      end, { buffer = bufnr, desc = "Annotator: create " .. name })

      vim.keymap.set("x", type_def.keymap,
        ("<Esc><Cmd>lua require('annotator.actions').create_visual(%q)<CR>"):format(name),
        { buffer = bufnr, desc = "Annotator: create " .. name })
    end
  end
end

return M
