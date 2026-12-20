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
# The opencode-agent-skills repository (agents, commands, and skills), cloned
# beside this one; personal and work machines can each use their own.
DOTFILES_LOCAL=${DOTFILES_LOCAL:-"$HOME/opencode-agent-skills"}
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

  # A dangling link holds no data worth backing up, e.g. after a file was
  # moved out of this repository or DOTFILES_LOCAL.
  if [ -L "$dest" ] && [ ! -e "$dest" ]; then
    rm "$dest"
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

# link_entries DEST_DIR SRC_DIR...
# Link each entry of the source directories separately, so unmanaged files can
# live beside them in DEST_DIR. An entry in an earlier source directory wins
# over one with the same name in a later one.
link_entries() {
  dest_dir=$1
  shift
  seen='/'
  for src_dir in "$@"; do
    for src in "$src_dir"/*; do
      [ -e "$src" ] || continue
      name=${src##*/}
      case $seen in */"$name"/*) continue ;; esac
      seen="$seen$name/"
      link_file "$src" "$dest_dir/$name"
    done
  done
  prune_stale_links "$dest_dir"
}

# Remove links into this repository or DOTFILES_LOCAL whose source was renamed
# or deleted. Links owned by anything else are left alone.
prune_stale_links() {
  [ -d "$1" ] || return 0
  for link in "$1"/*; do
    [ -L "$link" ] && [ ! -e "$link" ] || continue
    case $(readlink "$link") in
      "$DOTFILES"/* | "$DOTFILES_LOCAL"/*)
        rm "$link"
        printf 'Removed stale link %s\n' "$link"
        ;;
    esac
  done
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
link_file "$DOTFILES/.config/opencode/kubernetes-mcp.toml" "$CONFIG_HOME/opencode/kubernetes-mcp.toml"
link_file "$DOTFILES/.config/opencode/tui.json" "$CONFIG_HOME/opencode/tui.json"
# Agents, commands, and skills come from the opencode-agent-skills repository.
if [ ! -d "$DOTFILES_LOCAL/opencode" ]; then
  printf 'No OpenCode agents or skills linked: clone opencode-agent-skills to %s (or set DOTFILES_LOCAL).\n' "$DOTFILES_LOCAL" >&2
fi
for kind in agents commands; do
  link_entries "$CONFIG_HOME/opencode/$kind" "$DOTFILES_LOCAL/opencode/$kind"
done
# Rules for every session; the per-machine opencode.jsonc loads through
# OPENCODE_CONFIG (see zshrc) rather than a link.
if [ -f "$DOTFILES_LOCAL/opencode/AGENTS.md" ]; then
  link_file "$DOTFILES_LOCAL/opencode/AGENTS.md" "$CONFIG_HOME/opencode/AGENTS.md"
fi
# Agent Skills (SKILL.md) are shared: OpenCode and Claude Code both read ~/.claude/skills.
link_entries "$HOME/.claude/skills" "$DOTFILES_LOCAL/opencode/skills"
# Earlier versions linked into OpenCode's singular directory names.
for legacy in agent command; do
  prune_stale_links "$CONFIG_HOME/opencode/$legacy"
  rmdir "$CONFIG_HOME/opencode/$legacy" 2>/dev/null || true
done

case $(uname -s) in
  Linux)
    link_file "$DOTFILES/.config/wezterm/wezterm.lua" "$CONFIG_HOME/wezterm/wezterm.lua"
    link_file "$DOTFILES/.config/kitty/kitty.conf" "$CONFIG_HOME/kitty/kitty.conf"
    link_file "$DOTFILES/.config/kitty/tokyo-night-storm.conf" "$CONFIG_HOME/kitty/tokyo-night-storm.conf"
    link_file "$DOTFILES/.config/kitty/kitty.app.png" "$CONFIG_HOME/kitty/kitty.app.png"
    # Override kitty's launcher icon; the icon theme picks the closest size first,
    # so match the 256x256 kitty ships as well as the full-size 512x512.
    link_file "$DOTFILES/.config/kitty/kitty.app.png" "${XDG_DATA_HOME:-"$HOME/.local/share"}/icons/hicolor/512x512/apps/kitty.png"
    link_file "$DOTFILES/.config/kitty/kitty.app.png" "${XDG_DATA_HOME:-"$HOME/.local/share"}/icons/hicolor/256x256/apps/kitty.png"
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
