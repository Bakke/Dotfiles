#!/bin/bash
# Status line: context, 5-hour session and 7-day usage as bars, then the model, e.g. "ctx ████░░░░░░ 42% · ses ██░░░░░░░░ 17% · wk █░░░░░░░░░ 11% · Opus 5.6". Needs jq.
input=$(cat)

# Prints "<label> <coloured 10-cell bar> <pct>%", or "<label> --" when the value is missing.
# Green below 50%, yellow below 80%, red from 80%.
meter() {
    local label=$1 pct=$2 color bar='' i
    if [ -z "$pct" ]; then
        printf '%s --' "$label"
        return
    fi
    pct=$(printf '%.0f' "$pct")
    [ "$pct" -gt 100 ] && pct=100
    if [ "$pct" -ge 80 ]; then color='\033[31m'
    elif [ "$pct" -ge 50 ]; then color='\033[33m'
    else color='\033[32m'
    fi
    for i in 1 2 3 4 5 6 7 8 9 10; do
        if [ "$i" -le $(( (pct + 5) / 10 )) ]; then bar+='█'; else bar+='░'; fi
    done
    printf "%s ${color}%s\033[0m %d%%" "$label" "$bar" "$pct"
}

field() {
    command -v jq >/dev/null 2>&1 || return
    printf '%s' "$input" | jq -r "$1 // empty" 2>/dev/null
}

meter ctx "$(field .context_window.used_percentage)"
# Subscription limits (5-hour session, 7-day week) only exist on subscription plans; omit them otherwise.
ses=$(field .rate_limits.five_hour.used_percentage)
[ -n "$ses" ] && printf ' · ' && meter ses "$ses"
wk=$(field .rate_limits.seven_day.used_percentage)
[ -n "$wk" ] && printf ' · ' && meter wk "$wk"
model=$(field .model.display_name)
[ -n "$model" ] && printf ' · %s' "$model"
exit 0
