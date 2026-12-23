#!/usr/bin/env python3
"""Self-check for scripts/zsh-history with made-up history in a temporary home. Takes about 20 s."""
import concurrent.futures
import importlib.machinery
import importlib.util
import os
import pty
import random
import select
import subprocess
import sys
import tempfile
import time

sys.dont_write_bytecode = True
REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOOL = f'{REPO}/scripts/zsh-history'
loader = importlib.machinery.SourceFileLoader('zsh_history', TOOL)
zh = importlib.util.module_from_spec(importlib.util.spec_from_loader('zsh_history', loader))
loader.exec_module(zh)


def entry(t, c):
    return b': %d:0;%s' % (t, c)


def text(items):
    return b''.join(e + b'\n' for e in items)


def random_history(seed):
    """Two machines type, delete, sync and lose data; both must end with the same, expected history."""
    r = random.Random(seed)
    skew, keep = r.choice([0, 0, 20, 120]), r.choice([5, 20, 1000, 1000])
    clock, own, hub = 1000, [b'', b''], [b'', b'']
    gone, hub_gone, typed, dead = [{}, {}], [{}, {}], {}, {}

    def sync(i):
        for h in hub_gone:
            for k, t in h.items():
                gone[i][k] = max(gone[i].get(k, -1), t)
        before = zh.entries(own[i])
        merged = zh.merge(before, [zh.entries(h) for h in hub], gone[i], keep)
        own[i] = hub[i] = text(before if merged is None else merged)
        hub_gone[i] = dict(gone[i])
        return merged is not None

    for _ in range(r.randint(5, 60)):
        i = r.randrange(2)
        clock += r.choice([1, 2, 5])
        now, action = clock - skew * i, r.random()
        if action < .5:
            sync(i)
            e = entry(now, b'c%d' % r.randrange(30))
            own[i] += e + b'\n'
            typed[zh.key(e)] = max(typed.get(zh.key(e), 0), now)
            sync(i)
        elif action < .65 and zh.entries(own[i]):
            e = r.choice(zh.entries(own[i]))
            k = zh.key(e)
            t = max(now, zh.used(zh.newest(zh.entries(own[i]))[k]))
            gone[i][k] = max(t, gone[i].get(k, -1))
            dead[k] = max(t, dead.get(k, -1))
            own[i] = text(x for x in zh.entries(own[i]) if zh.key(x) != k)
        elif action < .8:
            own[i] = own[i][:r.randrange(len(own[i]) + 1)]
        else:
            sync(i)
    for i in (0, 1, 0, 1):
        sync(i)
    assert not sync(0) and not sync(1), f'seed {seed}: does not settle'
    ends = [{k: zh.used(e) for k, e in zh.newest(zh.entries(o)).items()} for o in own]
    for end in ends:
        assert all(t > dead.get(k, -1) for k, t in end.items()), f'seed {seed}: a deleted entry is back'
    top = [sorted(end.items(), key=lambda i: (i[1], i[0]))[-keep:] for end in ends]
    assert top[0] == top[1], f'seed {seed}: machines differ'
    if not skew and keep == 1000:
        want = {k: t for k, t in typed.items() if t > dead.get(k, -1)}
        assert ends == [want, want], f'seed {seed}: not the expected history'


def test_random():
    for seed in range(5000):
        random_history(seed)


def run(home, *args, **env):
    e = {**os.environ, 'HOME': home, 'XDG_STATE_HOME': f'{home}/state', 'FILEN_SYNC_ZSH_HISTFILE': f'{home}/.zsh_history', **env}
    return subprocess.run([TOOL, *args], env=e, capture_output=True, text=True, stdin=subprocess.DEVNULL)


