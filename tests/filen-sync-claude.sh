#!/usr/bin/env bash
# Self-check for the claude module of scripts/filen-sync: two made-up machines, a and b, with a
# local folder in place of Filen. Each case has its own pair and they run side by side.
#
#   tests/filen-sync-claude.sh [case...]
set -uo pipefail
repo=$(dirname "$(dirname "$(readlink -f "$0")")")

# ---- machines ----------------------------------------------------------------
# $d is the folder of the case: $d/a and $d/b are home folders, $d/hub is Filen. Each machine
# reaches the hub through its own link, $d/view-<host>, so that a case can delay what it sees.

as_host() {     # as_host <host> <command...>
    local host=$1; shift
    HOME="$d/$host" XDG_STATE_HOME="$d/$host/state" XDG_CONFIG_HOME="$d/$host/config" CLAUDE_CONFIG_DIR='' \
        FILEN_SYNC_HOST_ID="$host" FILEN_SYNC_MOUNT="${mount:-/}" FILEN_SYNC_ROOT="$d/view-$host" "$@"
}

sync() {        # sync <host> [option]
    as_host "$1" "$repo/scripts/filen-sync" "${2:-claude}" >> "$d/$1.log" 2>&1
}

new_pair() {    # two machines in step, with 30 sessions
    local i
    mkdir -p "$d"/{a,b}/.claude/projects/p "$d/a/.claude/plans" "$d/hub"
    ln -s hub "$d/view-a"
    ln -s hub "$d/view-b"
    for i in {1..30}; do echo "session $i" > "$(session a "$i")"; done
    echo plan > "$d/a/.claude/plans/x y.md"
    echo secret > "$d/a/.claude/.credentials.json"

    sync a --resync || fail "first sync on a: $(problem a)"
    sync b --resync || fail "first sync on b: $(problem b)"
    settle
    expect_quiet "after the first sync"
    sleep 1.1   # so that the next change has a later date
}

session() { echo "$d/$1/.claude/projects/p/s$2.jsonl"; }        # session <host> <number>
state()   { echo "$d/$1/state/filen-sync/claude"; }
problem() { cat "$(state "$1")/problem" 2>/dev/null; }
settle()  { sync a; sync b; sync a; sync b; }
type_in() { echo "${3:-more}" >> "$(session "$1" "$2")"; }      # type_in <host> <session> [text]

delay() {       # from now on <host> sees only what `arrive` brings
    cp -a "$d/hub" "$d/late"
    ln -sfn late "$d/view-$1"
}
arrive() { cp -p "$d/hub/claude/$1" "$d/late/claude/$1"; }
arrive_session() { arrive "shared/projects/p/s$1.jsonl"; }

# ---- checks ------------------------------------------------------------------
fail() { echo "FAIL  $case_name: $*"; exit 1; }

syncs() {       # does a run on <host> find something to do?
    local before after
    before=$(grep -c 'claude: synced' "$d/$1.log")
    sync "$1"
    after=$(grep -c 'claude: synced' "$d/$1.log")
    [ "$after" -gt "$before" ]
}
expect_sync()    { syncs "$1" || fail "$1 should have synced: $2"; }
expect_no_sync() { ! syncs "$1" || fail "$1 synced without a reason: $2"; }
expect_quiet() {
    local host
    for host in a b a b; do expect_no_sync "$host" "$1"; done
}

expect_same()    { cmp -s "$(session a "$1")" "$(session b "$1")" || fail "session $1 differs: $2"; }
expect_exists()  { [ -e "$1" ] || fail "missing: $2"; }
expect_gone()    { [ ! -e "$1" ] || fail "still there: $2"; }
expect_in_file() { grep -q -- "$1" "$2" || fail "$3"; }
expect_text()    { [[ $1 == *"$2"* ]] || fail "$3 (got: $1)"; }
expect_no_text() { [[ $1 != *"$2"* ]] || fail "$3 (got: $1)"; }
expect_problem() { expect_text "$(problem "$1")" "$2" "$1 should report a problem"; }
expect_no_problem() {
    local host
    for host in a b; do [ -z "$(problem "$host")" ] || fail "$host reports: $(problem "$host")"; done
}

# ---- cases: syncing ----------------------------------------------------------
case_basics() {
    new_pair
    expect_same 7 "first sync"
    expect_exists "$d/b/.claude/plans/x y.md" "the plan on b"
    [ -z "$(find "$d/hub" -name '*credentials*')" ] || fail "something outside the filter is on Filen"
    [ "$(stat -c %a "$(session b 7)")" = 600 ] || fail "synced files are readable for others"

    type_in a 1
    rm "$(session a 2)"
    expect_sync a "a change of its own"
    expect_sync b "news from a"
    expect_same 1 "an edit"
    expect_gone "$(session b 2)" "a session deleted on a"
    expect_exists "$(state b)/replaced/$(date +%F)/projects/p/s2.jsonl" "the safety copy of the deleted session"

    sync a
    sync b
    expect_quiet "after an edit and a deletion"
    expect_gone "$(session a 2)" "the deleted session, back again"
    expect_no_problem
}

