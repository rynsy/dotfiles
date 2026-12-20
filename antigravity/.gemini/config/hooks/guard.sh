#!/usr/bin/env bash
# PreToolUse(.*): Antigravity adapter for ~/.claude/hooks/guard.sh, same shape as gate-commit.sh.
# run_command becomes Claude's Bash payload. For every other tool, each path-like argument is
# checked on its own: as a Write when the tool name says it changes files, else as a Read.
# Returns strict protojson: a deny with the reason, or {} (no opinion). Unlike gate-commit.sh it denies when guard.sh is
# missing: a guard that isn't there must not read as "allowed".
# ponytail: file tools are matched by argument name (path/file/dir/uri/target), not a fixed
# tool list, so a renamed tool stays covered. Tighten to exact names if this over-blocks.
set -uo pipefail

claude_hooks=${CLAUDE_HOOKS_DIR:-$HOME/.claude/hooks}
guard="$claude_hooks/guard.sh"
deny() { jq -nc --arg r "$1" '{decision: "deny", reason: $r}'; exit 0; }

input=$(cat)
[ -x "$guard" ] || deny "guard.sh not found at $guard; restow the claude dotfiles package."

payloads=$(jq -c '
  (.toolCall.args.Cwd // .cwd // "") as $cwd
  | (.toolCall.name // "") as $name
  | if $name == "run_command" then
      {tool_name: "Bash", tool_input: {command: (.toolCall.args.CommandLine // "")}, cwd: $cwd}
    else
      (if ($name | test("write|replace|edit|create|delete|remove|move|rename")) then "Write" else "Read" end) as $tool
      | (.toolCall.args // {}) | to_entries[]
      | select((.key | test("path|file|dir|uri|target"; "i")) and (.key | test("content|text"; "i") | not)
               and (.value | type == "string") and .value != "" and (.value | test("\\n") | not))
      | {tool_name: $tool, tool_input: {file_path: (.value | sub("^file://"; ""))}, cwd: $cwd}
    end
' <<<"$input" 2>/dev/null) || deny "guard adapter could not read the tool call."

while IFS= read -r p; do
  [ -n "$p" ] || continue
  out=$(printf '%s' "$p" | GUARD_LANE=antigravity "$guard" 2>/dev/null || true)
  if [ "$(jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"${out:-"{}"}" 2>/dev/null)" = deny ]; then
    deny "$(jq -r '.hookSpecificOutput.permissionDecisionReason // "Blocked by guard.sh."' <<<"$out")"
  fi
done <<<"$payloads"

# No opinion on the pass path: an explicit "allow" could answer Antigravity's own
# permission check as well, and this hook is only here to say no.
printf '{}\n'
