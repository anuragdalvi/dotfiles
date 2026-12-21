local M = {}

local agent_width = 60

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
    picker = 'snacks',
    mux = { enabled = true, backend = 'tmux', create = 'terminal' },
    tools = tools,
    win = {
      layout = 'right',
      split = { width = agent_width },
      keys = {
        -- Neovim's terminal only encodes Shift+Enter for kitty-protocol apps,
        -- but its child here is Sidekick's tmux client, so the agent got a
        -- plain Enter (submit). Hand tmux the CSI u sequence directly; tmux
        -- forwards it to the agents (which use modifyOtherKeys) as Shift+Enter.
        newline = { '<S-CR>', function(t) t:send('\27[13;2u') end, mode = 't', desc = 'insert newline in agent prompt' },
      },
    },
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
-- Zoom the agent split to full width, or back to its usual width. Resizing
-- the window resizes the tmux client inside it, so the agent redraws itself.
function M.zoom()
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == 'sidekick_terminal' then
      local width = vim.api.nvim_win_get_width(win)
      vim.api.nvim_win_set_width(win, width > agent_width and agent_width or vim.o.columns)
      return
    end
  end
  M.open()
end
local function send(message)
  local opts = options()
  if opts then require('sidekick.cli').send(vim.tbl_extend('force', opts, { msg = message, submit = false })) end
end
vim.keymap.set('n', '<Space>Aa', M.toggle, { desc = 'Toggle worktree agent' })
vim.keymap.set('n', '<Space>Am', M.zoom, { desc = 'Zoom agent window' })
vim.keymap.set({ 'n', 't' }, '<C-.>', M.toggle, { desc = 'Toggle worktree agent' })
vim.keymap.set('n', '<Space>Af', function()
  send('{file}')
end, { desc = 'Send file to agent' })
vim.keymap.set('x', '<Space>Av', function()
  send('{selection}')
end, { desc = 'Send selection to agent' })
-- Neovim's config dir is .../nvim; the workspace helper is a sibling under tmux.
local session_script = vim.fs.joinpath(vim.fs.dirname(vim.fn.stdpath('config')), 'tmux', 'agent-session.py')

-- Create or reopen a Worktrunk worktree + tmux workspace and switch to it.
function M.workspace(branch)
  local root = require('dotfiles.project').root()
  vim.system({ 'python3', session_script, '--no-switch', '--from', root, branch }, { text = true }, vim.schedule_wrap(function(result)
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
end
vim.keymap.set('n', '<Space>An', function()
  vim.ui.input({ prompt = 'New agent worktree branch: ' }, function(branch)
    if branch and vim.trim(branch) ~= '' then M.workspace(vim.trim(branch)) end
  end)
end, { desc = 'Create agent worktree workspace' })

-- Kill the tmux workspace agent-session.py opened for a worktree, if any.
local function kill_workspace(path)
  local sessions = vim.system({ 'tmux', 'list-sessions', '-F', '#{session_name}\t#{@dotfiles_worktree}' }, { text = true }):wait()
  for line in vim.gsplit(sessions.stdout or '', '\n', { trimempty = true }) do
    local name, owner = line:match('^(.-)\t(.*)$')
    if owner == path then vim.system({ 'tmux', 'kill-session', '-t', name }):wait() end
  end
end

-- Space A w: pick a task worktree. Enter opens its workspace, Ctrl-g runs
-- `wt merge` from it in a terminal tab, Ctrl-x removes it (and its tmux session).
vim.keymap.set('n', '<Space>Aw', function()
  if vim.fn.executable('wt') == 0 then
    return vim.notify('Install Worktrunk (wt) with scripts/setup-workspace.sh.', vim.log.levels.ERROR)
  end
  local root = require('dotfiles.project').root()
  local listed = vim.system({ 'wt', '-C', root, 'list', '--format=json' }, { text = true }):wait()
  if listed.code ~= 0 then return vim.notify(listed.stderr, vim.log.levels.ERROR) end
  local items = {}
  for _, item in ipairs(vim.json.decode(listed.stdout).items) do
    if item.branch and item.worktree and not item.worktree.main then
      local symbols = (item.display or {}).symbols or ''
      items[#items + 1] = { text = table.concat({ item.branch, symbols, item.worktree.path }, '  '), branch = item.branch, path = item.worktree.path }
    end
  end
  if #items == 0 then return vim.notify('No task worktrees; create one with Space A n') end
  require('snacks').picker.pick({
    source = 'worktrees',
    title = 'Worktree  enter: open  ctrl-g: merge  ctrl-x: remove',
    items = items,
    format = 'text',
    confirm = function(picker, item)
      picker:close()
      M.workspace(item.branch)
    end,
    actions = {
      merge = function(picker, item)
        picker:close()
        vim.cmd('tabnew | terminal wt -C ' .. vim.fn.shellescape(item.path) .. ' merge')
      end,
      remove = function(picker, item)
        picker:close()
        if vim.fs.normalize(item.path) == vim.fs.normalize(root) then
          return vim.notify('Leave this worktree before removing it', vim.log.levels.WARN)
        end
        if vim.fn.confirm('Remove worktree ' .. item.branch .. '?', '&Yes\n&No', 2) ~= 1 then return end
        kill_workspace(item.path)
        vim.system({ 'wt', '-C', root, 'remove', '--foreground', item.branch }, { text = true }, vim.schedule_wrap(function(result)
          if result.code ~= 0 then return vim.notify(result.stderr, vim.log.levels.ERROR) end
          vim.notify('Removed worktree ' .. item.branch)
        end))
      end,
    },
    win = { input = { keys = {
      ['<c-g>'] = { 'merge', mode = { 'n', 'i' } },
      ['<c-x>'] = { 'remove', mode = { 'n', 'i' } },
    } } },
  })
end, { desc = 'Pick agent worktree' })
return M
