#!/bin/sh
set -eu

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
. "$script_dir/lib.sh"

if ! has rustup; then
  installer=$(mktemp)
  trap 'rm -f "$installer"' EXIT
  curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs -o "$installer"
  sh "$installer" -y --no-modify-path --profile minimal \
    --default-toolchain stable --component rust-analyzer,rust-src,rustfmt,clippy
else
  if ! default=$(rustup default); then
    rustup set profile minimal
    rustup default stable
    default=$(rustup default)
  fi
  rustup component add --toolchain "${default%% *}" rust-analyzer rust-src rustfmt clippy
fi
