#!/bin/sh
# Link this repository's configuration into $HOME and, unless --links-only is
# given, install the shared tool inventory and editor tooling.
set -eu

usage() {
  printf 'Usage: %s [--links-only]\n' "$0" >&2
  exit 2
}

setup_dependencies=true
for arg in "$@"; do
  case $arg in
    --links-only) setup_dependencies=false ;;
    *) usage ;;
  esac
done

DOTFILES=${DOTFILES:-"$HOME/dotfiles"}
CONFIG_HOME=${XDG_CONFIG_HOME:-"$HOME/.config"}
BACKUP_DIR=${XDG_STATE_HOME:-"$HOME/.local/state"}/dotfiles-backups/$(date +%Y%m%d-%H%M%S)

if [ ! -e "$DOTFILES/.git" ]; then
  printf 'Expected the dotfiles repository at %s\n' "$DOTFILES" >&2
  exit 1
fi
DOTFILES=$(CDPATH='' cd "$DOTFILES" && pwd -P)
. "$DOTFILES/scripts/lib.sh"

# Symlink a tracked file into place, moving any existing target to BACKUP_DIR.
link_file() {
  src=$1
  dest=$2

  if [ ! -e "$src" ]; then
    printf 'Missing tracked source; leaving target unchanged: %s\n' "$src" >&2
    return 1
  fi

  mkdir -p "$(dirname "$dest")"

  # Existing directory-level links can already make both paths the same file.
  if [ -e "$dest" ] && [ "$src" -ef "$dest" ]; then
    printf 'Already active through parent link: %s\n' "$dest"
    return
  fi

  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then
    printf 'Already linked: %s\n' "$dest"
    return
  fi

  if [ -e "$dest" ] || [ -L "$dest" ]; then
    backup="$BACKUP_DIR/${dest#"$HOME"/}"
    mkdir -p "$(dirname "$backup")"
    mv "$dest" "$backup"
    printf 'Backed up %s to %s\n' "$dest" "$backup"
  fi

  ln -sfn "$src" "$dest"
  printf 'Linked %s\n' "$dest"
}

# VS Code is always linked; Cursor shares its settings when it is installed.
link_editor_settings() {
  app_support=$1
  for editor in Code Cursor; do
    user_dir="$app_support/$editor/User"
    [ "$editor" = Code ] || [ -d "$user_dir" ] || continue
    link_file "$DOTFILES/vscode/settings.json" "$user_dir/settings.json"
    link_file "$DOTFILES/vscode/keybindings.json" "$user_dir/keybindings.json"
  done
}

# Fail before touching $HOME if a required tool cannot be installed.
if [ "$setup_dependencies" = true ]; then
  sh "$DOTFILES/scripts/setup-dependencies.sh"
fi

link_file "$DOTFILES/zshrc" "$HOME/.zshrc"
link_file "$DOTFILES/.config/tmux/tmux.conf" "$CONFIG_HOME/tmux/tmux.conf"
link_file "$DOTFILES/.config/tmux/agent-session.py" "$CONFIG_HOME/tmux/agent-session.py"
# Older Ubuntu tmux releases do not discover the XDG configuration path.
link_file "$DOTFILES/.config/tmux/tmux.conf" "$HOME/.tmux.conf"
link_file "$DOTFILES/.config/worktrunk/config.toml" "$CONFIG_HOME/worktrunk/config.toml"
link_file "$DOTFILES/.config/sesh/sesh.toml" "$CONFIG_HOME/sesh/sesh.toml"
link_file "$DOTFILES/.config/sesh/picker.sh" "$CONFIG_HOME/sesh/picker.sh"
link_file "$DOTFILES/.config/nvim/init.lua" "$CONFIG_HOME/nvim/init.lua"
link_file "$DOTFILES/.config/nvim/lua/dotfiles" "$CONFIG_HOME/nvim/lua/dotfiles"
link_file "$DOTFILES/.config/nvim/nvim-pack-lock.json" "$CONFIG_HOME/nvim/nvim-pack-lock.json"
link_file "$DOTFILES/.config/herdr/config.toml" "$CONFIG_HOME/herdr/config.toml"
link_file "$DOTFILES/.config/lazygit/config.yml" "$CONFIG_HOME/lazygit/config.yml"
link_file "$DOTFILES/.config/gh-dash/config.yml" "$CONFIG_HOME/gh-dash/config.yml"
link_file "$DOTFILES/.config/opencode/opencode.jsonc" "$CONFIG_HOME/opencode/opencode.jsonc"
link_file "$DOTFILES/.config/opencode/tui.json" "$CONFIG_HOME/opencode/tui.json"
link_file "$DOTFILES/.config/opencode/agent/reviewer.md" "$CONFIG_HOME/opencode/agent/reviewer.md"
link_file "$DOTFILES/.config/opencode/command/review.md" "$CONFIG_HOME/opencode/command/review.md"

case $(uname -s) in
  Linux)
    link_file "$DOTFILES/.config/wezterm/wezterm.lua" "$CONFIG_HOME/wezterm/wezterm.lua"
    link_editor_settings "$CONFIG_HOME"
    ;;
  Darwin)
    # Lazygit uses this native path when launched without XDG_CONFIG_HOME.
    link_file "$DOTFILES/.config/lazygit/config.yml" "$HOME/Library/Application Support/lazygit/config.yml"
    link_editor_settings "$HOME/Library/Application Support"
    printf 'iTerm2: enable Preferences > Profiles > Keys > Natural Text Editing.\n'
    ;;
  *)
    printf 'Unsupported OS; linked only portable configuration.\n' >&2
    ;;
esac

# Editor parsers compile against the linked Neovim configuration.
if [ "$setup_dependencies" = true ]; then
  sh "$DOTFILES/scripts/setup-nvim.sh"
  herdr integration install opencode
fi
