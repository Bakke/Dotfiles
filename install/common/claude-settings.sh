# Sourced by the installers that own part of Claude Code's settings.json. Requires: jq.
CLAUDE_SETTINGS="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"

# merge_claude_settings <backup name> <label> <jq args...>
merge_claude_settings() {
    local backup="$CLAUDE_SETTINGS.pre-$1.bak" label=$2 merged
    shift 2
    mkdir -p "$(dirname "$CLAUDE_SETTINGS")"
    [ -s "$CLAUDE_SETTINGS" ] || echo '{}' > "$CLAUDE_SETTINGS"
    merged=$(jq "$@" "$CLAUDE_SETTINGS") || return
    if [ "$merged" = "$(cat "$CLAUDE_SETTINGS")" ]; then
        echo "$label already present in $CLAUDE_SETTINGS"
        return
    fi
    cp "$CLAUDE_SETTINGS" "$backup" || return
    printf '%s\n' "$merged" > "$CLAUDE_SETTINGS.tmp" && mv -f "$CLAUDE_SETTINGS.tmp" "$CLAUDE_SETTINGS" || return
    echo "$label added to $CLAUDE_SETTINGS (backup: $backup)"
}
