#!/bin/sh
set -eu
# Ubuntu's fd-find package names the executable fdfind.
fd=fd
if ! command -v fd >/dev/null 2>&1 && command -v fdfind >/dev/null 2>&1; then fd=fdfind; fi
for tool in sesh fzf tmux zoxide "$fd"; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    printf 'Missing %s. Run scripts/setup-workspace.sh.\n' "$tool" >&2
    exit 1
  fi
done
# fd walks in parallel and skips hidden and gitignored folders; ~/Library and
# the Go module cache hold most of home's folders, so a depth-first find took
# minutes to reach ~/Documents. Strip fd's trailing slash from directories.
# fzf runs reload commands in a new shell, so expand $folders into the binding.
folders="$fd --type d --exclude /Library --exclude /go/pkg --exclude node_modules . \"\$HOME\" 2>/dev/null | sed 's:/\$::'"
# Treat cancelling the picker as a successful no-op; quote paths with spaces.
selection=$(sesh list | fzf --reverse --border --prompt='Session> ' \
  --header='Ctrl-f: browse folders in home | Ctrl-s: sessions' \
  --bind="ctrl-f:change-prompt(Folder> )+reload($folders)" \
  --bind='ctrl-s:change-prompt(Session> )+reload(sesh list)') || exit 0
[ -n "$selection" ] || exit 0
exec sesh connect "$selection"
