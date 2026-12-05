local M = {}

---@type table|nil
M.config = nil

local augroup = vim.api.nvim_create_augroup("Annotator", { clear = true })

---The explorer's own scratch buffer has its own dedicated bindings
---(delete, dd, undo/redo — see `lua/annotator/explorer/init.lua`); it must
---never get the generic per-buffer action keymaps or live-tracking meant
---for regular file buffers, or re-entering it (e.g. clicking into the
---window) would silently overwrite those with the wrong ones.
---@param bufnr integer
---@return boolean
local function is_explorer_buffer(bufnr)
  return vim.bo[bufnr].filetype == "annotator-explorer"
end

---Whether `a`'s live extmark (if any) still spans exactly the lines its
---anchor recorded for that zone. False for no-live-extmark too, so callers
---can use this as the single "does this annotation need relocating?" check.
---@param bufnr integer
---@param a Annotation
---@return boolean
local function zone_matches_anchor(bufnr, a)
  local extmarks = require("annotator.extmarks")
  local zone = extmarks.current_zone(a.id)
  if not zone then return false end
  local anchor = a.anchor
  if not anchor or not anchor.content then return false end

  local expected = {}
  for i = anchor.zone_offset.start + 1, anchor.zone_offset["end"] + 1 do
    table.insert(expected, anchor.content[i])
  end
  local actual = vim.api.nvim_buf_get_lines(bufnr, zone.start_line - 1, zone.end_line, false)
  return vim.deep_equal(expected, actual)
end

---Relocate any annotations of `bufnr`'s file whose live position (if any)
---no longer matches their anchor: a fresh buffer load in a new session (no
---extmark yet), but also a buffer reloaded from disk — manually (`:e[!]`)
---or externally (file changed outside Neovim, autoread/`:checktime`) —
---where an existing extmark survived nvim's line-diff remap but may now be
---pointing at the wrong content.
---@param bufnr integer
local function relocate_stale_annotations(bufnr)
  local store = require("annotator.store")
  local model = require("annotator.model")
  local relocate = require("annotator.relocate")

  local relpath = model.relpath(bufnr)
  local changed = false
  for _, a in ipairs(store.global:for_file(relpath)) do
    if not zone_matches_anchor(bufnr, a) then
      relocate.try_relocate(bufnr, a)
      changed = true
    end
  end

  -- try_relocate mutates annotation.state (e.g. to "orphan") directly,
  -- bypassing the undo.record pipeline that normally triggers an explorer
  -- re-render on any mutation — without this, an explorer already open
  -- when the buffer gets (re)loaded would keep showing stale content
  if changed then
    local ok, explorer = pcall(require, "annotator.explorer")
    if ok and explorer.is_open() and explorer.state.target_bufnr == bufnr then
      explorer.render(bufnr)
    end
  end
end

---Whether the heavy part of the plugin (store, live tracking, relocation,
---persistence hooks) has been switched on. See `M.activate`.
M.active = false

---Cheap, always-on part: config, types, and the buffer-local keymaps that
---are the entry points to the first annotation action. Nothing is read
---from disk and no live tracking runs until `M.activate()`.
---@param opts table|nil
function M.setup(opts)
  M.config = require("annotator.config").merge(opts)
  require("annotator.types").setup(M.config.types)
  M.config.orphan.hl = require("annotator.util").resolve_hl("orphan", M.config.orphan.hl)

  -- (re)setup returns to the lazy state; the augroup clear also drops
  -- every autocmd `activate` had installed
  M.active = false
  vim.api.nvim_clear_autocmds({ group = augroup })
  vim.api.nvim_create_autocmd({ "BufEnter" }, {
    group = augroup,
    callback = function(args)
      if not vim.api.nvim_buf_is_valid(args.buf) then return end
      if is_explorer_buffer(args.buf) then return end
      require("annotator.keymaps").setup(args.buf, M.config)
      if M.active then require("annotator.tracker").attach(args.buf) end
    end,
  })

  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) and not is_explorer_buffer(bufnr) then
      require("annotator.keymaps").setup(bufnr, M.config)
    end
  end
end

---Switch the plugin on, once (idempotent). Called by the first annotation
---action — an annotation actually being created (type chosen, or a typed
---keymap), <CR> in the type menu (toggles the explorer), any other action
---on existing annotations, and the user commands — never by `setup()`.
---Loads the store, installs the autocmds (relocation on buffer (re)load,
---save on write/exit), then catches up on the buffers that
---are already loaded: their annotations are relocated and live tracking is
---attached, since the events that would have done it already fired.
function M.activate()
  if M.active or not M.config then return end
  M.active = true
  require("annotator.persist").load(M.config.store)

  -- BufReadPost covers both a fresh load in a new session AND a buffer
  -- reloaded from disk after an external change (manual `:e[!]`, or
  -- autoread/`:checktime` picking up a change made outside Neovim).
  -- FileChangedShellPost is added as a belt-and-braces net for the latter.
  -- NOTE: do NOT add BufReadCmd here (or any other *Cmd event) — Neovim
  -- treats a *Cmd autocmd as fully replacing its own default handling for
  -- that event, so a BufReadCmd callback that doesn't itself read the file
  -- silently disables Neovim's normal file loading (this shipped once and
  -- broke opening/reloading any file — see git history).
  vim.api.nvim_create_autocmd({ "BufReadPost", "FileChangedShellPost" }, {
    group = augroup,
    callback = function(args)
      vim.schedule(function()
        if vim.api.nvim_buf_is_valid(args.buf) then
          relocate_stale_annotations(args.buf)
        end
      end)
    end,
  })
  vim.api.nvim_create_autocmd({ "VimLeavePre", "BufWritePost" }, {
    group = augroup,
    callback = function()
      require("annotator.persist").save_now(M.config.store)
    end,
  })

  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) and not is_explorer_buffer(bufnr) then
      relocate_stale_annotations(bufnr)
      require("annotator.tracker").attach(bufnr)
    end
  end
end

return M
