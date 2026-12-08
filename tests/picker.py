"""Run with python3 tests/picker.py; uses dummy CLIs and never opens fzf."""

import os
import shutil
import subprocess
import tempfile
from pathlib import Path

PICKER = Path(__file__).resolve().parents[1] / '.config/sesh/picker.sh'
# Run the Ctrl-f reload command through a shell, as fzf does, then cancel.
FZF = r"""#!/bin/sh
for arg; do
  case $arg in --bind=ctrl-f:*) command=${arg#*'reload('}; sh -c "${command%')'}" > "$PICKER_LOG" ;; esac
done
exit 130
"""
# Print a folder under the searched directory with fd's trailing slash.
FD = '#!/bin/sh\nfor last; do :; done\nprintf "%s/Projects/\\n" "$last"\n'


def run(fd_name):
    with tempfile.TemporaryDirectory(prefix='dotfiles-picker-') as temporary:
        folder = Path(temporary)
        binaries = folder / 'bin'
        binaries.mkdir()
        stubs = {'fzf': FZF, 'sesh': '#!/bin/sh\n', 'tmux': '#!/bin/sh\n', 'zoxide': '#!/bin/sh\n'}
        if fd_name:
            stubs[fd_name] = FD
        for name, text in stubs.items():
            (binaries / name).write_text(text)
            (binaries / name).chmod(0o755)
        # Only the stubs are on PATH, so a real fd or fdfind cannot leak in.
        for name in ('sh', 'sed'):
            (binaries / name).symlink_to(shutil.which(name))
        home = folder / 'home with spaces'
        log = folder / 'reload.log'
        env = dict(os.environ, PATH=str(binaries), HOME=str(home), PICKER_LOG=str(log))
        result = subprocess.run([shutil.which('sh'), str(PICKER)], env=env, text=True, capture_output=True)
        return result, home, log.read_text() if log.exists() else ''


def main():
    # fd from Homebrew or Nix, and fdfind from Ubuntu's fd-find package.
    for name in ('fd', 'fdfind'):
        result, home, folders = run(name)
        assert result.returncode == 0, result.stderr
        assert folders == f'{home}/Projects\n', f'{name}: {folders!r}'

    result, _, _ = run(None)
    assert result.returncode == 1 and 'Missing fd' in result.stderr, result.stderr

    print('Picker checks passed: fd, fdfind, missing fd')


if __name__ == '__main__':
    main()
