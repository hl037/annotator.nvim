if vim.g.loaded_annotator then
  return
end
vim.g.loaded_annotator = true

-- Each command works on the store, so each activates the (lazy) plugin
-- first: exporting before the store is loaded would write an empty file.
vim.api.nvim_create_user_command("AnnotatorApplyFeedback", function()
  require("annotator").activate()
  local cfg = require("annotator").config.store
  local applied, found = require("annotator.persist.feedback").apply(cfg)
  -- an explicit command must never be silent, even when there is nothing to apply
  if applied == 0 then
    if found > 0 then
      vim.notify(string.format("annotator: nothing new: the %d answer(s) in %s are already applied", found, cfg.export_path))
    elseif vim.fn.filereadable(cfg.export_path) == 0 then
      vim.notify("annotator: no export file at " .. cfg.export_path, vim.log.levels.WARN)
    else
      vim.notify("annotator: no answer (`>>>` block) or [TYPE]: found in " .. cfg.export_path)
    end
  end
end, {})

vim.api.nvim_create_user_command("AnnotatorExplorerToggle", function()
  require("annotator.explorer").toggle()
end, {})

vim.api.nvim_create_user_command("AnnotatorExport", function()
  require("annotator").activate()
  require("annotator.persist.export").regenerate(require("annotator").config.store)
end, {})
