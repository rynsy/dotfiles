#!/usr/bin/env bash
# guard.sh: PreToolUse hook that blocks actions the instructions forbid, so the rule
# lives here instead of in prose. Denies with a reason; never rewrites input.
# Rules (inventory ids in brackets, from the 2026-12-05 instructions eval):
#   private   no tool touches ~/Documents/journal-private (the diary)        [R01]
#   hub       no access to ~/code/cdar or ~/code/incpas from outside them   [R02]
#   code      no Edit/Write, redirect or file-writing command under          [R04]
#             ~/code/<repo>; use ~/worktrees. A hub session may edit its own
#             hub; prefixes in ~/.claude/guard-code-edit-ok are allowed.
#   push      no push to master/main of dev-stack (git or GitHub MCP)        [R17]
#   merge     merge authority as decided 2026-12-10 (AGENTS.md), for        [R46 R47]
#             gh pr merge and the GitHub MCP merge tool:
#               explicit PR + pinned head sha; rynsy repos only; never from a
#               client hub; never dotfiles or INCPAS; journal unless it touches
#               AGENTS.md, CLAUDE.md, .githooks/, .claude/, .github/; dev-stack not 02:00-08:00 ET
#   kubectl   no kubectl apply/patch/edit/replace/set/create/delete/scale   [R49]
#             (client-side only is fine: --dry-run=client; set/patch --local)
#   vault     no `vault kv put` (wipes sibling fields); no root token       [R56 R58]
#   wifi      no iwctl, no `systemctl start iwd` (2026-11-12 Wi-Fi outage)
#   emit      no issue/PR/comment/review writes to repos not owned by rynsy [R91]
#             (gh CLI and GitHub MCP)
# Other lanes: Antigravity calls this through antigravity/.gemini/config/hooks/guard.sh;
# Grok calls it through grok/.grok/hooks/guard.sh (and still loads the Claude hook).
# Every block appends one line to ${XDG_STATE_HOME:-~/.local/state}/agent-guard/denies.jsonl.
# Test: guard-selftest.
set -uo pipefail
input=$(cat)
# Grok native hooks send camelCase; Claude-compat sends snake_case. Accept both.
# Daemon file tools keep the path as written in toolInput and put the absolute
# path in resolvedPath; a relative write would otherwise miss the ~/code rule.
input=$(jq -c '
  .tool_name = (.tool_name // .toolName // "")
  | .cwd = (.cwd // .workspaceRoot // "")
  | .tool_input = (.tool_input // .toolInput // {})
  | if (.resolvedPath // "") != "" then
      .tool_input.file_path = .resolvedPath
      | .tool_input.path = .resolvedPath
    else . end
' <<<"$input" 2>/dev/null) || true
tool=$(jq -r '.tool_name // ""' <<<"$input")
cwd=$(jq -r '.cwd // ""' <<<"$input")
truncated=$(jq -r '.toolInputTruncated // .tool_input_truncated // false' <<<"$input")
# Lane, for the deny log only: an adapter names itself in GUARD_LANE; Claude Code sets CLAUDE_PROJECT_DIR.
tool0=$tool; lane=${GUARD_LANE:-${CLAUDE_PROJECT_DIR:+claude}}
# Grok tool names, including the daemon route (`write`) and Grok Build (`Shell`, `StrReplace`).
case $tool in
  run_terminal_command|Shell) tool=Bash ;;
  read_file) tool=Read ;;
  search_replace|StrReplace|hashline_edit) tool=Edit ;;
  write|hashline_write|Delete) tool=Write ;;
  list_dir) tool=Glob ;;
  grep) tool=Grep ;;
esac
[ "$tool" = "$tool0" ] || lane=${GUARD_LANE:-grok}
lane=${lane:-unknown}
H=${HOME%/}

deny() {
  # Count the block: time, rule, lane, tool, cwd. Never the command, a path or the reason.
  { d=${XDG_STATE_HOME:-$HOME/.local/state}/agent-guard && mkdir -p "$d" \
    && jq -nc --arg at "$(date -u +%FT%TZ)" --arg rule "$1" --arg lane "$lane" --arg tool "$tool0" --arg cwd "$cwd" \
      '{at: $at, rule: $rule, lane: $lane, tool: $tool, cwd: $cwd}' >>"$d/denies.jsonl"; } 2>/dev/null || true
  jq -n --arg r "Blocked by guard.sh ($1): $2" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  exit 0
}
[ "$truncated" = true ] && deny truncated "This tool call was truncated, so a path in it cannot be checked. Retry with a smaller input."
ti() { jq -r ".tool_input.$1 // empty" <<<"$input"; }

