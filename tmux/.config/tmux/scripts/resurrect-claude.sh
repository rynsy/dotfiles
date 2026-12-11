#!/usr/bin/env bash
# tmux-resurrect post-save hook: rewrite each saved Claude or Antigravity pane's
# command to resume that pane's exact session (@claude_session / @agy_session),
# so a bare `claude` or `agy` comes back where it was.
# ponytail: other flags on the original command are dropped; carry them over if
# you start launching claude/agy with options that matter on resume.
file=$1
awk -F'\t' -v OFS='\t' '
  NR == FNR {
    if ($4 != "") claude_id[$1 FS $2 FS $3] = $4
    if ($5 != "") agy_id[$1 FS $2 FS $3] = $5
    next
  }
  $1 == "pane" {
    key = $2 FS $3 FS $6
    if (key in claude_id && $NF ~ /claude/) {
      split(substr($NF, 2), argv, " ")
      $NF = ":" argv[1] " --resume " claude_id[key]
    } else if (key in agy_id && $NF ~ /(^|[:\/ ])agy([[:space:]]|$)/) {
      split(substr($NF, 2), argv, " ")
      $NF = ":" argv[1] " --resume " agy_id[key]
    }
  }
  1
' <(tmux list-panes -a -F '#{session_name}	#{window_index}	#{pane_index}	#{@claude_session}	#{@agy_session}') "$file" >"$file.tmp" &&
  mv "$file.tmp" "$file"
