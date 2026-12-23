#!/usr/bin/env bash
# Self-check for the claude module of scripts/filen-sync: two made-up machines, a and b, with a local
# folder in place of Filen. Each case has its own pair and they run side by side.
#   tests/filen-sync-claude.sh [case...]
set -uo pipefail
repo=$(dirname "$(dirname "$(readlink -f "$0")")")

fail() { echo "FAIL  $case_name: $*"; exit 1; }
# sync <host> [option]: one run; each host reaches the hub through its own link, so that a test can delay it
sync() {
    local host=$1; shift
    HOME="$d/$host" XDG_STATE_HOME="$d/$host/state" XDG_CONFIG_HOME="$d/$host/config" CLAUDE_CONFIG_DIR='' \
        FILEN_SYNC_HOST_ID="$host" FILEN_SYNC_MOUNT=/ FILEN_SYNC_ROOT="$d/view-$host" \
        "$repo/scripts/filen-sync" "${@:-claude}" >> "$d/$host.log" 2>&1
}
ran() { local n; n=$(grep -c 'claude: synced' "$d/$1.log"); sync "$1"; [ "$(grep -c 'claude: synced' "$d/$1.log")" -gt "$n" ]; }
problem() { cat "$d/$1/state/filen-sync/claude/problem" 2>/dev/null; }
quiet() { ! ran a && ! ran b && ! ran a && ! ran b; }
p() { echo "$d/$1/.claude/projects/p/$2"; }                        # a session file of a machine
delay() { cp -a "$d/hub" "$d/late"; ln -sfn late "$d/view-$1"; }    # <host> sees uploads only when `arrive` copies them
arrive() { mkdir -p "$(dirname "$d/late/claude/$1")"; cp -p "$d/hub/claude/$1" "$d/late/claude/$1"; }

pair() {
    local i
    mkdir -p "$d"/{a,b}/.claude/projects/p "$d/a/.claude/plans" "$d/hub"
    ln -s hub "$d/view-a"; ln -s hub "$d/view-b"
    for i in $(seq 1 30); do echo "session $i" > "$(p a "s$i.jsonl")"; done
    echo plan > "$d/a/.claude/plans/x y.md"; echo secret > "$d/a/.claude/.credentials.json"
    sync a --resync || fail "first sync on a: $(problem a)"
    sync b --resync || fail "first sync on b: $(problem b)"
    sync a; sync b; sync a; sync b
    quiet || fail "does not go quiet after the first sync"
    sleep 1.1
}

