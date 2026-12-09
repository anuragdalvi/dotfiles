local M = {}

-- install.sh links this directory, so the real path leads back to the repository.
local source = debug.getinfo(1, 'S').source:sub(2)
local repository = vim.fs.root(vim.uv.fs_realpath(source) or source, '.git')

-- Sourced plugins are listed in the inventory but are not executables.
local not_executable = { ['zsh-autosuggestions'] = true }

-- Rows of scripts/dependencies.tsv, the inventory setup installs.
local function inventory()
  local path = repository and vim.fs.joinpath(repository, 'scripts', 'dependencies.tsv')
  if not path or vim.fn.filereadable(path) ~= 1 then return nil, path end
  local tools, extensions = {}, {}
  for _, line in ipairs(vim.fn.readfile(path)) do
    local executable, package = line:match('^%s*[^#%s]+%s+(%S+)%s+(%S+)')
    local extension = package and package:match('^gh:(.+)')
    if extension then
      extensions[#extensions + 1] = extension
    elseif executable and not not_executable[executable] then
      tools[#tools + 1] = executable
    end
  end
  return { tools = tools, extensions = extensions }
end

local function check_gh_extensions(extensions)
  if #extensions == 0 or vim.fn.executable('gh') ~= 1 then return end
  local installed = vim.system({ 'gh', 'extension', 'list' }, { text = true }):wait(5000).stdout or ''
  for _, extension in ipairs(extensions) do
    if installed:find(extension, 1, true) then
      vim.health.ok('gh extension: ' .. extension)
    else
      vim.health.warn('gh extension ' .. extension .. ' is missing', { 'Run scripts/setup-workspace.sh' })
    end
  end
end

function M.check()
  vim.health.start('Dotfiles development tools')
  local found, path = inventory()
  if not found then
    vim.health.error('Tool inventory not found: ' .. tostring(path), { 'Link the configuration with install.sh' })
    found = { tools = {}, extensions = {} }
  end
  local tools = found.tools
  -- gofmt ships with Go rather than as its own package.
  table.insert(tools, 'gofmt')
  vim.list_extend(tools, { 'rustup', 'cargo', 'rust-analyzer', 'rustfmt', 'cargo-clippy' })
  for _, tool in ipairs(tools) do
    if tool == 'fd' then tool = require('dotfiles.tools').fd() or 'fd' end
    if vim.fn.executable(tool) == 1 then
      vim.health.ok(tool .. ': ' .. vim.fn.exepath(tool))
    else
      vim.health.warn(tool .. ' is missing', { 'Run scripts/setup-nvim.sh' })
    end
  end
  check_gh_extensions(found.extensions)

  local python = vim.fn.stdpath('data') .. '/python-tools/bin/python'
  if vim.fn.executable(python) ~= 1 then
    vim.health.warn('Python editor tools environment is missing', { 'Run scripts/setup-nvim.sh' })
  elseif vim.system({ python, '-c', 'import pytest, debugpy' }):wait(3000).code == 0 then
    vim.health.ok('Python test/debug tools: ' .. python)
  else
    vim.health.warn('pytest/debugpy unavailable in editor tools environment', { 'Run scripts/setup-nvim.sh' })
  end

  local delve = vim.fn.stdpath('data') .. '/delve-go124/bin/dlv'
  if vim.fn.executable(delve) == 1 then
    vim.health.ok('Delve compatibility adapter: ' .. delve)
  else
    vim.health.warn('Go 1.21-1.24 debug adapter missing', { 'Run scripts/setup-nvim.sh' })
  end

  vim.health.info('Current project root: ' .. require('dotfiles.project').root())
  vim.health.info('Use :ConformInfo and :FormatInfo for formatter availability and timing')
end

vim.api.nvim_create_user_command('DotfilesHealth', function() vim.cmd('checkhealth dotfiles') end, {})
return M
