#!/usr/bin/env bash
# Self-check for scripts/filen-sync: two made-up machines with a local folder in place of Filen.
set -euo pipefail
repo=$(dirname "$(dirname "$(readlink -f "$0")")")
d=$(mktemp -d)
trap 'rm -rf -- "${d:?}"' EXIT

fail() { echo "FAIL  $*"; exit 1; }
sync() {    # sync <host> <mount>
    HOME="$d/$1" XDG_STATE_HOME="$d/$1/state" XDG_CONFIG_HOME="$d/$1/config" FILEN_SYNC_ZSH_HISTFILE="$d/$1/.zsh_history" \
        FILEN_SYNC_HOST_ID="$1" FILEN_SYNC_MOUNT="$2" FILEN_SYNC_ROOT="$d/hub" FILEN_SYNC_ZSH_KEEP=100 \
        "$repo/scripts/filen-sync" --now zsh
}
has() { grep -qF "$2" "$d/$1/.zsh_history"; }

mkdir -p "$d"/{a,b,hub,nomount}
printf ': 1:0;echo %s\n' one shared > "$d/a/.zsh_history"
printf ': 2:0;echo %s\n' two shared > "$d/b/.zsh_history"

sync a /; sync b /; sync a /
cmp <(sort "$d/a/.zsh_history") <(sort "$d/b/.zsh_history") || fail "machines differ"
[ "$(wc -l < "$d/a/.zsh_history")" = 3 ] || fail "expected one entry per command"
echo "ok    history is shared, one entry per command"

: > "$d/a/.zsh_history"
sync a /; sync b /
if ! has a "echo one" || ! has b "echo one"; then fail "an emptied file must be refilled, not spread"; fi
echo "ok    an emptied history is refilled"

key=$(printf 'echo shared' | sha256sum | cut -d' ' -f1)
mkdir -p "$d/a/state/filen-sync/zsh"
echo "50 $key" > "$d/a/state/filen-sync/zsh/deleted"
sync a "$d/nomount"
if has a "echo shared"; then fail "a deletion must apply without Filen"; fi
sync b /; has b "echo shared" || fail "b cannot know yet"
sync a /; sync b /; sync a /
if has a "echo shared" || has b "echo shared"; then fail "deletion did not spread"; fi
echo "ok    a deletion spreads, also when made without Filen"

printf ': 60:0;ec' >> "$d/a/.zsh_history"
sync a "$d/nomount"
[ -z "$(tail -c1 "$d/a/.zsh_history" | tr -d '\n')" ] || fail "cut line not repaired"
echo "ok    a cut last line is repaired without Filen"

cp "$d/hub/zsh/hosts/a/zsh_history" "$d/good"
: > "$d/a/.zsh_history"; chmod 000 "$d/hub/zsh/hosts/a/zsh_history"
sync a /
chmod 600 "$d/hub/zsh/hosts/a/zsh_history"
cmp "$d/good" "$d/hub/zsh/hosts/a/zsh_history" || fail "good copy overwritten"
echo "ok    a copy that cannot be read is not replaced"
