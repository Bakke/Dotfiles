#!/usr/bin/env bash
# Register the identity-leak hook for Claude Code. Idempotent; safe to re-run. Requires: jq.
set -euo pipefail

. "$HOME/.dotfiles/install/common/claude-settings.sh"

HOOK="$HOME/.dotfiles/config/claude/hooks/block-identity-leak.sh"
PRIVATE="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/private"

mkdir -p -m 700 "$PRIVATE"

# Keep Claude from opening the private block list by accident
merge_claude_settings identity-leak-hook "Identity-leak hook" \
    --arg hook "$HOOK" --arg deny "Read(~/.claude/private/**)" '
    .permissions.deny = ((.permissions.deny // []) - ["Read(~/.dotfiles/config/claude/block-strings)", $deny] + [$deny])
    | .hooks.PreToolUse = ((.hooks.PreToolUse // []) | map(select(all(.hooks[]?; (.command // "") | endswith("/block-identity-leak.sh") | not)))
        + [{"matcher": "Bash|WebFetch|WebSearch", "hooks": [{"type": "command", "command": $hook}]}])
'