case_basics() {
    pair
    cmp "$(p a s7.jsonl)" "$(p b s7.jsonl)" && [ -f "$d/b/.claude/plans/x y.md" ] || fail "b lacks files"
    if find "$d/hub" -name '*credentials*' | grep -q .; then fail "something outside the filter is on Filen"; fi
    [ "$(stat -c %a "$(p b s7.jsonl)")" = 600 ] || fail "synced files are readable for others"
    echo more >> "$(p a s1.jsonl)"; rm "$(p a s2.jsonl)"
    ran a || fail "a change was not noticed"
    ran b || fail "b did not notice the news"
    cmp "$(p a s1.jsonl)" "$(p b s1.jsonl)" || fail "an edit did not arrive"
    [ ! -e "$(p b s2.jsonl)" ] || fail "a deletion did not arrive"
    [ -f "$d/b/state/filen-sync/claude/replaced/$(date +%F)/projects/p/s2.jsonl" ] || fail "no copy of the deleted file"
    sync a; sync b; quiet || fail "does not go quiet"
    [ ! -e "$(p a s2.jsonl)" ] || fail "the deleted file came back"
    [ -z "$(problem a)$(problem b)" ] || fail "problem: $(problem a)$(problem b)"
}
case_late_data() {
    pair; delay b
    echo more >> "$(p a s3.jsonl)"; sync a; arrive lists/a
    ran b && ran b && ran b || fail "b stopped waiting"
    arrive shared/projects/p/s3.jsonl; sync b
    cmp "$(p a s3.jsonl)" "$(p b s3.jsonl)" || fail "late data was not fetched"
    ! ran b || fail "b does not go quiet after the data arrived"
}
case_delete_while_waiting() {
    pair; delay b
    echo more >> "$(p a s3.jsonl)"; sync a; arrive lists/a; sync b
    rm "$(p b s9.jsonl)"; sync b
    arrive shared/projects/p/s3.jsonl; sync b
    ! ran b || fail "waits for ever"
}
case_continued_after_delete() {
    pair; sleep 2
    echo more >> "$(p b s5.jsonl)"; rm "$(p a s5.jsonl)"; sync a; delay a
    sync b; arrive lists/b
    ran a && ran a || fail "a stopped waiting"
    arrive shared/projects/p/s5.jsonl; sync a
    cmp "$(p a s5.jsonl)" "$(p b s5.jsonl)" || fail "the continued session did not come back"
}
case_conflict() {
    pair
    echo from-a >> "$(p a s1.jsonl)"; sleep 2.1; echo from-b >> "$(p b s1.jsonl)"
    sync a; sync b; sync a
    grep -q from-b "$(p a s1.jsonl)" && grep -q from-a "$(p a s1.jsonl.conflict1)" || fail "one side is lost"
    [[ $(problem a) == *conflict1* ]] || fail "not reported"
    rm "$(p a s1.jsonl.conflict1)"; sync a; sync b
    [ -z "$(problem a)$(problem b)" ] || fail "still reported: $(problem a)$(problem b)"
}
case_older_upload_wins() {
    pair; delay a
    echo from-b >> "$(p b s1.jsonl)"; sync b; sleep 2.1
    echo newer-from-a >> "$(p a s1.jsonl)"; sync a
    arrive shared/projects/p/s1.jsonl; arrive lists/b; sync a
    grep -rq newer-from-a "$d/a/.claude" "$d/a/state/filen-sync/claude/replaced" || fail "the newer turn is lost"
}
case_mass_deletion() {
    pair
    for i in $(seq 1 20); do rm "$(p a "s$i.jsonl")"; done
    sync a; [[ $(problem a) == *--force* ]] || fail "a deleted without asking: $(problem a)"
    sync b; [ -f "$(p b s4.jsonl)" ] || fail "b lost files"
    sync a --force || fail "--force: $(problem a)"
    sync b; [ -f "$(p b s4.jsonl)" ] && [[ $(problem b) == *--force* ]] || fail "b must ask too"
    sync b --force; [ ! -e "$(p b s4.jsonl)" ] && [ -z "$(problem b)" ] || fail "--force on b: $(problem b)"
}
case_hub_gone() {
    pair
    mv "$d/hub/claude/shared" "$d/gone"; echo more >> "$(p a s1.jsonl)"; sync a
    [ -n "$(problem a)" ] || fail "not reported"
    [ "$(ls "$d/a/.claude/projects/p" | wc -l)" = 30 ] || fail "files deleted"
    mv "$d/gone" "$d/hub/claude/shared"; sync a; sync b
    [ -z "$(problem a)" ] && cmp "$(p a s1.jsonl)" "$(p b s1.jsonl)" || fail "does not recover: $(problem a)"
}
case_list_not_written() {
    pair
    chmod a-w "$d/hub/claude/lists/a"; echo more >> "$(p a s1.jsonl)"; sync a
    chmod u+w "$d/hub/claude/lists/a"; sync a; sync b
    cmp "$(p a s1.jsonl)" "$(p b s1.jsonl)" || fail "b never heard of the change"
}
case_needs_resync() {
    mkdir -p "$d"/{a/.claude/projects,hub}; ln -s hub "$d/view-a"; ln -s hub "$d/view-b"
    sync a; [[ $(problem a) == *--resync* ]] && [ ! -e "$d/hub/claude/shared" ] || fail "synced before the first --resync"
    rm -r "$d"/{a,hub,view-a,view-b}; pair
    rm "$d/a/state/filen-sync/claude/bisync/"*; echo more >> "$(p a s1.jsonl)"
    sync a; [[ $(problem a) == *--resync* ]] || fail "lost records: $(problem a)"
    echo old > "$(p a s8.jsonl)"; touch -d '2 days ago' "$(p a s8.jsonl)"
    sync a --resync || fail "resync: $(problem a)"
    grep -q 'session 8' "$(p a s8.jsonl)" || fail "an older file won"
    grep -rq old "$d/a/state/filen-sync/claude/replaced" || fail "no copy of the replaced file"
    echo '# changed' >> "$d/a/state/filen-sync/claude/filter"
    sync a; [[ $(problem a) == *folders\ changed* ]] || fail "changed filter: $(problem a)"
}
case_killed() {
    pair
    head -c 60000000 /dev/zero > "$(p a big.jsonl)"
    RCLONE_BWLIMIT=5M sync a & sleep 2
    pkill -KILL -f "^rclone bisync $d/a/" || fail "rclone was not running"
    wait
    ls "$d/a/state/filen-sync/claude/bisync/" | grep -q lck || fail "no lock left, the case proves nothing"
    [ -f "$d/a/state/filen-sync/claude/problem" ] || fail "not reported"
    sync a; sync b
    cmp "$(p a big.jsonl)" "$(p b big.jsonl)" || fail "does not recover: $(problem a)"
    if find "$d/b/.claude" -name '*.partial' | grep -q .; then fail "a partial file spread"; fi
}
case_times() {
    pair
    local st="$d/a/state/filen-sync/claude"
    mkdir -p "$st/replaced"/{old,recent}; touch -d '16 days ago' "$st/replaced/old"; touch -d '13 days ago' "$st/replaced/recent"
    find "$d/a/.claude" -type d -exec touch -d '8 hours ago' {} +
    find "$d/a/.claude" -type f -newermt '9 hours ago' -print -quit | grep -q . || fail "setup"
    echo more >> "$(p a s1.jsonl)"; sync a
    [ ! -e "$st/replaced/old" ] && [ -e "$st/replaced/recent" ] || fail "wrong folders removed"
    touch -d '1 minute' "$st/start"; ! ran a || fail "ran without a reason"
    find "$d/a/.claude" -exec touch -h -d '9 hours ago' {} + ; touch -d '5 hours ago' "$st/start"; ! ran a || fail "ran after 5 hours"
    touch -d '7 hours ago' "$st/start"; ran a || [ -n "$(problem a)" ] || fail "no full run after 6 hours"
}

if [ "${1:-}" = --one ]; then
    case_name=$2 d=$3
    "case_$2" && echo "ok    $2"
    exit
fi
root=$(mktemp -d)
trap 'rm -rf -- "${root:?}"' EXIT
[ $# -gt 0 ] || mapfile -t all < <(sed -n 's/^case_\([a-z_]*\)() {.*/\1/p' "$0")
printf '%s\n' "${@:-${all[@]}}" | xargs -P 4 -I{} sh -c 'mkdir "$2/$1"; bash "$0" --one "$1" "$2/$1" || { tail -n 4 "$2/$1"/[ab].log; exit 1; }' "$0" {} "$root"
