"""Run with python3 tests/dependencies.py; never invokes real package managers."""

import os
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / 'scripts/setup-dependencies.sh'
HARNESS = r"""
mock_installed=0
command() {
  if [ "$1" != -v ]; then builtin command "$@"; return; fi
  case $2 in
    brew) [ "$TEST_BACKEND" = brew ]; return ;;
    nix) [ "$TEST_BACKEND" = nix ]; return ;;
  esac
  if [ "$mock_installed" = 0 ] || [ "$TEST_NO_EXPOSE" = 1 ]; then
    case " $TEST_MISSING " in *" $2 "*) return 1 ;; esac
  fi
  return 0
}
uname() { printf '%s\n' "$TEST_OS"; }
brew() {
  printf '%s\n' "$*" >> "$TEST_LOG"
  [ "$TEST_FAIL" = 0 ] || return 42
  mock_installed=1
}
nix() {
  printf '%s\n' "$*" >> "$TEST_LOG"
  [ "$TEST_FAIL" = 0 ] || return 42
  mock_installed=1
}
gh() {
  case "$1 $2" in
    'extension list')
      if [ "$mock_installed" = 0 ] || [ "$TEST_NO_EXPOSE" = 1 ]; then
        case " $TEST_MISSING " in *' gh-dash '*) return 0 ;; esac
      fi
      printf 'gh dash\tdlvhdr/gh-dash\tv4.0.0\n'
      ;;
    'extension install')
      printf 'gh %s\n' "$*" >> "$TEST_LOG"
      [ "$TEST_FAIL" = 0 ] || return 42
      mock_installed=1
      ;;
    *) return 1 ;;
  esac
}
nvim() { [ "$TEST_OLD_NVIM" = 0 ]; }
. "$0" "$@"
"""


def main():
    with tempfile.TemporaryDirectory(prefix='dotfiles-dependencies-') as temp:
        log = Path(temp) / 'packages.log'

        def run(*args, missing='', backend='brew', system='Darwin', fail=False, no_expose=False, old_nvim=False):
            log.write_text('')
            env = dict(
                os.environ,
                TEST_LOG=str(log),
                TEST_MISSING=missing,
                TEST_BACKEND=backend,
                TEST_OS=system,
                TEST_FAIL=str(int(fail)),
                TEST_NO_EXPOSE=str(int(no_expose)),
                TEST_OLD_NVIM=str(int(old_nvim)),
            )
            result = subprocess.run(
                ['bash', '-c', HARNESS, str(SCRIPT), *args], env=env, text=True, capture_output=True
            )
            return result, log.read_text()

        result, packages = run('--group=workspace', missing='wt jj python3 lazygit')
        assert result.returncode == 0, result.stderr
        assert packages.strip() == 'install python jj worktrunk lazygit', packages

        result, packages = run('--group=workspace')
        assert result.returncode == 0 and not packages, 'Reinstalled existing tools'

        # GitHub CLI extensions install through gh on any backend, even without brew/nix.
        result, packages = run('--group=workspace', missing='gh-dash', backend='none', system='Linux')
        assert result.returncode == 0, result.stderr
        assert packages.strip() == 'gh extension install dlvhdr/gh-dash', packages

        result, packages = run('--dry-run', '--group=workspace', missing='gh-dash wt')
        assert 'Would install gh extensions: dlvhdr/gh-dash' in result.stdout and not packages

        result, packages = run('--group=workspace', missing='gh-dash gh')
        assert result.returncode == 1 and 'need gh' in result.stderr and not packages

        result, packages = run('--check', '--group=workspace', missing='wt')
        assert result.returncode == 1 and 'Missing wt' in result.stdout and not packages

        result, packages = run('--dry-run', '--group=workspace', missing='wt')
        assert result.returncode == 0 and 'worktrunk' in result.stdout and not packages

        result, packages = run(
            '--group=editor', missing='gopls basedpyright-langserver dlv cc', backend='nix', system='Linux'
        )
        assert result.returncode == 0, result.stderr
        assert 'profile install --impure nixpkgs#gopls nixpkgs#basedpyright nixpkgs#delve nixpkgs#gcc' in packages

        result, packages = run('--group=workspace', missing='wt', backend='none', system='Linux')
        assert result.returncode == 1 and 'Install Homebrew' in result.stderr and not packages

        result, _ = run('--group=workspace', missing='wt', fail=True)
        assert result.returncode == 42, 'Package manager failure was swallowed'

        result, _ = run('--group=workspace', missing='wt', no_expose=True)
        assert result.returncode == 1 and 'did not expose wt' in result.stderr

        result, packages = run('--group=editor', missing='cc')
        assert result.returncode == 1 and 'xcode-select' in result.stderr and not packages

        result, _ = run('--check', old_nvim=True)
        assert result.returncode != 0, 'Old Neovim was accepted'

        result, packages = run('--invalid')
        assert result.returncode == 2 and not packages

    print('Dependency checks passed: mappings, gh extensions, audit, preview, idempotency, failures, guards')


if __name__ == '__main__':
    main()
