-- Run ruby-lsp through mise from the project root. This picks the project's
-- Ruby (and the ruby-lsp gem installed for it), even when Neovim was started
-- from another directory. ruby-lsp needs the project's Ruby and bundle to
-- index gems, which go-to-definition depends on.
-- Installed into each new Ruby by mise via ~/.default-gems (dotfiles: default-gems).
---@type vim.lsp.Config
return {
  cmd = function(dispatchers, config)
    local cmd = vim.fn.executable 'mise' == 1 and { 'mise', 'exec', '--', 'ruby-lsp' } or { 'ruby-lsp' }
    local root = config and (config.cmd_cwd or config.root_dir)
    return vim.lsp.rpc.start(cmd, dispatchers, root and { cwd = root } or nil)
  end,
}
