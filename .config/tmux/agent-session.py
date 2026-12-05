#!/usr/bin/env python3
"""Create/reopen a Worktrunk worktree with a tmux editor and persistent Sidekick agent.

Worktrunk owns the worktree itself (path template, hooks, reuse); this script
adds the tmux workspace and the Sidekick agent inside its editor.
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

# Folders searched by --repo for local clones, overridable in ~/.zshrc.local.
DEFAULT_REPO_ROOTS = '~/repos:~/projects:~/code'

# tmux session option recording which worktree a session belongs to. Neovim's
# dotfiles.ai module reads it to close the session when a worktree is removed.
OWNER_OPTION = '@dotfiles_worktree'


def run(args, cwd=None, check=True):
    result = subprocess.run(args, cwd=cwd, text=True, capture_output=True)
    if check and result.returncode:
        raise RuntimeError(result.stderr.strip() or result.stdout.strip() or 'Command failed: ' + args[0])
    return result


def git(directory, *args, check=True):
    return run(['git', '-C', str(directory), *args], check=check)


def wt(directory, *args):
    # Worktrunk reports progress on stderr; keep stdout free for --no-switch JSON.
    result = subprocess.run(['wt', '-C', str(directory), *args], text=True, stdout=subprocess.PIPE, stderr=sys.stderr)
    if result.returncode:
        raise RuntimeError('wt ' + args[0] + ' failed')
    return result.stdout


def worktrees(directory):
    return [item for item in json.loads(wt(directory, 'list', '--format=json'))['items'] if item.get('worktree')]


def find_branch(entries, branch):
    return next((entry for entry in entries if entry.get('branch') == branch), None)


def require_executables(*names):
    for name in names:
        if not shutil.which(name):
            raise RuntimeError(f'Missing executable: {name} (run scripts/setup-workspace.sh)')


def github_name(url):
    """'owner/repo' from an SSH or HTTPS remote URL, lowercased for comparison."""
    match = re.search(r'[:/]([^/:]+/[^/]+?)(?:\.git)?/?$', url.strip())
    return match.group(1).lower() if match else None


def find_checkout(repo):
    """The local clone whose origin is GitHub repository 'owner/repo'."""
    roots = [Path(root).expanduser() for root in os.environ.get('DOTFILES_REPO_ROOTS', DEFAULT_REPO_ROOTS).split(':')]
    for root in (root for root in roots if root.is_dir()):
        # Clones live directly under a root (~/repos/name) or one level deeper (~/repos/owner/name).
        for child in sorted(root.iterdir()):
            candidates = [child] if (child / '.git').exists() else sorted(child.glob('*/.git'))
            for candidate in candidates:
                path = candidate.parent if candidate.name == '.git' else candidate
                origin = git(path, 'remote', 'get-url', 'origin', check=False).stdout
                if github_name(origin) == repo.lower():
                    return path
    searched = ':'.join(str(root) for root in roots)
    raise RuntimeError(f'No local clone of {repo} in {searched}; clone it there or set DOTFILES_REPO_ROOTS')


def parse_args():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('branch', nargs='?', help='task branch (new or existing)')
    parser.add_argument('--base', help='start a new branch at this ref; default is current HEAD')
    start = parser.add_mutually_exclusive_group()
    start.add_argument('--from', dest='directory', default=os.getcwd(), help='repository or worktree to start from')
    start.add_argument('--repo', help='start from the local clone of this GitHub owner/repo (see DOTFILES_REPO_ROOTS)')
    parser.add_argument('--fetch', action='store_true', help='fetch the branch from origin first, e.g. for a PR')
    parser.add_argument('--prompt', action='store_true', help='ask for the branch interactively')
    parser.add_argument('--no-switch', action='store_true', help='print workspace JSON without attaching/switching')
    parser.add_argument('--list', action='store_true', help="list this repository's worktrees")
    return parser, parser.parse_args()


def validate_branch(directory, branch):
    valid = git(directory, 'check-ref-format', '--branch', branch, check=False)
    if valid.returncode or valid.stdout.strip() != branch:
        raise RuntimeError('Invalid branch name: ' + branch)


def ensure_worktree(directory, branch, base):
    """Create or reuse the branch's worktree; return (path, primary checkout path)."""
    entries = worktrees(directory)
    existing = find_branch(entries, branch)
    if existing and existing['worktree']['main']:
        raise RuntimeError('That branch is checked out in the primary checkout; choose a separate task branch')

    def has_ref(ref):
        return git(directory, 'show-ref', '--verify', '--quiet', ref, check=False).returncode == 0

    exists = existing is not None or has_ref('refs/heads/' + branch)
    # A pull request branch someone else pushed exists only as origin/<branch>.
    remote = None if exists else 'origin/' + branch
    if remote and not has_ref('refs/remotes/' + remote):
        remote = None
    if (exists or remote) and base:
        raise RuntimeError('--base only applies to a new branch')
    command = ['switch', branch, '--no-cd']
    if not exists:
        # Start at the remote branch or the invoking checkout's commit
        # (Worktrunk otherwise defaults to the default branch).
        ref = (remote or base or 'HEAD') + '^{commit}'
        commit = git(directory, 'rev-parse', '--verify', '--end-of-options', ref).stdout.strip()
        command += ['--create', '--base', commit]
    wt(directory, *command)
    created = find_branch(worktrees(directory), branch)
    if not created:
        raise RuntimeError('Worktrunk did not create a worktree for ' + branch)
    target = Path(created['worktree']['path']).resolve()
    if remote:
        git(target, 'branch', '--set-upstream-to', remote, branch)
    primary = next(entry for entry in entries if entry['worktree']['main'])
    return target, Path(primary['worktree']['path'])


