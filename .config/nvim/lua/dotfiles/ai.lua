local M = {}

-- Machine-local agents live in ~/.config/nvim/agents.lua, which install.sh
-- does not link, so each machine can list its own CLIs without a commit:
--   return {
--     default = 'codex',
--     tools = {
--       codex = {},                                      -- Sidekick built-in
--       declawd = { cmd = { 'declawd', '--opencode' } }, -- any command
--     },
--   }
local function load_local()
  local path = vim.fs.joinpath(vim.fn.stdpath('config'), 'agents.lua')
  if vim.fn.filereadable(path) ~= 1 then return {} end
  local ok, result = pcall(dofile, path)
  if ok and type(result) == 'table' then return result end
  vim.notify('agents.lua: ' .. tostring(result), vim.log.levels.ERROR)
  return {}
end

local local_config = load_local()
-- Claude Code and Codex draw full-screen (tmux alternate screen, no history),
-- so Sidekick's tmux scrollback dump is empty. Let them scroll themselves.
local tools = vim.tbl_deep_extend('force', {
  opencode = {},
  claude = { native_scroll = true },
  codex = { native_scroll = true },
}, local_config.tools or {})
for _, tool in pairs(tools) do
  -- Sidekick attaches a managed tmux session in its terminal. Clear the
  -- outer TMUX marker so that client attachment is allowed inside Neovim.
  tool.env = vim.tbl_extend('keep', tool.env or {}, { TMUX = '' })
end
-- Remember the last agent picked with Space A s / :Agent across restarts;
-- agents.lua's `default` applies until one has been picked.
local last_agent = vim.fs.joinpath(vim.fn.stdpath('state'), 'sidekick-agent')
local function remembered()
  local ok, lines = pcall(vim.fn.readfile, last_agent)
  local name = ok and lines[1] or nil
  return name and tools[name] and name or nil
end
M.current = remembered() or local_config.default or 'opencode'

require('sidekick').setup({
  -- Sidekick runs agent CLIs only; completion stays with Blink/LSP.
  nes = { enabled = false },
  cli = {
    picker = 'fzf-lua',
    mux = { enabled = true, backend = 'tmux', create = 'terminal' },
    tools = tools,
    win = { layout = 'right', split = { width = 80 } },
  },
})

local function executable(name)
  local cmd = require('sidekick.config').get_tool(name).cmd
  return cmd and cmd[1]
end

local function options()
  local name = M.current
  for _, program in ipairs({ 'tmux', executable(name) or name }) do
    if vim.fn.executable(program) ~= 1 then
      vim.notify('Install ' .. program .. ' to use the ' .. name .. ' agent.', vim.log.levels.ERROR)
      return
    end
  end
  local directory = require('dotfiles.project').root()
  vim.cmd.tcd(vim.fn.fnameescape(vim.fs.root(directory, '.git') or directory))
  local state = require('sidekick.cli.state')
  -- Never send context to an agent belonging to a different worktree.
  local filter = { name = name, cwd = true, external = false }
  if #state.get(filter) == 0 then
    -- Start this tool explicitly: the CLI picker also lists agents in other
    -- directories, and its cwd filter excludes tools not started yet.
    state.attach({ tool = require('sidekick.config').get_tool(name) }, { show = false, focus = false })
  end
  return { name = name, filter = filter, focus = true }
end

-- Pick which configured agent Space A a / Ctrl-. / send use from now on.
function M.choose(name)
  if name and name ~= '' then
    if not tools[name] then return vim.notify('Unknown agent: ' .. name, vim.log.levels.ERROR) end
    M.current = name
    pcall(vim.fn.writefile, { name }, last_agent)
    return vim.notify('Agent: ' .. name)
  end
  local names = vim.tbl_keys(tools)
  table.sort(names)
  vim.ui.select(names, {
    prompt = 'Agent (current: ' .. M.current .. ')',
    format_item = function(item)
      local installed = vim.fn.executable(executable(item) or item) == 1
      return item .. (installed and '' or '  (not installed)')
    end,
  }, function(choice) if choice then M.choose(choice) end end)
end
vim.api.nvim_create_user_command('Agent', function(cmd) M.choose(cmd.args) end, {
  nargs = '?',
  complete = function() return vim.tbl_keys(tools) end,
})
vim.keymap.set('n', '<Space>As', function() M.choose() end, { desc = 'Switch agent CLI' })

function M.open()
  local opts = options()
  if opts then require('sidekick.cli').show(opts) end
end
function M.toggle()
  local opts = options()
  if opts then require('sidekick.cli').toggle(opts) end
end
local function send(message)
  local opts = options()
  if opts then require('sidekick.cli').send(vim.tbl_extend('force', opts, { msg = message, submit = false })) end
end
vim.keymap.set('n', '<Space>Aa', M.toggle, { desc = 'Toggle worktree agent' })
vim.keymap.set({ 'n', 't' }, '<C-.>', M.toggle, { desc = 'Toggle worktree agent' })
vim.keymap.set('n', '<Space>Af', function()
  send('{file}')
end, { desc = 'Send file to agent' })
vim.keymap.set('x', '<Space>Av', function()
  send('{selection}')
end, { desc = 'Send selection to agent' })
vim.keymap.set('n', '<Space>An', function()
  local root = require('dotfiles.project').root()
  vim.ui.input({ prompt = 'New agent worktree branch: ' }, function(branch)
    if not branch or vim.trim(branch) == '' then return end
    -- Neovim's config dir is .../nvim; the helper is a sibling under tmux.
    local script = vim.fs.joinpath(vim.fs.dirname(vim.fn.stdpath('config')), 'tmux', 'agent-session.py')
    vim.system({ 'python3', script, '--no-switch', '--from', root, branch }, { text = true }, vim.schedule_wrap(function(result)
      if result.code ~= 0 then
        vim.notify(result.stderr or 'Workspace creation failed', vim.log.levels.ERROR)
        return
      end
      local workspace = vim.json.decode(result.stdout)
      if vim.env.TMUX then
        local switched = vim.system({ 'tmux', 'switch-client', '-t', workspace.session }, { text = true }):wait()
        if switched.code ~= 0 then vim.notify(switched.stderr, vim.log.levels.ERROR) end
      else
        vim.notify('Workspace ready: tmux attach -t ' .. workspace.session)
      end
    end))
  end)
end, { desc = 'Create agent worktree workspace' })
return M