case_late_data() {
    new_pair
    delay b
    type_in a 3
    sync a
    arrive lists/a
    expect_sync b "waiting for the data, 1st time"
    expect_sync b "waiting for the data, 2nd time"

    arrive_session 3
    sync b
    expect_same 3 "data that arrived late"
    expect_no_sync b "the data has arrived"
}

case_delete_while_waiting() {
    new_pair
    delay b
    type_in a 3
    sync a
    arrive lists/a
    sync b

    rm "$(session b 9)"
    sync b
    arrive_session 3
    sync b
    expect_no_sync b "the data has arrived, session 9 was deleted here"
}

case_continued_after_delete() {     # b continues a session while a deletes it
    new_pair
    sleep 2
    type_in b 5
    rm "$(session a 5)"
    sync a
    delay a
    sync b

    arrive lists/b
    expect_sync a "waiting for the continued session, 1st time"
    expect_sync a "waiting for the continued session, 2nd time"
    arrive_session 5
    sync a
    expect_same 5 "a session continued after its deletion"
}

case_conflict() {
    new_pair
    type_in a 1 from-a
    sleep 2.1
    type_in b 1 from-b
    sync a
    sync b
    sync a

    local loser
    loser="$(session a 1).conflict1"
    expect_in_file from-b "$(session a 1)" "the newer version should keep the name"
    expect_in_file from-a "$loser" "the older version is lost"
    expect_problem a conflict1

    rm "$loser"
    sync a
    sync b
    expect_no_problem
}

case_conflict_without_content() {   # both machines closed the session: only counters differ
    new_pair
    type_in a 1 '{"type":"cost-state","totalCostUSD":1}'
    type_in a 1 '{"type":"last-prompt","lastPrompt":"x"}'
    type_in a 2 '{"type":"cost-state","totalCostUSD":1}'
    type_in a 2 '{"type":"user","message":"mentions {\"type\":\"cost-state\"}"}'
    sleep 2.1
    type_in b 1 '{"type":"cost-state","totalCostUSD":2}'
    type_in b 2 from-b
    sync a
    sync b
    settle

    local host
    for host in a b; do
        expect_gone "$(session "$host" 1).conflict1" "a copy with only counters on $host"
        expect_exists "$(session "$host" 2).conflict1" "a copy with a message on $host"
        expect_problem "$host" "1 .conflict file(s)"
    done
    expect_in_file 'totalCostUSD":2' "$(session a 1)" "the newer version should keep the name"
    grep -rq 'totalCostUSD":1' "$d"/[ab]/state/filen-sync/claude/replaced || fail "no safety copy of the removed file"
    expect_quiet "after removing a copy"
}

case_older_upload_wins() {      # b's upload arrives after a has continued the same session
    new_pair
    delay a
    type_in b 1 from-b
    sync b
    sleep 2.1
    type_in a 1 newer-from-a
    sync a

    arrive_session 1
    arrive lists/b
    sync a
    grep -rq newer-from-a "$d/a/.claude" "$(state a)/replaced" || fail "the newer turn is lost"
}

# ---- cases: when something is wrong ------------------------------------------
case_mass_deletion() {
    new_pair
    local i
    for i in {1..20}; do rm "$(session a "$i")"; done
    sync a
    expect_problem a --force
    sync b
    expect_exists "$(session b 4)" "session 4 on b, before --force on a"

    sync a --force || fail "--force on a: $(problem a)"
    sync b
    expect_problem b --force
    expect_exists "$(session b 4)" "session 4 on b, before --force on b"

    sync b --force || fail "--force on b: $(problem b)"
    expect_gone "$(session b 4)" "session 4 on b, after --force"
    expect_no_problem
}

case_hub_gone() {
    new_pair
    mv "$d/hub/claude/shared" "$d/moved-away"
    type_in a 1
    sync a
    expect_problem a sync
    [ "$(ls "$d/a/.claude/projects/p" | wc -l)" = 30 ] || fail "files deleted because the hub was gone"

    mv "$d/moved-away" "$d/hub/claude/shared"
    sync a
    sync b
    expect_same 1 "after the hub came back"
    expect_no_problem
}

case_list_not_written() {
    new_pair
    chmod a-w "$d/hub/claude/lists/a"
    type_in a 1
    sync a
    chmod u+w "$d/hub/claude/lists/a"
    sync a
    sync b
    expect_same 1 "a change whose list could not be written at first"
}

