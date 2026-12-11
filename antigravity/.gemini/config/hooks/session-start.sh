#!/usr/bin/env bash
# SessionStart: inject ~/journal/scripts/session-start output when a top-level
# Antigravity session opens in the journal vault. Never runs scripts from other repos.
set -uo pipefail

input=$(cat)
IFS=$'\x1f' read -r cid root_cid cwd < <(
  jq -r '[.conversationId // "", .rootConversationId // "", .cwd // ""] | join("\u001f")' \
    <<<"$input" 2>/dev/null || printf '\x1f\x1f'
)

if [ -n "$root_cid" ] && [ "$cid" != "$root_cid" ]; then
  printf '{}\n'
  exit 0
fi

[ -n "$cwd" ] && [ -d "$cwd" ] || { printf '{}\n'; exit 0; }
real_cwd=$(readlink -f "$cwd" 2>/dev/null || true)

matched=0
for vault in "$HOME/journal" "$HOME/Documents/journal"; do
  [ -d "$vault" ] || continue
  if [ "$real_cwd" = "$(readlink -f "$vault" 2>/dev/null || true)" ]; then
    matched=1
    break
  fi
done

if [ "$matched" = 1 ] && [ -x "$cwd/scripts/session-start" ]; then
  out=$("$cwd/scripts/session-start" 2>/dev/null || true)
  if [ -n "$out" ]; then
    jq -nc --arg m "$out" '{injectSteps: [{systemMessage: {systemMessage: $m}}]}'
    exit 0
  fi
fi

printf '{}\n'
