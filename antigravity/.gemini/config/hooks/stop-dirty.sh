#!/usr/bin/env bash
# Stop: Antigravity adapter for ~/.claude/hooks/stop-dirty.sh.
# Blocks turn completion ("continue") if this session left uncommitted changes in its
# worktree or the vault's agent folders. Skips subagents, continuations and cancellations.
set -uo pipefail

claude_hooks=${CLAUDE_HOOKS_DIR:-$HOME/.claude/hooks}
stop_script="$claude_hooks/stop-dirty.sh"

input=$(cat)
[ -x "$stop_script" ] || { printf '{"decision":"allow"}\n'; exit 0; }

IFS=$'\x1f' read -r cid root_cid cont term_reason transcript cwd < <(
  jq -r '[
    .conversationId // "",
    .rootConversationId // "",
    (.continuationActive // false | tostring),
    .terminationReason // "",
    .transcriptPath // "",
    .cwd // ""
  ] | join("\u001f")' <<<"$input" 2>/dev/null || printf '\x1f\x1ffalse\x1f\x1f\x1f'
)

if [ -n "$root_cid" ] && [ "$cid" != "$root_cid" ]; then
  printf '{"decision":"allow"}\n'
  exit 0
fi

[ "$cont" = "true" ] && { printf '{"decision":"allow"}\n'; exit 0; }
case "$term_reason" in
  USER_CANCELED | ERROR | MAX_INVOCATIONS | MAX_FORCED_INVOCATIONS | MAX_TOKEN_BUDGET_EXCEEDED)
    printf '{"decision":"allow"}\n'
    exit 0 ;;
esac

claude_in=$(jq -nc --arg tp "$transcript" --arg cwd "$cwd" \
  '{stop_hook_active: false, transcript_path: $tp, cwd: $cwd}')
out=$(printf '%s' "$claude_in" | GUARD_LANE=antigravity "$stop_script" 2>/dev/null || true)

decision=$(jq -r '.decision // empty' <<<"${out:-"{}"}" 2>/dev/null || true)
if [ "$decision" = "block" ]; then
  reason=$(jq -r '.reason // "Uncommitted changes from this session."' <<<"$out" 2>/dev/null || echo "Uncommitted changes from this session.")
  jq -nc --arg r "$reason" '{decision: "continue", reason: $r}'
  exit 0
fi

printf '{"decision":"allow"}\n'