case_first_sync_needs_resync() {
    mkdir -p "$d/a/.claude/projects" "$d/hub"
    ln -s hub "$d/view-a"
    sync a
    expect_problem a --resync
    expect_gone "$d/hub/claude/shared" "the shared folder, made without --resync"
}

case_lost_records() {
    new_pair
    rm "$(state a)/bisync/"*
    type_in a 1
    sync a
    expect_problem a --resync

    echo old-version > "$(session a 8)"
    touch -d '2 days ago' "$(session a 8)"
    sync a --resync || fail "--resync: $(problem a)"
    expect_in_file 'session 8' "$(session a 8)" "an older file won"
    grep -rq old-version "$(state a)/replaced" || fail "no safety copy of the replaced file"
}

case_filter_changed() {
    new_pair
    echo '# changed' >> "$(state a)/filter"
    sync a
    expect_problem a 'folders changed'
}

case_killed() {
    new_pair
    head -c 60000000 /dev/zero > "$(session a big)"
    RCLONE_BWLIMIT=5M sync a &
    sleep 2
    pkill -KILL -f "^rclone bisync $d/a/" || fail "rclone was not running, the case proves nothing"
    wait
    ls "$(state a)/bisync" | grep -q lck || fail "no lock was left, the case proves nothing"
    expect_problem a failed

    sync a
    sync b
    expect_same big "after a killed run"
    [ -z "$(find "$d/b/.claude" -name '*.partial')" ] || fail "a partial file spread"
}

case_old_safety_copies() {
    new_pair
    local copies
    copies="$(state a)/replaced"
    mkdir -p "$copies"/{old,recent}
    touch -d '16 days ago' "$copies/old"
    touch -d '13 days ago' "$copies/recent"
    type_in a 1
    sync a
    expect_gone "$copies/old" "a safety copy of 16 days"
    expect_exists "$copies/recent" "a safety copy of 13 days"
}

case_full_run_after_6_hours() {
    new_pair
    find "$d/a/.claude" -exec touch -h -d '9 hours ago' {} +
    touch -d '5 hours ago' "$(state a)/start"
    expect_no_sync a "last run 5 hours ago"
    touch -d '7 hours ago' "$(state a)/start"
    sync a
    # every file has another date now, so the full run ends in rclone's question
    expect_problem a --force
}

# ---- cases: filen-sync pull --------------------------------------------------
new_pair_for_pull() {       # with a copy of the script that waits 4 s instead of 60
    new_pair
    mkdir -p "$d/copy/scripts" "$d/copy/config" "$d/bin"
    cp -r "$repo/config/filen-sync" "$d/copy/config/"
    sed 's/^CLAUDE_WAIT=60/CLAUDE_WAIT=4/' "$repo/scripts/filen-sync" > "$d/copy/scripts/filen-sync"
    service_failed no
}

# in place of asking systemd about the real service
service_failed() {
    printf '#!/bin/bash\n[[ "$*" == *is-failed* ]] && [ %s = yes ]\n' "$1" > "$d/bin/systemctl"
    chmod +x "$d/bin/systemctl"
}

pull() {        # pull <host>: sets $out to its messages and $took to the seconds it needed
    local start=$SECONDS
    # in place of the systemd service: one sync of this host
    PATH="$d/bin:$PATH" FILEN_SYNC_START="${sync_start:-bash $repo/tests/filen-sync-claude.sh --sync $1 $d}" \
        as_host "$1" bash "$d/copy/scripts/filen-sync" pull > "$d/pull.out" 2>&1
    took=$((SECONDS - start))
    out=$(cat "$d/pull.out")
}
expect_took() { [ "$took" -ge "$1" ] && [ "$took" -le "$2" ] || fail "took $took s, expected $1 to $2: $out"; }

case_pull_news() {
    new_pair_for_pull
    type_in b 6
    sync b
    sleep 1.1
    pull b
    [ -z "$out" ] || fail "b synced last, so there is nothing to say: $out"
    expect_took 0 1

    pull a
    expect_text "$out" "getting sessions from b " "a should fetch b's session"
    expect_text "$out" done "a should say when it has everything"
    expect_same 6 "pull returned before the session was there"

    pull a
    expect_no_text "$out" getting "nothing new any more"
    expect_took 0 1
}

case_pull_upload_pending() {
    new_pair_for_pull
    sleep 2
    delay b
    type_in a 1
    sync a
    arrive lists/a
    pull b
    expect_text "$out" "a has not finished uploading" "the session has not arrived"
    expect_took 4 5

    pull b
    expect_text "$out" "a has not finished uploading" "still not arrived"
    expect_took 0 1     # it waits only once for the same upload

    arrive_session 1
    sync b
    pull b
    expect_no_text "$out" finished "the session has arrived"
}

