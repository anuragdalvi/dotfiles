#!/bin/sh
# Install the shared CLI inventory (dependencies.tsv). Tools that are already
# on PATH are left alone; only the gaps are installed.
set -eu

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
. "$script_dir/lib.sh"
inventory="$script_dir/dependencies.tsv"

usage() {
  printf 'Usage: %s [--check|--dry-run] [--group=core|workspace|editor]\n' "$0" >&2
  exit 2
}

group=all
action=install
for arg in "$@"; do
  case $arg in
    --check) action=check ;;
    --dry-run) action=plan ;;
    --group=core | --group=workspace | --group=editor) group=${arg#--group=} ;;
    *) usage ;;
  esac
done

backend=none
if has brew; then
  backend=brew
elif [ "$(uname -s)" = Linux ] && has nix; then
  backend=nix
fi

# Print the inventory rows that belong to the selected group.
selected_dependencies() {
  while read -r category executable formula installable; do
    case $category in '' | '#'*) continue ;; esac
    [ "$group" = all ] || [ "$category" = "$group" ] || continue
    printf '%s %s %s %s\n' "$category" "$executable" "$formula" "$installable"
  done <"$inventory"
}

# GitHub CLI extensions are not on PATH; ask gh which ones are installed.
has_gh_extension() {
  has gh && gh extension list 2>/dev/null |
    awk -v repo="$1" '{ for (i = 1; i <= NF; i++) if ($i == repo) found = 1 } END { exit !found }'
}

# has_tool EXECUTABLE PACKAGE
has_tool() {
  case $2 in gh:*) has_gh_extension "${2#gh:}"; return ;; esac
  case $1 in
    zsh-autosuggestions)
      # A sourced Zsh plugin; look where zshrc looks for it.
      for plugin in \
        "$HOME/.zsh/zsh-autosuggestions/zsh-autosuggestions.zsh" \
        /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh \
        /usr/local/share/zsh-autosuggestions/zsh-autosuggestions.zsh \
        "$HOME/.nix-profile/share/zsh-autosuggestions/zsh-autosuggestions.zsh" \
        /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh; do
        [ ! -r "$plugin" ] || return 0
      done
      has "$1"
      ;;
    fd) has fd || has fdfind ;; # Ubuntu's fd-find package installs fdfind.
    *) has "$1" ;;
  esac
}

missing=0
unavailable=false
needs_backend=false
extensions=''
set --
# A here-document keeps the loop in this shell so "set --" collects packages.
while read -r category executable formula installable; do
  [ -n "$executable" ] || continue
  has_tool "$executable" "$formula" && continue
  missing=$((missing + 1))
  printf 'Missing %s (%s)\n' "$executable" "$category"
  case $formula in
    gh:*)
      extensions="$extensions ${formula#gh:}"
      continue
      ;;
  esac
  needs_backend=true
  case $backend in
    brew)
      if [ "$formula" != - ]; then
        set -- "$@" "$formula"
      elif [ "$(uname -s)" = Darwin ]; then
        printf 'Install the macOS Command Line Tools first: xcode-select --install\n' >&2
        unavailable=true
      else
        printf 'Install a system C compiler first (Ubuntu: sudo apt install build-essential).\n' >&2
        unavailable=true
      fi
      ;;
    nix) set -- "$@" "$installable" ;;
  esac
done <<EOF
$(selected_dependencies)
EOF

if [ "$action" = check ]; then
  [ "$missing" -eq 0 ] || exit 1
elif [ "$missing" -gt 0 ]; then
  if [ "$needs_backend" = true ] && [ "$backend" = none ]; then
    die 'Install Homebrew (macOS/Linux) or Nix (Linux), then rerun setup.'
  fi
  [ "$unavailable" = false ] || exit 1
  if [ "$action" = plan ]; then
    if [ "$#" -gt 0 ]; then
      printf 'Would install with %s:' "$backend"
      printf ' %s' "$@"
      printf '\n'
    fi
    [ -z "$extensions" ] || printf 'Would install gh extensions:%s\n' "$extensions"
  else
    if [ "$#" -gt 0 ] && [ "$backend" = brew ]; then
      brew install "$@"
    elif [ "$#" -gt 0 ]; then
      # Terraform's BUSL license requires this opt-in when using nixpkgs.
      NIXPKGS_ALLOW_UNFREE=1
      export NIXPKGS_ALLOW_UNFREE
      nix_profile_install --impure "$@"
    fi
    skip_extensions=false
    if [ -n "$extensions" ]; then
      has gh || die 'GitHub CLI extensions need gh; run setup without --group to install it.'
      # gh refuses to install extensions, even public ones, until logged in.
      if gh auth status >/dev/null 2>&1; then
        for extension in $extensions; do gh extension install "$extension"; done
      else
        skip_extensions=true
        printf 'Skipping gh extensions (%s): run "gh auth login", then rerun setup.\n' "${extensions# }" >&2
      fi
    fi
    # Fail clearly if a package did not expose the expected executable.
    while read -r _ executable formula _; do
      [ -n "$executable" ] || continue
      case $formula in gh:*) [ "$skip_extensions" = false ] || continue ;; esac
      has_tool "$executable" "$formula" ||
        die "Installation did not expose $executable."
    done <<EOF
$(selected_dependencies)
EOF
  fi
fi

# vim.pack and vim.lsp.config in this configuration require Neovim 0.12+.
if [ "$action" != plan ] && { [ "$group" = all ] || [ "$group" = core ]; }; then
  nvim --headless -u NONE -i NONE \
    '+lua if vim.fn.has("nvim-0.12") == 0 then print("Neovim 0.12+ is required; upgrade Neovim with your package manager"); vim.cmd.cquit() end' '+qa!'
fi