def session_name(primary, branch, target):
    """A readable, tmux-safe name that stays unique per worktree path."""
    slug = re.sub(r'[^A-Za-z0-9_-]+', '-', branch).strip('-')[:48]
    repo_slug = re.sub(r'[^A-Za-z0-9_-]+', '-', primary.name)[:28]
    identity = hashlib.sha256(str(target).encode()).hexdigest()[:8]
    return f'{repo_slug}-{slug[:28]}-{identity}'


def ensure_session(name, target):
    """Reuse this worktree's tmux session, or start Neovim with the agent and a shell."""
    if run(['tmux', 'has-session', '-t', name], check=False).returncode == 0:
        owner = run(['tmux', 'show-options', '-qv', '-t', name, OWNER_OPTION]).stdout.strip()
        if owner != str(target):
            raise RuntimeError('An unrelated tmux session already uses the name: ' + name)
        return
    editor = [shutil.which('nvim'), '-c', "lua require('dotfiles.ai').open()", '.']
    run(['tmux', 'new-session', '-d', '-s', name, '-n', 'code', '-c', str(target), *editor])
    run(['tmux', 'set-option', '-t', name, OWNER_OPTION, str(target)])
    run(['tmux', 'new-window', '-d', '-t', name + ':', '-n', 'shell', '-c', str(target)])


def main():
    parser, args = parse_args()
    directory = find_checkout(args.repo) if args.repo else Path(args.directory).expanduser().resolve()
    git(directory, 'rev-parse', '--show-toplevel')  # Fail before any mutation outside a Git repo.
    require_executables('wt')
    if args.list:
        for entry in worktrees(directory):
            print(entry.get('branch') or 'detached', entry['worktree']['path'], sep='\t')
        return
    # The agent CLI itself is checked by dotfiles.ai, which knows the
    # machine-local command from ~/.config/nvim/agents.lua.
    require_executables('tmux', 'nvim')

    branch = args.branch
    if args.prompt and not branch:
        branch = input('New agent worktree branch (e.g. agent/fix-auth): ').strip()
        if not branch:
            return
    if not branch:
        parser.error('provide a task branch, --prompt, or --list')
    validate_branch(directory, branch)
    if args.fetch:
        git(directory, 'fetch', '--quiet', 'origin', branch)

    target, primary = ensure_worktree(directory, branch, args.base)
    name = session_name(primary, branch, target)
    ensure_session(name, target)
    if shutil.which('zoxide'):
        run(['zoxide', 'add', str(target)], check=False)

    if args.no_switch:
        print(json.dumps({'session': name, 'worktree': str(target), 'branch': branch}))
    elif os.environ.get('TMUX'):
        run(['tmux', 'switch-client', '-t', name])
    else:
        os.execvp('tmux', ['tmux', 'attach-session', '-t', name])


if __name__ == '__main__':
    try:
        main()
    except (RuntimeError, OSError, EOFError, KeyboardInterrupt) as error:
        print(str(error) or 'Cancelled', file=sys.stderr)
        sys.exit(1)