case_pull_messages() {
    new_pair_for_pull
    mount=$d/none pull b
    expect_text "$out" "not running" "Filen is not mounted"

    echo "do something" > "$(state b)/problem"
    pull b
    expect_text "$out" "do something" "the problem should be shown"
}

case_pull_with_conflict() {      # an open conflict must not turn off the wait for news
    new_pair_for_pull
    type_in a 1 from-a
    type_in a 2 from-a
    sleep 2.1
    type_in b 1 from-b
    type_in b 2 from-b
    sync a
    sync b
    sync a
    expect_problem a "2 .conflict file(s)"

    type_in b 6
    sync b
    pull a
    expect_text "$out" "2 .conflict file(s)" "the conflict should be shown"
    expect_text "$out" "getting sessions from b " "a should still fetch b's session"
    expect_same 6 "pull returned before the session was there"
    [ "$(grep -c 'conflict file' <<< "$out")" = 1 ] || fail "the conflict should be shown once: $out"
}

case_pull_sync_fails() {
    new_pair_for_pull
    type_in a 1
    sync a
    printf '#!/bin/bash\necho run >> "%s/runs"\nexit 127\n' "$d" > "$d/bin/broken"
    chmod +x "$d/bin/broken"
    sync_start="$d/bin/broken" pull b
    expect_text "$out" "the sync failed" "a failing service"
    [ "$(wc -l < "$d/runs")" = 1 ] || fail "a failing sync was started again"
    expect_took 0 1
}

case_pull_last_run_failed() {
    new_pair_for_pull
    type_in b 1
    sync b
    service_failed yes
    pull b
    expect_text "$out" "the last sync failed" "a failure with nothing new to fetch"
    expect_took 0 1

    type_in a 2
    sync a
    pull b
    expect_text "$out" done "it should still fetch what is new"

    service_failed no
    pull b
    expect_no_text "$out" failed "the service works again"
}

case_zsh_fails() {
    new_pair_for_pull
    type_in a 1
    sync a
    echo ': 1700000000:0;ls' > "$d/b/.zsh_history"
    printf '#!/bin/bash\nexit 127\n' > "$d/bin/rsync"
    printf '#!/bin/bash\n"%s/scripts/filen-sync" zsh claude >> "%s/b.log" 2>&1\nrc=$?\necho $rc > "%s/rc"\nexit $rc\n' \
        "$repo" "$d" "$d" > "$d/bin/start"
    chmod +x "$d/bin/rsync" "$d/bin/start"
    FILEN_SYNC_ZSH_HISTFILE="$d/b/.zsh_history" PATH="$d/bin:$PATH" sync_start="$d/bin/start" pull b
    expect_same 1 "the claude module should run after zsh failed"
    expect_in_file "zsh: failed with exit code 127" "$d/b.log" "the failure should be logged"
    [ "$(cat "$d/rc")" = 1 ] || fail "the run should count as failed"
    expect_text "$out" done "the sessions arrived"
    expect_no_text "$out" "the sync failed" "the sessions arrived"
}

case_pull_hanging() {
    new_pair_for_pull
    type_in a 1
    sync a
    # a read that hangs and cannot be stopped
    printf '#!/bin/bash\ntrap "" TERM INT HUP\nsleep 6\n' > "$d/bin/cmp"
    chmod +x "$d/bin/cmp"
    PATH="$d/bin:$PATH" pull b
    expect_text "$out" "does not respond" "a hanging mount"
    expect_took 2 3

    # a sync that has held the lock for 11 minutes
    flock "$d/b/state/filen-sync/lock" sleep 3 &
    sleep 0.3
    touch -d '11 minutes ago' "$d/b/state/filen-sync/started"
    pull b
    expect_text "$out" "restart the Filen client" "a stuck sync"
    wait
}

# ---- main --------------------------------------------------------------------
case "${1:-}" in
    --case)
        case_name=$2 d=$3
        "case_$case_name" && echo "ok    $case_name"
        exit ;;
    --sync)
        d=$3
        sync "$2"
        exit ;;
esac

root=$(mktemp -d)
trap 'rm -rf -- "${root:?}"' EXIT
export root

run_case() {
    mkdir "$root/$1"
    bash "$0" --case "$1" "$root/$1" && return
    tail -n 4 "$root/$1"/[ab].log
    return 1
}
export -f run_case

if [ $# -eq 0 ]; then
    mapfile -t names < <(sed -n 's/^case_\([a-z0-9_]*\)() {.*/\1/p' "$0")
    set -- "${names[@]}"
fi
printf '%s\n' "$@" | xargs -P 4 -I{} bash -c 'run_case {}' "$0"
