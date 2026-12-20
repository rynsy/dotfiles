#!/usr/bin/env bash
# PreToolUse(run_command): Antigravity adapter for ~/.claude/hooks/gate-commit.sh.
# Translates camelCase Antigravity payloads to Claude's Bash payload, delegates to the
# single gate-commit.sh implementation, and returns strict protojson allow/deny output.
set -uo pipefail

claude_hooks=${CLAUDE_HOOKS_DIR:-$HOME/.claude/hooks}
gate_script="$claude_hooks/gate-commit.sh"

input=$(cat)
[ -x "$gate_script" ] || { printf '{"decision":"allow"}\n'; exit 0; }

claude_in=$(jq -c '
  select((.toolCall.args.CommandLine // "") != "")
  | {
      tool_name: "Bash",
      tool_input: {command: .toolCall.args.CommandLine},
      cwd: (.toolCall.args.Cwd // .cwd // "")
    }
' <<<"$input" 2>/dev/null || true)

[ -n "$claude_in" ] || { printf '{"decision":"allow"}\n'; exit 0; }

out=$(printf '%s' "$claude_in" | GUARD_LANE=antigravity "$gate_script" 2>/dev/null || true)

decision=$(jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"${out:-"{}"}" 2>/dev/null || true)
if [ "$decision" = "deny" ]; then
  reason=$(jq -r '.hookSpecificOutput.permissionDecisionReason // "Commit blocked by gate-commit."' <<<"$out" 2>/dev/null || echo "Commit blocked by gate-commit.")
  jq -nc --arg r "$reason" '{decision: "deny", reason: $r}'
  exit 0
fi

printf '{"decision":"allow"}\n'
