#!/usr/bin/env bash
# Show Claude Code only the name of simple-english, so it runs on request. Idempotent. Requires: jq.
set -euo pipefail

. "$HOME/.dotfiles/install/common/claude-settings.sh"

merge_claude_settings skill-overrides "Skill overrides" \
    '.skillOverrides += {"simple-english": "name-only"}'
