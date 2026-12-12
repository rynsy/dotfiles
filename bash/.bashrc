# If not running interactively, don't do anything
case $- in
    *i*) ;;
      *) return ;;
esac

# History settings
shopt -s histappend
HISTSIZE=50000
HISTFILESIZE=100000
HISTCONTROL=ignoreboth

# Bash completion
if [[ -z "${BASH_COMPLETION_VERSINFO+set}" && -f /usr/share/bash-completion/bash_completion ]]; then
  . /usr/share/bash-completion/bash_completion
fi

# Source shared config (single source of truth; also used by zsh)
_shell_config="$HOME/.config/shell/config.d"
[[ -f "$_shell_config/env"   ]] && . "$_shell_config/env"
[[ -f "$_shell_config/path"  ]] && . "$_shell_config/path"
[[ -f "$_shell_config/alias" ]] && . "$_shell_config/alias"
case "$(uname -s)" in
  Linux)  for f in env.linux path.linux alias.linux; do [[ -f "$_shell_config/$f" ]] && . "$_shell_config/$f"; done ;;
  Darwin) for f in env.darwin path.darwin alias.darwin; do [[ -f "$_shell_config/$f" ]] && . "$_shell_config/$f"; done ;;
esac
[[ -f "$_shell_config/secrets" ]] && . "$_shell_config/secrets"
[[ -f "$_shell_config/local" ]] && . "$_shell_config/local"   # per-machine, untracked
unset _shell_config

# Shell integrations
command -v fzf &>/dev/null && eval "$(fzf --bash)"
command -v zoxide &>/dev/null && eval "$(zoxide init --cmd cd bash)"
command -v starship &>/dev/null && eval "$(starship init bash)"


# Added by Antigravity CLI installer
export PATH="/home/ryan/.local/bin:$PATH"