def test_files():
    with tempfile.TemporaryDirectory() as d:
        hist, hosts = f'{d}/.zsh_history', f'{d}/hosts'
        os.makedirs(f'{hosts}/other')
        os.makedirs(f'{hosts}/self')
        open(f'{hosts}/other/zsh_history', 'wb').write(text([entry(5, b'theirs'), entry(20, b'both')]))
        open(f'{hosts}/self/zsh_history', 'wb').write(text([entry(9, b'mine')]))
        assert run(d, 'merge', '100', hosts).returncode == 0            # no history file yet
        want = text([entry(5, b'theirs'), entry(9, b'mine'), entry(20, b'both')])
        assert open(hist, 'rb').read() == want
        assert os.stat(hist).st_mode & 0o777 == 0o600
        ino = os.stat(hist).st_ino
        assert run(d, 'merge', '100', hosts).stdout == '' and os.stat(hist).st_ino == ino, 'rewritten for nothing'

        open(hist, 'ab').write(b': 30:0;half')                           # damage without the mount
        assert run(d, 'merge', '100').returncode == 0
        assert open(hist, 'rb').read() == want

        os.chmod(f'{hosts}/self/zsh_history', 0)                         # a copy that cannot be read
        open(hist, 'wb').write(entry(9, b'mine') + b'\n: 30:0;half')
        r = run(d, 'merge', '100', hosts)
        assert r.returncode == 3 and 'left alone' in r.stderr, r
        assert open(hist, 'rb').read() == text([entry(9, b'mine')]), 'must only repair the tail'
        os.chmod(f'{hosts}/self/zsh_history', 0o600)
        run(d, 'merge', '100', hosts)
        assert open(hist, 'rb').read() == want

        os.symlink('/pid-1/host-x', f'{hist}.LOCK')                      # a lock nobody holds any more
        os.utime(f'{hist}.LOCK', (1, 1), follow_symlinks=False)
        open(f'{hosts}/other/deleted', 'w').write(f'25 {zh.key(entry(0, b"both"))}\nrubbish\n')
        assert run(d, 'merge', '100', hosts).returncode == 0
        assert open(hist, 'rb').read() == text([entry(5, b'theirs'), entry(9, b'mine')])
        assert not os.path.lexists(f'{hist}.LOCK')
        assert [f for f in os.listdir(d) if f.startswith('.zsh_history.')] == [], 'temporary file left'


def test_lock():
    """zsh shells append while the tool rewrites the file."""
    with tempfile.TemporaryDirectory() as d:
        hist = f'{d}/.zsh_history'
        open(hist, 'wb').write(text(entry(i + 1, b'old%d' % i) for i in range(40)))
        code = 'setopt extendedhistory; fc -p $1 9999 9999; for i in {1..300}; do print -s "$2-$i"; fc -AI $1; done'
        shells = [subprocess.Popen(['zsh', '-fic', code, 'zsh', hist, w], stderr=subprocess.DEVNULL) for w in ('w1', 'w2', 'w3')]
        rewrites = 0
        os.makedirs(f'{d}/hosts/other')
        while any(s.poll() is None for s in shells):                     # rewrite as long as they type
            open(f'{d}/hosts/other/deleted', 'w').write(f'{rewrites + 1} {zh.key(entry(0, b"old%d" % rewrites))}\n')
            if run(d, 'merge', '9999', f'{d}/hosts').stdout:
                rewrites += 1
        for s in shells:
            s.wait()
        run(d, 'merge', '9999')
        got = {zh.command(e) for e in zh.entries(open(hist, 'rb').read()) if not zh.command(e).startswith(b'old')}
        assert got == {b'%s-%d' % (w, i) for w in (b'w1', b'w2', b'w3') for i in range(1, 301)}, len(got)
        assert rewrites, 'nothing was rewritten, the test proves nothing'


def test_waits_for_lock():
    with tempfile.TemporaryDirectory() as d:
        hist = f'{d}/.zsh_history'
        os.makedirs(f'{d}/hosts/other')
        open(f'{d}/hosts/other/zsh_history', 'wb').write(text([entry(5, b'theirs')]))
        open(hist, 'wb').write(text([entry(9, b'mine')]))
        os.symlink('/pid-1/host-x', f'{hist}.LOCK')                      # a shell is writing
        with concurrent.futures.ThreadPoolExecutor() as pool:
            job = pool.submit(run, d, 'merge', '100', f'{d}/hosts')
            time.sleep(1)
            assert open(hist, 'rb').read() == text([entry(9, b'mine')]), 'wrote while the lock was held'
            open(hist, 'ab').write(entry(10, b'typed meanwhile') + b'\n')
            os.unlink(f'{hist}.LOCK')
            assert job.result().returncode == 0
        assert open(hist, 'rb').read() == text([entry(5, b'theirs'), entry(9, b'mine'), entry(10, b'typed meanwhile')])


