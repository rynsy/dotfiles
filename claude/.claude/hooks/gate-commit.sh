#!/usr/bin/env bash
# PreToolUse(Bash): deny `git commit` in a repo that has `make check` unless the gate
# passed on this exact tree. Run ~/.claude/hooks/gate in the repo to pass it.
# Also denies `git commit -a/--all` in the journal vault's main checkout (stage by path there).
# ponytail: each commit's repo is found from `git -C <dir>` or the last `cd <dir>` before it,
# else the session cwd; a repo named by a shell expansion is denied. A commit run from a script,
# alias or subshell elsewhere is not seen.
set -uo pipefail
here=$(dirname "$(readlink -f "$0")")
input=$(cat)
cmd=$(jq -r '.tool_input.command // ""' <<<"$input")
# Find a `git ... commit` in any segment of the command line: skip git's global options
# (-c k=v, -C dir, --git-dir=...) and read the first real word as the subcommand.
dirs=(); alls=(); last_cd=""
while IFS= read -r segment; do
  read -ra words <<<"$segment"
  for ((i = 0; i < ${#words[@]}; i++)); do
    if [ "${words[i]}" = cd ] && [ $((i + 1)) -lt ${#words[@]} ]; then last_cd=${words[i+1]}; fi
    [ "${words[i]}" = git ] || continue
    gdir=""; j=$((i + 1))
    while [ $j -lt ${#words[@]} ]; do
      case ${words[j]} in
        -C) gdir=${words[j+1]:-}; j=$((j + 2)) ;;
        -c|--git-dir|--work-tree|--namespace) j=$((j + 2)) ;;
        -*) j=$((j + 1)) ;;
        *) break ;;
      esac
    done
    [ "${words[j]:-}" = commit ] || continue
    dirs+=("${gdir:-${last_cd:-.}}")
    # Does it stage everything? --all, or a short-flag cluster with `a` before any flag that
    # takes a value (-am x stages all; -ma means message "a"). The value after -m/-F/-C/-c is skipped.
    # ponytail: a quoted multi-word message containing a lone -a word reads as the flag.
    all=0
    for ((k = j + 1; k < ${#words[@]}; k++)); do
      case ${words[k]} in
        --all) all=1 ;;
        -m|-F|-C|-c|-t|--message|--file|--author|--date|--template) k=$((k + 1)) ;;
        --*) ;;
        -*) flags=${words[k]#-}; flags=${flags%%[mFCct]*}; [[ $flags == *a* ]] && all=1 ;;
      esac
    done
    alls+=("$all")
  done
done < <(tr ';&|' '\n\n\n' <<<"$cmd")
[ ${#dirs[@]} -gt 0 ] || exit 0
cwd=$(jq -r '.cwd // empty' <<<"$input")

deny() {
  local tool lane d
  tool=$(jq -r '.tool_name // ""' <<<"$input"); lane=${GUARD_LANE:-${CLAUDE_PROJECT_DIR:+claude}}
  case $tool in run_terminal_command|Shell) lane=${GUARD_LANE:-grok} ;; esac; lane=${lane:-unknown}
  # Count the block: time, rule, lane, tool, cwd. Never the command, a path or the reason.
  { d=${XDG_STATE_HOME:-$HOME/.local/state}/agent-guard && mkdir -p "$d" \
    && jq -nc --arg at "$(date -u +%FT%TZ)" --arg rule "gate" --arg lane "$lane" --arg tool "$tool" --arg cwd "$cwd" \
      '{at: $at, rule: $rule, lane: $lane, tool: $tool, cwd: $cwd}' >>"$d/denies.jsonl"; } 2>/dev/null || true
  jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  exit 0
}

for n in "${!dirs[@]}"; do
  dir=${dirs[n]}
  case $dir in
    *'$'*|*'`'*) deny "Commit blocked: the repo is named by a shell expansion ($dir), so the gate cannot tell which tree is committed. Commit with a literal path (git -C /path commit ...), one command per repo after its gate." ;;
  esac
  [ "$dir" = . ] && dir=$cwd
  case $dir in /*|'~'*) ;; *) dir="$cwd/$dir" ;; esac
  dir=${dir/#\~/$HOME}
  dir=${dir//\"/}
  [ -d "$dir" ] || continue
  repo=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || continue
  # The vault's main checkout: other sessions leave uncommitted changes there, and -a sweeps them in.
  if [ "${alls[n]}" = 1 ]; then
    case $(readlink -f "$repo") in
      "$(readlink -f "$HOME/journal")"|"$(readlink -f "$HOME/Documents/journal")")
        deny "Commit blocked: git commit -a/--all in $repo would also commit other sessions' uncommitted changes. Stage your own files by path (git -C $repo add <paths>), then git commit without -a." ;;
    esac
  fi
  grep -qE '^check:' "$repo/Makefile" 2>/dev/null || continue
  stamp="$(git -C "$repo" rev-parse --git-dir)"
  case $stamp in /*) ;; *) stamp="$repo/$stamp" ;; esac
  stamp="$stamp/gate-pass"
  now=$(cd "$repo" && "$here/gate-fingerprint")
  [ -f "$stamp" ] && [ "$(cat "$stamp")" = "$now" ] && continue
  deny "Commit blocked: make check has not passed on this exact tree in $repo. Run '~/.claude/hooks/gate' there as its own command (it runs make check and stamps the tree), then commit in the next command. Any edit after the gate needs the gate again."
done
exit 0
