if vim.g.loaded_annotator then
  return
end
vim.g.loaded_annotator = true

vim.api.nvim_create_user_command("AnnotatorApplyFeedback", function()
  require("annotator.persist.feedback").apply(require("annotator").config.store)
end, {})

vim.api.nvim_create_user_command("AnnotatorExplorerToggle", function()
  require("annotator.explorer").toggle()
end, {})

vim.api.nvim_create_user_command("AnnotatorExport", function()
  require("annotator.persist.export").regenerate(require("annotator").config.store)
end, {})
