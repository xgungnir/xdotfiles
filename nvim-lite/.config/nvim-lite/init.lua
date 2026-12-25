-- Lightweight Neovim profile, launched via `nv` (NVIM_APPNAME=nvim-lite).

vim.g.mapleader = ';'
vim.g.maplocalleader = ','

vim.pack.add({
  'https://github.com/nvim-mini/mini.nvim',
  'https://github.com/MagicDuck/grug-far.nvim',
})

-- Sensible defaults: number, ignorecase/smartcase, mouse, undofile, etc.
require('mini.basics').setup({
  mappings = { basic = false },
})

vim.o.clipboard = 'unnamedplus'
vim.o.inccommand = 'split'
vim.o.expandtab = true
vim.o.shiftwidth = 2
vim.o.tabstop = 2
vim.o.softtabstop = 2

require('mini.pick').setup()
require('grug-far').setup({ icons = { enabled = false } })

vim.keymap.set('n', '<leader>ff', '<Cmd>Pick files<CR>', { desc = 'Find files' })
vim.keymap.set('n', '<leader>fg', '<Cmd>Pick grep_live<CR>', { desc = 'Live grep' })
vim.keymap.set('n', '<leader>sr', '<Cmd>GrugFar<CR>', { desc = 'Search/replace (project)' })
vim.keymap.set('x', '<leader>sr', function()
  require('grug-far').with_visual_selection({ prefills = { paths = vim.fn.expand('%') } })
end, { desc = 'Search/replace selection (current file)' })

-- Nvim 0.12 has no built-in `:packupdate`, and user commands must start with
-- an uppercase letter, so this wraps vim.pack.update() as `:PackUpdate`.
-- Remove this block once on Nvim 0.13+, which ships `:packupdate` natively.
--
--   :PackUpdate              update all plugins
--   :PackUpdate mini.nvim    update only the named plugin(s)
--   :PackUpdate!             restore revisions from nvim-pack-lock.json (offline)
--
-- Updates open a confirm buffer: `:w` applies, `:q` cancels.
-- Commit nvim-pack-lock.json after an update you want to keep.
vim.api.nvim_create_user_command('PackUpdate', function(opts)
  local names = #opts.fargs > 0 and opts.fargs or nil
  vim.pack.update(names, opts.bang and { offline = true, target = 'lockfile' } or nil)
end, {
  bang = true,
  nargs = '*',
  complete = function()
    return vim.tbl_map(function(p) return p.spec.name end, vim.pack.get())
  end,
})
