#!/bin/sh
# Install the CLI companions used by Zsh, tmux, and Neovim workspaces.
set -eu

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
exec sh "$script_dir/setup-dependencies.sh" --group=workspace "$@"
