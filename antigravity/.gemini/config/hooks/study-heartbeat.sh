#!/usr/bin/env bash
# PreInvocation(invocationNum==0) / PostToolUse(read_file): Antigravity adapter for
# ~/.claude/hooks/study-heartbeat.sh. Never blocks or fails a prompt; always emits {}.
run() {
  local claude_hooks study_script input claude_in
  claude_hooks=${CLAUDE_HOOKS_DIR:-$HOME/.claude/hooks}
  study_script="$claude_hooks/study-heartbeat.sh"
  [ -x "$study_script" ] || return 0

  input=$(cat)
  # Translate inside jq so multi-line prompts work and prompt text is never copied
  # beyond matching /socratic-tutor or /study-done. Subagents are ignored.
  claude_in=$(jq -c '
    select(((.rootConversationId // "") == "") or (.conversationId == .rootConversationId))
    | if .hookEventName == "PreInvocation" and (.invocationNum // -1) == 0 then
        {
          hook_event_name: "UserPromptSubmit",
          session_id: (.conversationId // ""),
          cwd: (.cwd // ""),
          prompt: (
            if ((.lastUserInput // "") | test("^/socratic-tutor(\\s|$)")) then "/socratic-tutor"
            elif ((.lastUserInput // "") | test("^/study-done(\\s|$)")) then "/study-done"
            else "" end
          )
        }
      elif .hookEventName == "PostToolUse"
        and (.toolCall.name // "") == "read_file"
        and ((.toolCall.args.Path // "") | test("(^|/)socratic-tutor/SKILL\\.md$")) then
        {
          hook_event_name: "PostToolUse",
          session_id: (.conversationId // ""),
          cwd: (.cwd // ""),
          tool_name: "Skill",
          tool_input: {skill: "socratic-tutor"}
        }
      else empty end
  ' <<<"$input" 2>/dev/null || true)

  [ -n "$claude_in" ] || return 0
  printf '%s' "$claude_in" | "$study_script"
}

run >/dev/null 2>&1
printf '{}\n'
exit 0
