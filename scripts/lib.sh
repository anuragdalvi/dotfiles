# Shared helpers for the POSIX setup scripts. Source it; do not execute it:
#   . "$script_dir/lib.sh"

# Tools installed by Homebrew, Nix, Go, uv, or vendor installers must be
# visible to setup even before ~/.zshrc has been linked or sourced.
PATH="$HOME/.local/bin:$HOME/.opencode/bin:${CARGO_HOME:-$HOME/.cargo}/bin:$HOME/.nix-profile/bin:$HOME/go/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
export PATH

die() {
  printf '%s\n' "$*" >&2
  exit 1
}

has() {
  command -v "$1" >/dev/null 2>&1
}

# Install into the user's Nix profile without requiring flakes in nix.conf.
nix_profile_install() {
  nix --extra-experimental-features 'nix-command flakes' profile install "$@"
}
