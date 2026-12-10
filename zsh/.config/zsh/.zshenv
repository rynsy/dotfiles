# Read instead of ~/.zshenv when ZDOTDIR is already exported (as in shells Claude Code starts
# from a terminal session). Same rule as ~/.zshenv: agent shells pass unmatched globs through.
[[ -n $CLAUDECODE ]] && setopt no_nomatch
