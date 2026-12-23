#!/usr/bin/env python3
"""Self-check for the claude function in system/function: a real zsh with stand-ins for claude and filen-sync."""
import os
import pty
import re
import select
import sys
import tempfile
import time

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CLAUDE = '#!/bin/bash\necho "CLAUDE<$*>"\nexit 7\n'
FILEN_SYNC = '#!/bin/bash\ntrap "exit 0" INT\necho PULL >&2\n[ ! -e "$SLOW" ] || timeout --foreground 20 sleep 20\n'

# command -> should it fetch sessions first?
COMMANDS = {
    'claude': True,
    'claude --resume': True,
    'claude -c': True,
    'claude mcp list': False,
    'claude -p hi': False,
    'claude --model x -p "a b"': False,
    'claude --version': False,
    'claude | cat': False,
}


class Shell:
    def __init__(self, env):
        pid, self.fd = pty.fork()
        if pid == 0:
            os.environ.update(env)
            os.execvp('zsh', ['zsh', '-fi'])

    def send(self, text, wait=1.0):
        os.write(self.fd, text.encode())
        out, end = b'', time.time() + wait
        while time.time() < end:
            if select.select([self.fd], [], [], 0.05)[0]:
                out += os.read(self.fd, 65536)
        return out.decode(errors='replace')


def main():
    failed = False
    with tempfile.TemporaryDirectory() as d:
        for name, text in (('claude', CLAUDE), ('filen-sync', FILEN_SYNC)):
            with open(f'{d}/{name}', 'w') as f:
                f.write(text)
            os.chmod(f'{d}/{name}', 0o755)
        shell = Shell({'PATH': f'{d}:{os.environ["PATH"]}', 'SLOW': f'{d}/slow'})
        shell.send(f'. {REPO}/system/function; PS1=; unsetopt prompt_cr prompt_sp zle\r')

        def report(name, ok, out):
            nonlocal failed
            failed |= not ok
            print(f'ok    {name}' if ok else f'FAIL  {name}: {out!r}')

        for command, fetches in COMMANDS.items():
            out = shell.send(f'{command}; echo "rc=$?"\r')
            fetched = bool(re.search('^PULL', out, re.M))
            started = bool(re.search('^CLAUDE<', out, re.M))
            exit_code = 'rc=0' if '|' in command else 'rc=7'
            report(command, fetched == fetches and started and exit_code in out, out)

        open(f'{d}/slow', 'w').close()
        shell.send('claude --resume\r')
        out = shell.send('\x03', 1.5)
        report('Ctrl-C while waiting starts Claude', 'CLAUDE<--resume>' in out, out)
    return failed


if __name__ == '__main__':
    sys.exit(main())
