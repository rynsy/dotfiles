#!/usr/bin/env bash
# Stop: refuse to end the turn while files changed during this session sit uncommitted in the
# worktree the main session is in (its cwd, under ~/worktrees) or in the vault's agent folders.
# Other worktrees are skipped: background agents work there and commit their own changes. A second stop in a row is
# allowed, so a reply that says why the changes stay uncommitted can end the turn.
# ponytail: "changed this session" = modified after the transcript file was created;
# deletions are not seen (no mtime).
set -uo pipefail
input=$(cat)
[ "$(jq -r '.stop_hook_active // false' <<<"$input")" = true ] && exit 0
transcript=$(jq -r '.transcript_path // empty' <<<"$input")
start=0
[ -n "$transcript" ] && [ -f "$transcript" ] && start=$(stat -c %W "$transcript" 2>/dev/null || echo 0)
[ "$start" -gt 0 ] 2>/dev/null || start=$(( $(date +%s) - 12 * 3600 ))

dirty=()
check_repo() {
  local repo=$1 prefix=$2 path
  while IFS= read -r line; do
    path=${line:3}; path=${path##* -> }; path=${path//\"/}
    [ -n "$prefix" ] && ! grep -qE "^($prefix)" <<<"$path" && continue
    [ -e "$repo/$path" ] || continue
    [ "$(stat -c %Y "$repo/$path")" -ge "$start" ] && dirty+=("$repo/$path")
  done < <(git -C "$repo" status --porcelain 2>/dev/null)
}
cwd=$(jq -r '.cwd // empty' <<<"$input")
top=$([ -n "$cwd" ] && git -C "$cwd" rev-parse --show-toplevel 2>/dev/null)
case "$top" in "$HOME"/worktrees/*) check_repo "$top" "" ;; esac
[ -d "$HOME/journal/.git" ] && check_repo "$HOME/journal" "raw/|workstreams/|runbooks/|wiki/|scripts/|AGENTS.md"

[ ${#dirty[@]} -eq 0 ] && exit 0
list=$(printf '%s\n' "${dirty[@]}" | head -20)
reason="Uncommitted changes from this session:
$list
Commit them (run ~/.claude/hooks/gate first where the repo has make check), or say in your reply why they stay uncommitted."
# Count the block: time, rule, lane, tool, cwd. Never a path or the reason.
lane=${GUARD_LANE:-${CLAUDE_PROJECT_DIR:+claude}}
{ d=${XDG_STATE_HOME:-$HOME/.local/state}/agent-guard && mkdir -p "$d" \
  && jq -nc --arg at "$(date -u +%FT%TZ)" --arg rule stop-dirty --arg lane "${lane:-unknown}" --arg tool Stop --arg cwd "$cwd" \
    '{at: $at, rule: $rule, lane: $lane, tool: $tool, cwd: $cwd}' >>"$d/denies.jsonl"; } 2>/dev/null || true
jq -n --arg r "$reason" '{decision: "block", reason: $r}'
