#!/usr/bin/env bash
# rtk-hook-version: 2
# RTK Claude Code hook — rewrites commands to use rtk for token savings.
# Requires: rtk >= 0.23.0, jq
#
# This is a thin delegating hook: all rewrite logic lives in `rtk rewrite`,
# which is the single source of truth (src/discover/registry.rs).
# To add or change rewrite rules, edit the Rust registry — not this file.
#
# Local changes (dotfiles): it passes the command through unchanged when rewriting would
# break it or its consumer — piped/redirected output (an rtk type sketch is not JSON), `;`,
# subshells, heredocs, files under /tmp/claude-*, tail/find/rg/diff and multi-file cat/head
# (their rtk stand-ins diverge; see below), auto mode (it refuses input a hook changed), and a hook
# whose hash no longer matches ~/.claude/hooks/.rtk-hook.sha256 (rtk itself then refuses to
# run). A rewrite calls rtk by absolute path, so a shell without it on PATH still works.
# Self-test: hooks-selftest.

if ! command -v jq &>/dev/null; then
  echo "[rtk] WARNING: jq is not installed. Hook cannot rewrite commands. Install jq: https://jqlang.github.io/jq/download/" >&2
  exit 0
fi

RTK=$(command -v rtk 2>/dev/null) || RTK=$HOME/.headroom/bin/rtk
if [ ! -x "$RTK" ]; then
  echo "[rtk] WARNING: rtk is not installed or not in PATH. Hook cannot rewrite commands. Install: https://github.com/rtk-ai/rtk#installation" >&2
  exit 0
fi

# Version guard: rtk rewrite was added in 0.23.0.
# Older binaries: warn once and exit cleanly (no silent failure).
RTK_VERSION=$("$RTK" --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
if [ -n "$RTK_VERSION" ]; then
  MAJOR=$(echo "$RTK_VERSION" | cut -d. -f1)
  MINOR=$(echo "$RTK_VERSION" | cut -d. -f2)
  # Require >= 0.23.0
  if [ "$MAJOR" -eq 0 ] && [ "$MINOR" -lt 23 ]; then
    echo "[rtk] WARNING: rtk $RTK_VERSION is too old (need >= 0.23.0). Upgrade: cargo install rtk" >&2
    exit 0
  fi
fi

INPUT=$(cat)
CMD=$(echo "$INPUT" | jq -r '.tool_input.command // empty')

if [ -z "$CMD" ]; then
  exit 0
fi

[ "$(echo "$INPUT" | jq -r '.permission_mode // empty')" = auto ] && exit 0

# rtk refuses to run any command while the installed hook differs from its stored hash.
if [ -f "$HOME/.claude/hooks/.rtk-hook.sha256" ] && command -v sha256sum &>/dev/null &&
  ! (cd "$HOME/.claude/hooks" && sha256sum -c --status .rtk-hook.sha256 2>/dev/null); then
  exit 0
fi

# Stderr merges and discards don't change what stdout feeds; anything else that does passes through.
PROBE=$(sed -E 's/[0-9]?>&[0-9]-?//g; s#[0-9]?>[[:space:]]*/dev/null##g' <<<"$CMD")
case $PROBE in
  *'|'* | *'>'* | *'<'* | *';'* | *'$('* | *'`'* | *$'\n'* | */tmp/claude-*) exit 0 ;;
esac
# Commands whose rtk stand-in behaves differently: `rtk read` takes one file (tail -1, cat a b
# exit 127), rtk find rejects -newer/-perm/-exec, rtk grep is not rg, rtk diff exits 0 on a diff.
grep -qE '(^|&&)[[:space:]]*(tail|find|rg|diff)([[:space:]]|$)' <<<"$CMD" && exit 0
awk -v RS='&&' '$1 == "cat" || $1 == "head" { n = 0; for (i = 2; i <= NF; i++) if ($i !~ /^-/ && $(i-1) != "-n") n++; if (n > 1) exit 1 }' <<<"$CMD" || exit 0

# Delegate all rewrite logic to the Rust binary.
# rtk rewrite exits 1 when there's no rewrite — hook passes through silently.
REWRITTEN=$("$RTK" rewrite "$CMD" 2>/dev/null) || exit 0
REWRITTEN=$(sed -E "s#(^|&&[[:space:]]*)rtk #\\1$(printf %q "$RTK") #g" <<<"$REWRITTEN")

# No change — nothing to do.
if [ "$CMD" = "$REWRITTEN" ]; then
  exit 0
fi

ORIGINAL_INPUT=$(echo "$INPUT" | jq -c '.tool_input')
UPDATED_INPUT=$(echo "$ORIGINAL_INPUT" | jq --arg cmd "$REWRITTEN" '.command = $cmd')

jq -n \
  --argjson updated "$UPDATED_INPUT" \
  '{
    "hookSpecificOutput": {
      "hookEventName": "PreToolUse",
      "permissionDecision": "allow",
      "permissionDecisionReason": "RTK auto-rewrite",
      "updatedInput": $updated
    }
  }'
