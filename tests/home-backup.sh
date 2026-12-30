#!/usr/bin/env bash
# Self-check for scripts/home-backup: a made-up home and a local restic repository.
set -euo pipefail
repo=$(dirname "$(dirname "$(readlink -f "$0")")")
d=$(mktemp -d)
trap 'rm -rf -- "${d:?}"' EXIT

fail() { echo "FAIL  $*"; exit 1; }
mkdir -p "$d"/{bin,home/.config,home/projects/app/node_modules,home/.ssh}
printf '#!/bin/sh\necho "$*" >> "%s/notified"\n' "$d" > "$d/bin/notify-send"
printf '#!/bin/sh\ncat "%s/net"\n' "$d" > "$d/bin/nmcli"
chmod +x "$d"/bin/*
echo full > "$d/net"
export HOME="$d/home" PATH="$d/bin:$PATH" RESTIC_CACHE_DIR="$d/cache"
unset XDG_CONFIG_HOME XDG_STATE_HOME
state="$HOME/.local/state/home-backup"
run() { "$repo/scripts/home-backup" "$@" >> "$d/log" 2>&1; }
snapshots() { RESTIC_REPOSITORY="$d/repo" RESTIC_PASSWORD=test restic snapshots --json | grep -o '"short_id"' | wc -l; }

echo code > "$HOME/projects/app/main.c"
echo SECRET=1 > "$HOME/projects/app/.env"
echo SECRET= > "$HOME/projects/app/.env.example"
echo x > "$HOME/projects/app/node_modules/x.js"
echo key > "$HOME/.ssh/id_ed25519"
echo key > "$HOME/projects/app/id_service"
echo key > "$HOME/projects/app/storage.credentials.json"
mkdir -p "$HOME/projects/app/.playwright/profile"
echo login > "$HOME/projects/app/.playwright/profile/Cookies"

"$repo/scripts/home-backup" --help | grep -q "^Usage" || fail "no help page"
if run; then fail "must fail without a command"; fi
grep -q "^Usage" "$d/log" || fail "no help without a command"
grep -q "^ExecStart=.*home-backup auto$" "$repo/config/systemd/user/home-backup.service" || fail "the service must use auto"
echo "ok    shows help"

if run auto; then fail "must fail without a config"; fi
printf 'RESTIC_REPOSITORY=%q\nRESTIC_PASSWORD=test\n' "$d/repo" > "$HOME/.config/home-backup.conf"
if run auto; then fail "must fail without a repository"; fi
[ ! -e "$state/last-success" ] || fail "a failed run counted as good"
echo "ok    a failed run exits with an error"

SERVICE_RESULT=exit-code run warn; SERVICE_RESULT=exit-code run warn
[ "$(wc -l < "$d/notified")" = 1 ] || fail "expected one warning per day"
SERVICE_RESULT=timeout run warn
echo "ok    a failure warns, once a day"

RESTIC_REPOSITORY="$d/repo" RESTIC_PASSWORD=test restic init -q
run auto || fail "backup failed: $(tail -3 "$d/log")"
[ "$(snapshots)" = 1 ] || fail "expected one snapshot"
[ ! -e "$state/warned" ] || fail "a good backup must reset the warning"
run auto; [ "$(snapshots)" = 1 ] || fail "backed up again before it was due"
run now; [ "$(snapshots)" = 2 ] || fail "'now' must always back up"
echo "ok    backs up when due, and on demand"

RESTIC_REPOSITORY="$d/repo" RESTIC_PASSWORD=test restic restore latest -q --target "$d/restored"
got=$(cd "$d/restored" && find . -type f | sort | tr '\n' ' ')
[ "$got" = "./projects/app/.env.example ./projects/app/main.c " ] || fail "restored: $got"
cmp "$HOME/projects/app/main.c" "$d/restored/projects/app/main.c"
echo "ok    restores the files, without credentials and packages"

out=$("$repo/scripts/home-backup" status 2>&1) || fail "status failed: $out"
grep -q "^Last good backup: $(date +%F)" <<< "$out" || fail "status without the last backup"
grep -q "2 snapshots" <<< "$out" || fail "status without the backups"
"$repo/scripts/home-backup" restic check >> "$d/log" 2>&1 || fail "restic command failed"
echo "ok    status and restic commands use the config"

echo none > "$d/net"
echo $(( $(date +%s) - 86400 )) > "$state/last-success"
run auto || fail "offline for a day is not an error"
echo $(( $(date +%s) - 4 * 86400 )) > "$state/last-success"
if run auto; then fail "offline for too long must fail"; fi
[ "$(snapshots)" = 2 ] || fail "backed up while offline"
echo "ok    offline is only an error after some days"
