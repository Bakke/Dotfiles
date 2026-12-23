#!/usr/bin/env bash
# Register the status line for Claude Code. Idempotent; safe to re-run. Requires: jq.
set -euo pipefail

. "$HOME/.dotfiles/install/common/claude-settings.sh"

merge_claude_settings statusline "Status line" \
    --arg command "bash $HOME/.claude/statusline-command.sh" \
    '.statusLine += {"type": "command", "command": $command}'
