local wezterm = require 'wezterm'
local config = wezterm.config_builder()

config.font_size = 18.0
config.font = wezterm.font_with_fallback { 'Noto Sans Mono', 'JetBrainsMono Nerd Font Mono' }
config.default_prog = { '/bin/zsh', '-l' }
config.default_cwd = wezterm.home_dir
config.keys = {
  {
    key = 't',
    mods = 'CTRL|SHIFT',
    action = wezterm.action.SpawnCommandInNewTab { cwd = wezterm.home_dir },
  },
  {
    key = 'w',
    mods = 'CTRL|SHIFT',
    action = wezterm.action.DisableDefaultAssignment,
  },
  -- Give tmux and Neovim an unambiguous Shift+Enter (CSI u) so it can reach
  -- Neovim mappings such as the Sidekick prompt newline. Other programs keep
  -- receiving a plain Enter, since shells would print the raw sequence.
  {
    key = 'Enter',
    mods = 'SHIFT',
    action = wezterm.action_callback(function(window, pane)
      local process = pane:get_foreground_process_name() or ''
      if process:match('/tmux$') or process:match('/nvim$') then
        window:perform_action(wezterm.action.SendString('\x1b[13;2u'), pane)
      else
        window:perform_action(wezterm.action.SendKey { key = 'Enter' }, pane)
      end
    end),
  },
}
config.enable_tab_bar = false
config.scrollback_lines = 10000
config.check_for_updates = false
config.color_scheme = 'Tokyo Night Storm'
config.window_padding = { left = 4, right = 4, top = 4, bottom = 4 }

-- Machine-specific overrides that should not be committed to dotfiles.
-- local.lua returns a function that receives and edits config.
local config_home = os.getenv('XDG_CONFIG_HOME') or (wezterm.home_dir .. '/.config')
local local_path = config_home .. '/wezterm/local.lua'
local local_file = io.open(local_path, 'r')
if local_file then
  local_file:close()
  wezterm.add_to_config_reload_watch_list(local_path)
  local ok, err = pcall(function() dofile(local_path)(config) end)
  if not ok then
    wezterm.log_error('Failed to load ' .. local_path .. ': ' .. tostring(err))
  end
end

return config
