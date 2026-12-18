-- Plugins are installed by vim.pack and pinned in nvim-pack-lock.json.
-- Entries are GitHub "owner/repo" names, or tables when a version is pinned.
local specs = {
  -- Navigation, search, and UI
  'folke/snacks.nvim',
  { 'stevearc/oil.nvim', version = 'v2.16.0' },
  { 'ibhagwan/fzf-lua', version = '05e44d38de0a79c11fba5f7bf8138791b1dbdd1e' },
  'tinted-theming/tinted-vim',
  'lukas-reineke/indent-blankline.nvim',
  'zyudneko/indent-rainbowline.nvim',
  'stevearc/aerial.nvim',
  'nvim-tree/nvim-tree.lua',
  'nvim-tree/nvim-web-devicons',
  'nvim-lualine/lualine.nvim',
  'nvim-treesitter/nvim-treesitter',
  'MeanderingProgrammer/render-markdown.nvim',
  'folke/which-key.nvim',
  'folke/trouble.nvim',
  'folke/flash.nvim',
  'mrjones2014/smart-splits.nvim',
  'smart-splits-nvim/backend-tmux',

  -- Git and version control
  'nvim-lua/plenary.nvim',
  'pwntester/octo.nvim',
  'NeogitOrg/neogit',
  'lewis6991/gitsigns.nvim',
  'sindrets/diffview.nvim',
  'NicolasGB/jj.nvim',
  'CoreyKaylor/diffbandit.nvim',
  'linrongbin16/gitlinker.nvim',

  -- Editing, formatting, and completion
  'stevearc/conform.nvim',
  'windwp/nvim-autopairs',
  'nvim-mini/mini.ai',
  'nvim-mini/mini.surround',
  'MagicDuck/grug-far.nvim',
  'gbprod/yanky.nvim',
  'rafamadriz/friendly-snippets',
  { 'Saghen/blink.cmp', version = 'v1.7.0' },

  -- Databases
  'tpope/vim-dadbod',
  'kristijanhusak/vim-dadbod-ui',
  'kristijanhusak/vim-dadbod-completion',

  -- Tests, debugging, and sessions
  'nvim-neotest/nvim-nio',
  'nvim-neotest/neotest',
  'nvim-neotest/neotest-python',
  'fredrikaverpil/neotest-golang',
  'mfussenegger/nvim-dap',
  'rcarriga/nvim-dap-ui',
  'leoluz/nvim-dap-go',
  'mfussenegger/nvim-dap-python',
  'folke/persistence.nvim',
  { 'epwalsh/pomo.nvim', version = 'v0.7.0' },

  -- AI agents
  'folke/sidekick.nvim',
}

local plugins = {}
for _, spec in ipairs(specs) do
  local repo = type(spec) == 'string' and spec or spec[1]
  plugins[#plugins + 1] = {
    src = 'https://github.com/' .. repo,
    version = type(spec) == 'table' and spec.version or nil,
  }
end
vim.pack.add(plugins, { confirm = false })