# May this path under ~/code be written? Own hub from inside it, or an allowlisted prefix.
code_ok() {
  local p=$1 hub pre
  for hub in cdar incpas; do
    case $cwd in "$H/code/$hub"|"$H/code/$hub/"*) case $p in "$H/code/$hub/"*) return 0 ;; esac ;; esac
  done
  [ -f "$H/.claude/guard-code-edit-ok" ] || return 1
  while IFS= read -r pre; do
    [ -n "$pre" ] && case $p in "${pre/#\~/$H}"*) return 0 ;; esac
  done <"$H/.claude/guard-code-edit-ok"
  return 1
}
code_deny() { deny code "~/code/<repo> stays on its default branch. Make a worktree (scripts/wt <repo> <branch>) and edit there."; }

# Merge authority (AGENTS.md, decided 2026-12-10). Args: owner repo pr-number.
merge_policy() {
  local owner=$1 repo=$2 pr=$3 files h
  case $cwd in "$H/code/cdar"*|"$H/code/incpas"*)
    deny merge "Client-hub merges need Ryan's approval in this session; he runs the merge." ;;
  esac
  [ "$owner" = rynsy ] || deny merge "$owner/$repo is not Ryan's repo; merging there is his call."
  case ${repo,,} in
    dotfiles|incpas) deny merge "rynsy/$repo is outside agent merge authority; Ryan merges it." ;;
    journal)
      files=$(gh pr view "$pr" -R rynsy/journal --json files --jq '.files[].path' 2>/dev/null)
      [ -n "$files" ] || deny merge "Couldn't list this journal PR's files; Ryan merges it."
      if grep -qE '^(AGENTS\.md|CLAUDE\.md|\.githooks/|\.claude/|\.github/)' <<<"$files"; then
        deny merge "journal PRs touching AGENTS.md, CLAUDE.md, .githooks/, .claude/ or .github/ are Ryan's to merge."
      fi
      ;;
    dev-stack)
      h=${GUARD_HOUR:-$(TZ=America/New_York date +%H)}
      h=$((10#$h))
      [ $h -ge 2 ] && [ $h -lt 8 ] && deny merge "No dev-stack merges 02:00-08:00 ET (merging deploys). Wait for 08:00."
      ;;
  esac
}

# GitHub MCP tools: same push, merge and emit rules as the gh CLI below.
# Claude Code names them mcp__plugin_github_github__<op>; Grok names them github__<op>.
case $tool in
  mcp__plugin_github_github__*|mcp__github__*|github__*)
    op=${tool##*__}
    owner=$(ti owner); repo=$(ti repo)
    case $op in
      merge_pull_request)
        [ -n "$(ti expectedHeadSha)" ] || deny merge "Pass expectedHeadSha (the head of the green run), so a push after the checks can't slip in."
        merge_policy "$owner" "$repo" "$(ti pullNumber)"
        ;;
      push_files|create_or_update_file|delete_file)
        case "$repo:$(ti branch)" in dev-stack:master|dev-stack:main|dev-stack:)
          deny push "A write to dev-stack master is a production change (Argo CD auto-syncs). Use a branch and a PR." ;;
        esac
        ;;
      add_issue_comment|issue_write|sub_issue_write|update_issue_comment|create_pull_request|update_pull_request|pull_request_review_write|add_comment_to_pending_review|add_reply_to_pull_request_comment|request_copilot_review|fork_repository)
        [ "$owner" = rynsy ] || deny emit "Writing to $owner's repo reaches other people. Draft it and show Ryan; he files it or approves this exact text."
        ;;
    esac
    exit 0
    ;;
esac

# Text to check for paths: the file/path/pattern fields, or the whole Bash command.
case $tool in
  Bash) text=$(ti command) ;;
  # Any path-like field, so Grok's argument names are covered as well as Claude's.
  *) text=$(jq -r '[.tool_input | to_entries[]? | select((.key | test("path|file|dir|pattern|target"; "i")) and (.value | type == "string")) | .value] | join(" ")' <<<"$input") ;;
esac
# Resolve relative Read/Edit/Write/Grep/Glob paths against cwd; ~ against $HOME.
abs=${text//\~/$H}
case $tool in Read|Edit|Write|NotebookEdit|Grep|Glob) [ -n "$abs" ] && [ "${abs:0:1}" != / ] && abs="$cwd/$abs" ;; esac

# private: the diary repo, by any tool, from anywhere.
case $cwd in "$H/Documents/journal-private"*) abs="$abs $cwd/" ;; esac
if grep -qE "Documents/journal-private(/|$|[^A-Za-z0-9_-])" <<<"$abs"; then
  deny private "~/Documents/journal-private is Ryan's private diary. If he asked for something from it in this session, he pastes it."
