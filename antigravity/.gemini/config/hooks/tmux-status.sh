#!/usr/bin/env bash
# Publishes Antigravity's state (@claude_state, shared with tmux.conf's status dot),
# session title (@agy_title, from ConversationService), and session id (@agy_session,
# for tmux-resurrect). Subagent conversations are ignored so they never clobber the pane.
set -uo pipefail

input=$(cat)
IFS=$'\x1f' read -r event cid root_cid cwd inv_num term_reason transcript < <(
  jq -r '[
    .hookEventName // "",
    .conversationId // "",
    .rootConversationId // "",
    .cwd // "",
    (.invocationNum // -1 | tostring),
    .terminationReason // "",
    .transcriptPath // ""
  ] | join("\u001f")' <<<"$input" 2>/dev/null || printf '\x1f\x1f\x1f\x1f-1\x1f\x1f'
)

emit_pass() {
  case "$event" in
    PreToolUse | Stop) printf '{"decision":"allow"}\n' ;;
    *) printf '{}\n' ;;
  esac
  exit 0
}

[ -n "${TMUX_PANE:-}" ] || emit_pass
[ -n "$cid" ] || emit_pass
# Ignore subagents so they never overwrite the main pane's title, session or state dot.
if [ -n "$root_cid" ] && [ "$cid" != "$root_cid" ]; then
  emit_pass
fi

fetch_title() {
  [ -n "${ANTIGRAVITY_LS_ADDRESS:-}" ] && [ -n "${ANTIGRAVITY_CSRF_TOKEN:-}" ] || return 0
  local body title
  body=$(jq -nc --arg id "$cid" '{conversationId: $id}')
  title=$(curl -fsS --max-time 1 -X POST \
    "http://${ANTIGRAVITY_LS_ADDRESS}/product.v1.ConversationService/GetConversation" \
    -H "Content-Type: application/json" \
    -H "Connect-Protocol-Version: 1" \
    -H "x-antigravity-csrf-token: ${ANTIGRAVITY_CSRF_TOKEN}" \
    -d "$body" 2>/dev/null | jq -r '.annotations.title // empty' 2>/dev/null || true)
  title=$(printf '%s' "$title" | tr '\r\n\t' '   ' | sed 's/^ *//; s/ *$//')
  printf '%s' "$title"
}

update_title() {
  local title cur
  title=$(fetch_title)
  if [ -n "$title" ]; then
    tmux set -p -t "$TMUX_PANE" @agy_title "$title" >/dev/null 2>&1 || true
    return 0
  fi
  cur=$(tmux show-options -pv -t "$TMUX_PANE" @agy_title 2>/dev/null || true)
  if [ -z "$cur" ] && [ -n "$cwd" ]; then
    tmux set -p -t "$TMUX_PANE" @agy_title "$(basename "$cwd")" >/dev/null 2>&1 || true
  fi
}

case "$event" in
  SessionStart)
    tmux set -p -t "$TMUX_PANE" @agy_session "$cid" >/dev/null 2>&1 || true
    update_title
    ;;
  PreInvocation)
    [ "$inv_num" = "0" ] || emit_pass
    tmux set -p -t "$TMUX_PANE" @agy_session "$cid" >/dev/null 2>&1 || true
    tmux set -w -t "$TMUX_PANE" @claude_state running >/dev/null 2>&1 || true
    update_title
    ;;
  PreToolUse)
    tmux set -w -t "$TMUX_PANE" @claude_state input >/dev/null 2>&1 || true
    ;;
  PostToolUse)
    tmux set -w -t "$TMUX_PANE" @claude_state running >/dev/null 2>&1 || true
    ;;
  Stop)
    tmux set -p -t "$TMUX_PANE" @agy_session "$cid" >/dev/null 2>&1 || true
    update_title
    state=done
    case "$term_reason" in
      ERROR) state=blocked ;;
      USER_CANCELED) state=done ;;
      *)
        if [ -n "$transcript" ] && [ -r "$transcript" ]; then
          msg=$(tail -n 40 "$transcript" 2>/dev/null | jq -rs \
            '[.[] | select(.type == "PLANNER_RESPONSE" and (.content | type == "string")) | .content] | last // empty' 2>/dev/null || true)
          if [[ ${msg%"${msg##*[![:space:]]}"} == *\? ]]; then
            state=input
          fi
        fi
        ;;
    esac
    tmux set -w -t "$TMUX_PANE" @claude_state "$state" >/dev/null 2>&1 || true
    ;;
esac

emit_pass
