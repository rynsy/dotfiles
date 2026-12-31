#!/usr/bin/env bash
# PreToolUse: Grok adapter for ~/.claude/hooks/guard.sh, same shape as the Antigravity adapter.
# Normalizes Grok's camelCase payload, then runs the shared guard. Denies when guard.sh is
# missing or the payload is unreadable: a guard that isn't there must not read as allowed.
# Matcher is omitted in guard.json so every tool is checked, including daemon-route `write`
# and GitHub MCP `github__*`, which the Claude matcher used to miss.
set -uo pipefail

claude_hooks=${CLAUDE_HOOKS_DIR:-$HOME/.claude/hooks}
guard="$claude_hooks/guard.sh"
deny() {
  jq -nc --arg r "$1" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

input=$(cat)
[ -x "$guard" ] || deny "guard.sh not found at $guard; restow the claude dotfiles package."

payload=$(jq -c '
  {
    tool_name: (.tool_name // .toolName // ""),
    cwd: (.cwd // .workspaceRoot // ""),
    tool_input: (.tool_input // .toolInput // {})
  }
  + (if .resolvedPath then {resolvedPath} else {} end)
  + (if .toolInputTruncated != null then {toolInputTruncated} elif .tool_input_truncated != null then {toolInputTruncated: .tool_input_truncated} else {} end)
' <<<"$input" 2>/dev/null) || deny "guard adapter could not read the tool call."
[ -n "$payload" ] || deny "guard adapter could not read the tool call."

out=$(printf '%s' "$payload" | GUARD_LANE=grok "$guard" 2>/dev/null) || deny "guard.sh failed."
if [ "$(jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"${out:-"{}"}" 2>/dev/null)" = deny ]; then
  printf '%s\n' "$out"
  exit 0
fi
# failClosed treats empty stdout as a deny, so the pass path has to say allow.
# An allow here means "not blocked"; it does not skip Grok's own permission prompt.
jq -nc '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"allow"}}'
exit 0