fi

# hub: client hubs are reachable only from a session opened inside them.
# hub_check <text> <base dir>: deny when a word of the text, resolved against the base
# dir, is a path into a client hub. A word that only contains "code/<hub>" somewhere
# else (a URL, a worktree subfolder) is not the hub. A word that can't be resolved
# (~user, $VAR, a glob) and names code/<hub> is still denied.
hub_check() {
  local base=$2 word p hub
  local -a words
  IFS=$' \t\n;&|<>()=,"'\''`' read -rd '' -a words <<<"$1" || true
  for word in "${words[@]}"; do
    p=${word//\$\{HOME\}/$H}; p=${p//\$HOME/$H}
    case $p in "~") p=$H ;; "~/"*) p=$H/${p#\~/} ;; esac
    [ "${p:0:1}" = / ] || p="$base/$p"
    case $p in *..*|*/./*) p=$(realpath -ms -- "$p" 2>/dev/null || printf '%s' "$p") ;; esac
    for hub in cdar incpas; do
      case $cwd in "$H/code/$hub"|"$H/code/$hub/"*) continue ;; esac
      if [[ $p =~ "$H/code/$hub"(/|$|[^A-Za-z.]) ]] \
        || { [[ $word =~ code/$hub(/|$|[^A-Za-z.]) ]] && [[ $p == *[\~\$\*\?\{\[]* ]]; }; then
        deny hub "~/code/$hub is a client hub. Work on it in a session opened in that hub; from here, name the hub and nothing more."
      fi
    done
  done
}
[ "$tool" = Bash ] || hub_check "$text" "$cwd"  # Bash: per command below, after any `cd`

# code: no edits in ~/code/<repo>; in-flight work belongs in ~/worktrees.
if [ "$tool" = Edit ] || [ "$tool" = Write ] || [ "$tool" = NotebookEdit ]; then
  case $abs in "$H/code/"*/*) code_ok "$abs" || code_deny ;; esac
fi

[ "$tool" = Bash ] || exit 0

# code, Bash side: is this word a path under ~/code that may not be written?
bad_code_path() {
  local p=$1
  p=${p//[\"\']/}; p=${p//\~/$H}
  [ -n "$p" ] || return 1
  [ "${p:0:1}" = / ] || p="$ecwd/$p"
  case $p in "$H/code/"*/*) code_ok "$p" && return 1; return 0 ;; esac
  return 1
}

# Text that is data, not commands, is dropped before the per-command rules below
# (the private rule above still reads all of it).
# 1. The value of a message flag (-m, --message, --body, --title), unless it can run
#    something: a double-quoted value holding $ or a backtick is kept.
cmd=$text
re_d='(^|[[:space:]])(-m|--message|--body|--title)([[:space:]]+|=)"[^"$`\\]+"'
re_s="(^|[[:space:]])(-m|--message|--body|--title)([[:space:]]+|=)'[^']+'"
while [[ $cmd =~ $re_d ]] || [[ $cmd =~ $re_s ]]; do
  cmd=${cmd/"${BASH_REMATCH[0]}"/"${BASH_REMATCH[1]}${BASH_REMATCH[2]} ''"}
