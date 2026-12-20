"""Run with python3 tests/install.py; links into a temporary HOME, never the real one."""

import os
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def main():
    # Gate on the uname command, like install.sh, so a PATH shim exercises both.
    system = subprocess.run(['uname', '-s'], text=True, capture_output=True).stdout.strip()
    with tempfile.TemporaryDirectory(prefix='dotfiles-install-') as temporary:
        home = Path(temporary).resolve()
        env = {key: value for key, value in os.environ.items() if not key.startswith('XDG_')}
        env.update(HOME=str(home), DOTFILES=str(ROOT))

        def install(*args):
            return subprocess.run(
                ['sh', str(ROOT / 'install.sh'), '--links-only', *args], env=env, text=True, capture_output=True
            )

        opencode = home / '.config/opencode'
        skills = home / '.claude/skills'
        # State left by an earlier layout, by work-only setup, and by other apps.
        (home / '.zshrc').write_text('existing\n')
        (opencode / 'agent').mkdir(parents=True)
        (opencode / 'agent/reviewer.md').symlink_to(ROOT / '.config/opencode/agent/reviewer.md')
        (opencode / 'agents').mkdir()
        (opencode / 'agents/work-only.md').write_text('local agent\n')
        (opencode / 'agents/foreign.md').symlink_to(home / 'elsewhere/missing.md')
        (skills / 'synced').mkdir(parents=True)

        # Without the opencode-agent-skills repository, everything else still links.
        bare = install()
        assert bare.returncode == 0, bare.stderr
        assert 'clone opencode-agent-skills' in bare.stderr
        assert (home / '.config/gh-dash/config.yml').is_symlink()
        if system == 'Linux':
            kitty = ROOT / '.config/kitty'
            assert (home / '.config/kitty/kitty.conf').resolve() == kitty / 'kitty.conf'
            assert (home / '.config/kitty/tokyo-night-storm.conf').resolve() == kitty / 'tokyo-night-storm.conf'
            assert (home / '.config/kitty/kitty.app.png').resolve() == kitty / 'kitty.app.png'
            icons = home / '.local/share/icons/hicolor'
            assert (icons / '512x512/apps/kitty.png').resolve() == kitty / 'kitty.app.png'
            assert (icons / '256x256/apps/kitty.png').resolve() == kitty / 'kitty.app.png'
        assert not (opencode / 'AGENTS.md').exists(), 'Linked rules that do not exist'

        # The opencode-agent-skills repository: agents, commands, and a skill with references.
        local = home / 'opencode-agent-skills/opencode'
        for name in ('agents/code-review.md', 'agents/deploy.md', 'commands/review.md', 'AGENTS.md'):
            (local / name).parent.mkdir(parents=True, exist_ok=True)
            (local / name).write_text(name + '\n')
        (local / 'skills/code-review/references').mkdir(parents=True)
        (local / 'skills/code-review/SKILL.md').write_text('review skill\n')
        (local / 'skills/code-review/references/go.md').write_text('go\n')

        first = install()
        assert first.returncode == 0, first.stderr
        agents = opencode / 'agents'
        assert (agents / 'code-review.md').resolve() == local / 'agents/code-review.md'
        assert (agents / 'deploy.md').resolve() == local / 'agents/deploy.md'
        assert (opencode / 'commands/review.md').resolve() == local / 'commands/review.md'
        assert (opencode / 'AGENTS.md').resolve() == local / 'AGENTS.md', 'Global rules not linked'
        assert (skills / 'code-review').resolve() == local / 'skills/code-review'
        assert (skills / 'code-review/references/go.md').read_text() == 'go\n', 'Skill references not reachable'

        assert not (opencode / 'agent').exists(), 'Stale legacy link directory was kept'
        assert (agents / 'work-only.md').read_text() == 'local agent\n'
        assert (agents / 'foreign.md').is_symlink(), 'Removed a link this repo does not own'
        assert (skills / 'synced').is_dir(), 'Touched an app-managed skill folder'
        backups = list((home / '.local/state/dotfiles-backups').glob('*/.zshrc'))
        assert len(backups) == 1 and backups[0].read_text() == 'existing\n'

        second = install()
        assert second.returncode == 0, second.stderr
        changed = [line for line in second.stdout.splitlines() if line.startswith(('Linked', 'Backed up', 'Removed'))]
        assert not changed, 'Second run was not idempotent: ' + repr(changed)

        # Removing a skill or an agent removes its link without leaving a backup.
        shutil.rmtree(local / 'skills/code-review')
        (local / 'agents/deploy.md').unlink()
        third = install()
        assert third.returncode == 0, third.stderr
        assert not (skills / 'code-review').is_symlink(), 'Stale skill link was kept'
        assert not (agents / 'deploy.md').is_symlink(), 'Stale local link was kept'
        assert 'Backed up' not in third.stdout, third.stdout

        assert install('--bogus').returncode == 2

    print('Install checks passed: links, agents and skills, backups, stale pruning, idempotency')


if __name__ == '__main__':
    main()
