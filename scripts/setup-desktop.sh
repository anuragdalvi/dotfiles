#!/bin/sh
# Optional terminal emulator and fonts for desktop hosts; skip on SSH-only hosts.
set -eu

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
. "$script_dir/lib.sh"

setup_macos() {
  has brew || die 'Install Homebrew first.'
  if [ ! -d /Applications/iTerm.app ] && [ ! -d "$HOME/Applications/iTerm.app" ]; then
    brew install --cask iterm2
  fi
  brew list --cask font-jetbrains-mono-nerd-font >/dev/null 2>&1 ||
    brew install --cask font-jetbrains-mono-nerd-font
  brew list --cask font-noto-sans-mono >/dev/null 2>&1 ||
    brew install --cask font-noto-sans-mono
}

setup_linux() {
  has nix || die 'Linux desktop packages require Nix; otherwise install WezTerm, kitty, Noto Sans Mono, JetBrainsMono Nerd Font, and Noto Nerd Font manually.'
  set --
  has wl-copy || set -- "$@" nixpkgs#wl-clipboard
  has xclip || set -- "$@" nixpkgs#xclip
  has fc-cache || set -- "$@" nixpkgs#fontconfig
  has wezterm || set -- "$@" nixpkgs#wezterm
  has kitty || set -- "$@" nixpkgs#kitty
  [ -d "$HOME/.nix-profile/share/fonts/truetype/NerdFonts/JetBrainsMono" ] ||
    set -- "$@" nixpkgs#nerd-fonts.jetbrains-mono
  if ! has fc-list || ! fc-list 'Noto Sans Mono' family | grep -qx 'Noto Sans Mono'; then
    set -- "$@" nixpkgs#noto-fonts
  fi
  if ! has fc-list || ! fc-list 'NotoSansM Nerd Font Mono' family | grep -qx 'NotoSansM Nerd Font Mono'; then
    set -- "$@" nixpkgs#nerd-fonts.noto
  fi
  [ "$#" -eq 0 ] || nix_profile_install "$@"

  # Expose profile fonts to Fontconfig on non-NixOS desktops.
  font_dir="${XDG_DATA_HOME:-"$HOME/.local/share"}/fonts"
  mkdir -p "$font_dir"
  ln -sfn "$HOME/.nix-profile/share/fonts" "$font_dir/dotfiles-nix"
  if has fc-cache; then fc-cache -f "$font_dir"; fi
}

case $(uname -s) in
  Darwin) setup_macos ;;
  Linux) setup_linux ;;
  *) die 'Unsupported desktop platform.' ;;
esac