done
# 2. A heredoc body, when nothing in the command can run it. All of these must hold,
#    else every body is checked as before:
#    - the rest of the command (bodies aside) names no shell, interpreter, kubectl or
#      vault, has no `<(`, no `.` command, and no word run from a variable or $( );
#    - the heredoc's reader only stores or prints it (cat, tee, git, gh, jq);
#    - nothing is piped on from the heredoc;
#    - no other word on the reader's line (the file it writes) shows up again
#      anywhere in the command (`cat > x.sh <<EOF … EOF; ./x.sh` keeps its body).
#    The heredoc's own line is always kept.
strip_heredocs() { # strip_heredocs all|data  (all: drop every body, to see the rest)
  local mode=$1 line delim='' keep=0 head tail first t
  local re='<<-?[[:space:]]*["'\'']?([A-Za-z_][A-Za-z0-9_]*)'
  while IFS= read -r line || [ -n "$line" ]; do
    if [ -n "$delim" ]; then
      [ "${line#"${line%%[!$'\t']*}"}" = "$delim" ] && { delim=''; continue; }
      [ $keep = 1 ] && printf '%s\n' "$line"
      continue
    fi
    printf '%s\n' "$line"
    if [[ ${line//<<</ } =~ $re ]]; then
      delim=${BASH_REMATCH[1]}; keep=1
      [ "$mode" = all ] && { keep=0; continue; }
      head=${line%%<<*}; tail=${line#*<<}
      head=${head##*[;&|(]}; read -r first head <<<"$head"; read -r _ tail <<<"$tail"
      case $first in cat|tee|git|gh|jq)
        [[ $tail == *'|'* ]] || keep=0
        for t in $head $tail; do
          t=${t//[\"\'>]/}; t=${t##*/}
          case $t in ''|-*) continue ;; esac
          [ "$(grep -cxF -- "$t" <<<"$rest_words")" -ge 2 ] && keep=1
        done ;;
      esac
    fi
  done
}
rest=$(strip_heredocs all <<<"$cmd")
runs='(^|[^A-Za-z0-9_./-])(bash|sh|zsh|dash|ksh|fish|eval|source|exec|env|command|nohup|time|timeout|python[0-9.]*|perl|ruby|node|ssh|xargs|sudo|kubectl|vault)([^A-Za-z0-9_-]|$)'
runs+='|<\(|(^|[;&|(])[[:space:]]*(\.[[:space:]]|"?[$`])'
if ! grep -qE "$runs" <<<"$rest"; then
  rest_words=$(tr ' \t;&|()<>="'\''' '\n' <<<"$rest" | sed 's#.*/##')
  set -f; cmd=$(strip_heredocs data <<<"$cmd"); set +f
fi

# Split on ; & | and newlines so each simple command is checked alone.
ecwd=$cwd  # cwd after any `cd DIR` earlier in the same command
while IFS= read -r seg; do
  seg=$(sed -E 's/^[[:space:]]*//; s/^(sudo|env|command|exec|time|timeout [0-9smh]+)[[:space:]]+//' <<<"$seg")
  read -ra w <<<"$seg"
  [ ${#w[@]} -gt 0 ] || continue
  if [ "${w[0]}" = cd ] && [ -n "${w[1]:-}" ]; then
    d=${w[1]//[\"\']/}; d=${d/#\~/$H}; [ "${d:0:1}" = / ] || d="$ecwd/$d"; ecwd=$d
  fi
  hub_check "$seg" "$ecwd"

  # code: redirect targets and file-writing commands. git is left alone (worktree add/remove, pull).
  while IFS= read -r t; do
    # Only plain path-like targets: a quoted `>` (jq '.n > 3', commit messages) is not a redirect.
    grep -qE '^[~/A-Za-z0-9_.@-][~/A-Za-z0-9_.@+,=-]*$' <<<"$t" && bad_code_path "$t" && code_deny
  done < <(grep -oE '>>?[[:space:]]*[^[:space:]>]+' <<<"$seg" | sed -E 's/^>>?[[:space:]]*//')
  args=(); for x in "${w[@]:1}"; do case $x in -*) ;; *) args+=("$x") ;; esac; done
  targets=()
  case ${w[0]} in
    rm|rmdir|unlink|touch|mkdir|chmod|chown|truncate|tee) targets=("${args[@]}") ;;
    cp|mv|ln|install|rsync) [ ${#args[@]} -gt 0 ] && targets=("${args[-1]}") ;;
    sed|perl) grep -qE '(^| )-[a-zA-Z]*i' <<<" ${w[*]:1}" && targets=("${args[@]}") ;;
  esac
  for t in "${targets[@]}"; do bad_code_path "$t" && code_deny; done

  case ${w[0]} in
    git)
      # Find the subcommand and any -C dir.
      gdir=$ecwd; j=1
      while [ $j -lt ${#w[@]} ]; do
        case ${w[j]} in
          -C) gdir=${w[j+1]:-}; gdir=${gdir//[\"\']/}; gdir=${gdir//\~/$H}; [ "${gdir:0:1}" = / ] || gdir="$ecwd/$gdir"; j=$((j + 2)) ;;
          -c) j=$((j + 2)) ;;
          -*) j=$((j + 1)) ;;
          *) break ;;
        esac
      done
      [ "${w[j]:-}" = push ] || continue
      url=$(git -C "$gdir" remote get-url origin 2>/dev/null || true)
      grep -q 'dev-stack' <<<"$url" || continue
      rest=" ${w[*]:j+1} "
      if grep -qE '[ :+](master|main)( |$)|refs/heads/(master|main)' <<<"$rest"; then
        deny push "A push to dev-stack master is a production change (Argo CD auto-syncs). Push a branch and open a PR."
      fi
      # Bare `git push` (no refspec) from master pushes master.
      if ! grep -qE ' [^-][^ ]* [^-]' <<<"$rest"; then
        br=$(git -C "$gdir" symbolic-ref --short HEAD 2>/dev/null || true)
        [ "$br" = master ] || [ "$br" = main ] && deny push "You are on $br in dev-stack; a push is a production change. Push a branch and open a PR."
      fi
      ;;
    gh)
      sub="${w[1]:-} ${w[2]:-}"
      # owner/repo the command targets: -R/--repo, a github.com URL, else the origin of cwd (after any `cd`).
      slug=$(grep -oE -- '(-R|--repo)[ =]+[^ ]+' <<<"$seg" | sed -E 's/^(-R|--repo)[ =]+//' | head -1)
      [ -n "$slug" ] || slug=$(grep -oE 'github\.com[/:][^/ ]+/[^/ ]+' <<<"$seg" | sed -E 's#github\.com[/:]##' | head -1)
      [ -n "$slug" ] || slug=$(git -C "$ecwd" remote get-url origin 2>/dev/null | sed -nE 's#.*github\.com[/:]([^/]+/[^/]+)$#\1#p')
      slug=${slug%.git}; owner=${slug%%/*}; repo=${slug#*/}
      if [ "$sub" = "pr merge" ]; then
        pr=$(grep -oE '(^| )([0-9]+|https://github.com/[^ ]+/pull/[0-9]+)( |$)' <<<" ${w[*]:3} " | grep -oE '[0-9]+ *$' | head -1 | tr -d ' ')
        [ -n "$pr" ] || deny merge "gh pr merge needs an explicit PR number (without one it merges the checked-out branch's PR)."
        grep -q -- '--match-head-commit' <<<"$seg" \
          || deny merge "Merge with --match-head-commit <sha of the green run>, so a push after the checks can't slip in."
        [ -n "$slug" ] || deny merge "Could not tell which repo this merges; pass -R owner/repo."
        merge_policy "$owner" "$repo" "$pr"
      fi
      case $sub in
        "issue create"|"issue comment"|"issue edit"|"issue close"|"pr create"|"pr comment"|"pr review"|"pr edit"|"pr close"|"repo fork"|"release create")
          if [ -n "$owner" ] && [ "$owner" != rynsy ]; then
            deny emit "Writing to $owner's repo reaches other people. Draft it and show Ryan; he files it or approves this exact text."
          fi
          ;;
      esac
      ;;
    kubectl)
      skip=0
      for x in "${w[@]:1}"; do
        [ $skip = 1 ] && { skip=0; continue; }
        case $x in
          --context|--namespace|--kubeconfig|--cluster|--user|-n|-l|-o|-f|--selector|--output) skip=1; continue ;;
          -*) continue ;;
        esac
        # Client-side only, so allowed: --dry-run=client on any verb, --local on set/patch.
        # The flag must be the only one of its kind (the last one wins in kubectl) and
        # must come before any # comment.
        dry=''; loc=''
        for y in "${w[@]:1}"; do
          case $y in
            '#'*) break ;;
            --dry-run=client) dry=${dry:-ok} ;;
            --dry-run*) dry=no ;;
            --local|--local=true) loc=${loc:-ok} ;;
            --local*) loc=no ;;
          esac
        done
        [ "$dry" = ok ] && break
        case $x in set|patch) [ "$loc" = ok ] && break ;; esac
        case $x in
          apply|patch|edit|replace|set|create|delete|scale)
            deny kubectl "kubectl $x changes the cluster outside git. Change dev-stack by PR (Argo CD applies it); if Ryan asked for a live change, he runs it." ;;
        esac
        break
      done
      ;;
    vault)
      [ "${w[1]:-}" = kv ] && [ "${w[2]:-}" = put ] && deny vault "vault kv put replaces the whole secret and wipes its other fields. Use vault kv patch."
      ;;
    iwctl|*/iwctl)
      deny wifi "iwctl starts iwd, which fights wpa_supplicant and drops the laptop's Wi-Fi. Use nmcli or iw (journal runbooks/laptop-wifi.md)." ;;
    systemctl)
      [ "${args[0]:-}" = start ] && [[ " ${args[*]:1} " =~ \ iwd(\.service)?\  ]] \
        && deny wifi "Starting iwd fights wpa_supplicant and drops the laptop's Wi-Fi. Use NetworkManager (journal runbooks/laptop-wifi.md)."
      ;;
  esac
  grep -qE 'VAULT_ROOT_TOKEN|vault login[^|;&]*root' <<<"$seg" && deny vault "Never use the Vault root token. Use the scoped agent token; a 403 means stop and ask Ryan."
done < <(tr ';&|' '\n\n\n' <<<"$cmd")
exit 0
