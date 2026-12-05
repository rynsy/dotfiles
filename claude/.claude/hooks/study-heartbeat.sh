#!/usr/bin/env bash
# Study-time capture: appends one line (UTC timestamp, session id, host; never
# the message) to ~/.local/state/study/heartbeats.jsonl for each message sent
# in a session that uses the socratic-tutor skill. lifelog's dbt turns the
# lines into 5-minute blocks; study-flush posts them.
#
# A session becomes a tutor session, remembered by an empty file
# sessions/<session id>, when the Skill tool loads socratic-tutor (PostToolUse)
# or a prompt starts with /socratic-tutor (UserPromptSubmit). A resumed session
# keeps its id, so the marker still holds.
# ponytail: `claude --resume --fork-session` gets a new id and is not counted
# until the skill loads again; a SessionStart hook that reads the transcript
# would close that, if it ever matters.
#
# A tutor session stops counting after STUDY_IDLE_MINUTES (default 30) with no
# message, or at once when Ryan types /study-done. Counting starts again when
# the skill loads or a prompt starts with /socratic-tutor. The marker's mtime is
# the last counted message.
#
# Pause: touch ~/.local/state/study/paused (rm it to resume).
# Never blocks or fails a prompt: prints nothing and always exits 0.
{
  dir=${STUDY_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/study}
  [ -e "$dir/paused" ] && exit 0

  # Only .tool_input.skill is read: .prompt is tested and dropped inside jq, and
  # the skill's args (the topic) are never looked at.
  IFS=$'\x1f' read -r event sid cwd tutor done < <(jq -r '
    [ .hook_event_name // "", .session_id // "", .cwd // "",
      ( if .hook_event_name == "PostToolUse"
        then .tool_name == "Skill" and ((.tool_input.skill // "") | test("^([^:]+:)?socratic-tutor$"))
        else (.prompt // "") | test("^/socratic-tutor(\\s|$)") end ),
      ((.prompt // "") | test("^/study-done(\\s|$)")) ] | map(tostring) | join("\u001f")')

  [[ $sid =~ ^[A-Za-z0-9_-]+$ ]] || exit 0
  # Folders never tracked: one name per line in an untracked file, matched without case
  # anywhere in the session's path. No file means this host is not set up: record nothing.
  skip=${STUDY_SKIP_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/study/skip-dirs}
  [ -r "$skip" ] || exit 0
  shopt -s nocasematch
  while read -r pat || [ -n "$pat" ]; do
    [[ -n $pat && $cwd == */"$pat"* ]] && exit 0
  done <"$skip"

  marker=$dir/sessions/$sid
  live=false
  [ -e "$marker" ] && [ -z "$(find "$marker" -mmin "+${STUDY_IDLE_MINUTES:-30}")" ] && live=true
  case $event in
    UserPromptSubmit)
      [ "$done" = true ] && { rm -f "$marker"; exit 0; }
      [ "$live" = true ] || [ "$tutor" = true ] || { rm -f "$marker"; exit 0; } ;;
    # The message that made the model load the skill was sent before the marker
    # was live, so it gets its heartbeat here. Loads in a live session add nothing.
    PostToolUse) [ "$tutor" = true ] && [ "$live" = false ] || exit 0 ;;
    *) exit 0 ;;
  esac

  mkdir -p "$dir/sessions" && touch "$marker" || exit 0
  host=${HOSTNAME//[^A-Za-z0-9._-]/}
  TZ=UTC printf '{"ts":"%(%Y-%m-%dT%H:%M:%SZ)T","session":"%s","host":"%s"}\n' -1 "$sid" "$host" >>"$dir/heartbeats.jsonl"
} >/dev/null 2>&1
exit 0
