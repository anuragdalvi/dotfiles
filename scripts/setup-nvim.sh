#!/bin/sh
# Install editor tooling and parsers. Python tools use an isolated environment.
set -eu

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
. "$script_dir/lib.sh"

data_home=${XDG_DATA_HOME:-"$HOME/.local/share"}
tool_bin="$HOME/.local/bin"

# Install (and verify) the shared inventory before editor-specific tooling.
sh "$script_dir/setup-dependencies.sh"
sh "$script_dir/setup-rust.sh"

# Version-manager Go launchers may expose go without exposing gofmt.
if ! has gofmt; then
  go_root=$(go env GOROOT)
  [ -x "$go_root/bin/gofmt" ] || die "gofmt not found in GOROOT: $go_root"
  if [ -e "$tool_bin/gofmt" ] || [ -L "$tool_bin/gofmt" ]; then
    die "Existing $tool_bin/gofmt is not on PATH; add that directory to PATH."
  fi
  mkdir -p "$tool_bin"
  ln -s "$go_root/bin/gofmt" "$tool_bin/gofmt"
fi

python_tools="$data_home/nvim/python-tools"
[ -x "$python_tools/bin/python" ] || uv venv --python python3 "$python_tools"
uv pip install --python "$python_tools/bin/python" 'pytest>=8,<9' 'debugpy>=1.8,<2'

# Recent Delve releases drop support for older Go toolchains. Keep a compatible
# adapter for Go 1.21-1.24 without replacing the user's global dlv or Go version.
legacy_delve="$data_home/nvim/delve-go124/bin"
if [ ! -x "$legacy_delve/dlv" ]; then
  mkdir -p "$legacy_delve"
  GOBIN="$legacy_delve" go install github.com/go-delve/delve/cmd/dlv@v1.24.2
fi

# An explicit setup step keeps downloads and parser compilation off startup.
nvim --headless -i NONE \
  '+lua local ok, err = pcall(vim.cmd, "DotfilesParsers!"); if not ok then print(err); vim.cmd.cquit() end' \
  '+qa!'
