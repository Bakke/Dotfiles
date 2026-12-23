#!/usr/bin/env bash
# Set up the Atlassian Rovo MCP server for Claude Code (Bitbucket PRs and pipelines).
# Idempotent; safe to re-run. The API token lives in the keyring, see
# scripts/atlassian-mcp-headers. Requires: claude, jq, secret-tool.
set -euo pipefail

. "$HOME/.dotfiles/install/common/claude-settings.sh"

DOTFILES="$HOME/.dotfiles"
BIN="$HOME/.local/bin"
HOOK="$DOTFILES/config/claude/hooks/atlassian-write-allowlist"

mkdir -p "$BIN"
ln -sfv "$DOTFILES/scripts/atlassian-mcp-headers" "$BIN/atlassian-mcp-headers"

claude mcp get atlassian > /dev/null 2>&1 \
    || claude mcp add-json --scope user atlassian \
        '{"type":"http","url":"https://mcp.atlassian.com/v2/mcp","headersHelper":"atlassian-mcp-headers"}'

# Never merge or delete through MCP; writes go through the allowlist hook.
# Claude's Bash never reads the keyring; the headersHelper runs outside it.
merge_claude_settings atlassian-mcp "Atlassian MCP rules" --arg hook "$HOOK" '
    ["mcp__atlassian__executeDestructive", "Bash(secret-tool *)", "Bash(atlassian-mcp-headers *)"] as $deny
    | .permissions.deny = ((.permissions.deny // []) - $deny + $deny)
    | .hooks.PreToolUse = ((.hooks.PreToolUse // []) | map(select(all(.hooks[]?; .command != $hook)))
        + [{"matcher": "mcp__atlassian__execute|mcp__atlassian__executeWrite", "hooks": [{"type": "command", "command": $hook}]}])
'
