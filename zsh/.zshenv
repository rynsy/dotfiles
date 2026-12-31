export ZDOTDIR=~/.config/zsh

# Claude Code's shells: pass an unmatched glob (`[0]`, `?` in a URL) through literally
# instead of failing with "no matches found". Interactive shells keep the default.
[[ -n $CLAUDECODE ]] && setopt no_nomatch

# Answer ssh password prompts from the login keyring (service 'ssh-servers',
# key host=<hostname>). Falls back to a normal terminal prompt for anything not
# stored, so key-based hosts and passphrases are unaffected. Helper: ~/.ssh/keyring-askpass
# Only where the helper exists: with REQUIRE=force and no helper, every ssh prompt fails.
if [ -x "$HOME/.ssh/keyring-askpass" ]; then
  export SSH_ASKPASS="$HOME/.ssh/keyring-askpass"
  export SSH_ASKPASS_REQUIRE=force
fi

export PATH="$HOME/.opencode/bin:$PATH"

# Non-interactive shells (ssh host 'cmd', scripts) read only this file. Append, so a
# machine's own wrappers earlier on PATH keep priority (the laptop's omarchy grok shim).
for d in "$HOME/.local/bin" "$HOME/.grok/bin"; do
  [[ -d $d && ":$PATH:" != *":$d:"* ]] && PATH="$PATH:$d"
done
unset d
export PATH