def test_shell():
    """histdel in two real shells with the dotfiles' own env and function files."""
    with tempfile.TemporaryDirectory() as d:
        os.symlink(REPO, f'{d}/.dotfiles')
        hist, now = f'{d}/.zsh_history', int(time.time())
        open(hist, 'wb').write(text(entry(now - 90 + i, b'echo cmd%02d' % i) for i in range(20)))
        open(f'{d}/.zshrc', 'w').write('. ~/.dotfiles/system/env\n. ~/.dotfiles/system/function\nPS1="%% "\nunset zle_bracketed_paste\n')

        def shell():
            pid, fd = pty.fork()
            if pid == 0:
                for k in ('XDG_STATE_HOME', 'XDG_RUNTIME_DIR', 'FILEN_SYNC_ZSH_HISTFILE', 'ZDOTDIR', 'FZF_DEFAULT_OPTS'):
                    os.environ.pop(k, None)
                os.environ.update(HOME=d, TERM='xterm-256color')
                os.execvp('zsh', ['zsh', '-i'])
            return fd

        def send(fd, s, wait=.6):
            os.write(fd, s.encode())
            out, end = b'', time.time() + wait
            while time.time() < end:
                if select.select([fd], [], [], .05)[0]:
                    try:
                        out += os.read(fd, 65536)
                    except OSError:
                        break
            return out.decode('utf-8', 'replace')

        def memory(fd, name):
            send(fd, f'fc -ln 1 > {d}/{name}\r')
            return open(f'{d}/{name}', encoding='utf-8', errors='replace').read()

        a, b = shell(), shell()
        send(a, '', 1.5), send(b, '', .5)
        send(a, "echo 'blåbær Ærlig “x” \\n'\r")
        send(a, 'histdel\r', 1.5)
        send(a, 'Ærlig', .6)
        out = send(a, '\r', 1.5)
        assert 'deleted 1' in out, out
        data = open(hist, 'rb').read()
        assert b'bl\xc3' not in data and data.count(b'echo cmd') == 20
        assert 'Ærlig' not in memory(a, 'm1'), 'still in the memory of the shell that deleted it'

        send(a, '''export EDITOR="nvim --clean --headless -c 'g/cmd0[357]/d' -c wq"\r''')
        out = send(a, 'histdel --edit\r', 2)
        assert 'delete 3 of' in out, out
        send(b, 'echo cmd05\r')                                          # used again before the answer
        assert 'deleted 3' in send(a, 'y\r', 1.5)
        out = send(a, 'histdel --edit\r', 2)
        assert 'delete' in out and 'nothing deleted' in send(a, '\r', 1), 'Enter alone must not delete'

        send(b, 'exit\r'), send(a, 'exit\r')
        left = {zh.command(e) for e in zh.entries(open(hist, 'rb').read())}
        assert b'echo cmd03' not in left and b'echo cmd07' not in left
        assert b'echo cmd05' in left and b'echo cmd04' in left
        assert not os.path.exists(f'{d}/.vim/undo-dir') or not os.listdir(f'{d}/.vim/undo-dir')


if __name__ == '__main__':
    tests = [test_random, test_files, test_lock, test_waits_for_lock, test_shell]
    tests = [t for t in tests if t.__name__ in sys.argv[1:]] or tests
    failed = 0
    with concurrent.futures.ProcessPoolExecutor() as pool:
        for f, job in [(t, pool.submit(t)) for t in tests]:
            try:
                job.result()
                print(f'ok    {f.__name__}')
            except BaseException as e:
                failed = 1
                print(f'FAIL  {f.__name__}: {type(e).__name__}: {str(e)[-1500:]}')
    sys.exit(failed)
