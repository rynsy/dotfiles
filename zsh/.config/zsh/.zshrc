
# Enable Powerlevel10k instant prompt. Should stay close to the top of ~/.config/zsh/.zshrc.
# Initialization code that may require console input (password prompts, [y/n]
# confirmations, etc.) must go above this block; everything else may go below.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

ZINIT_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}/zinit/zinit.git"

if [ ! -d "$ZINIT_HOME" ]; then
  mkdir -p "$(dirname $ZINIT_HOME)"
  git clone https://github.com/zdharma-continuum/zinit.git "$ZINIT_HOME"
fi


source "${ZINIT_HOME}/zinit.zsh"

# Powerlevel10k
zinit ice depth=1; zinit light romkatv/powerlevel10k

# Plugins:
zinit light zsh-users/zsh-syntax-highlighting
zinit light zsh-users/zsh-completions
zinit light zsh-users/zsh-autosuggestions
zinit light Aloxaf/fzf-tab

# Snippets
zinit snippet OMZP::git
zinit snippet OMZP::sudo
zinit snippet OMZP::archlinux
zinit snippet OMZP::aws
zinit snippet OMZP::docker-compose
zinit snippet OMZP::kubectl
zinit snippet OMZP::kubectx
zinit snippet OMZP::command-not-found

# Load completions
# Full compinit (security scan + rebuild) at most once a day; otherwise trust the cached dump (-C).
autoload -Uz compinit
if [[ -n ${ZDOTDIR:-$HOME}/.zcompdump(#qN.mh+24) ]]; then compinit; else compinit -C; fi

zinit cdreplay -q

# To customize prompt, run 'p10k configure' or edit ~/.config/zsh/.p10k.zsh
[[ ! -f ${ZDOTDIR:-$HOME}/.p10k.zsh ]] || source ${ZDOTDIR:-$HOME}/.p10k.zsh

# Vi mode (zsh already infers it from EDITOR=nvim; explicit so it's not an accident).
# Esc = normal mode; KEYTIMEOUT=1 (10ms) so a lone Esc takes effect at once.
bindkey -v
KEYTIMEOUT=1
# PgUp = normal mode, PgDn = back to insert. Unbound, their escape codes were
# read as Esc + keys, and the trailing `~` swap-cased the line.
bindkey -M viins '\e[5~' vi-cmd-mode
bindkey -M viins '\e[6~' undefined-key
bindkey -M vicmd '\e[5~' undefined-key
bindkey -M vicmd '\e[6~' vi-insert
# `v` in normal mode opens the command line in nvim (replaces zsh's visual mode)
autoload -Uz edit-command-line
zle -N edit-command-line
bindkey -M vicmd v edit-command-line

# Keybindings — history search
bindkey '\e[A' history-search-backward
bindkey '\e[B' history-search-forward

# Keybindings — Home/End (multiple sequences for xterm, application mode, linux console)
bindkey '\e[H'  beginning-of-line
bindkey '\eOH'  beginning-of-line
bindkey '\e[1~' beginning-of-line
bindkey '\e[F'  end-of-line
bindkey '\eOF'  end-of-line
bindkey '\e[4~' end-of-line

# Keybindings — Delete/Insert
bindkey '\e[3~' delete-char
bindkey '\e[2~' overwrite-mode

# Keybindings — Ctrl+Left/Right for word navigation
bindkey '\e[1;5C' forward-word
bindkey '\e[1;5D' backward-word
bindkey '\e[5C'   forward-word
bindkey '\e[5D'   backward-word
bindkey '\eOc'    forward-word
bindkey '\eOd'    backward-word

# History
HISTSIZE=50000
HISTFILE=~/.local/state/zsh_history
SAVEHIST=$HISTSIZE
HISTDUP=erase
setopt appendhistory
setopt sharehistory
setopt hist_ignore_space
setopt hist_ignore_all_dups
setopt hist_save_no_dups
setopt hist_ignore_dups
setopt hist_find_no_dups


# Completion styling
zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}'
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
zstyle ':completion:*' menu no
zstyle ':fzf-tab:complete:cd:*' fzf-preview 'ls --color $realpath'
zstyle ':fzf-tab:complete:__zoxide_z:*' fzf-preview 'ls --color $realpath'

# Source shared shell config (shared with bash)
_shell_config="$HOME/.config/shell/config.d"
for f in env path alias; do
  [[ -f "$_shell_config/$f" ]] && source "$_shell_config/$f"
done
case "$(uname -s)" in
  Linux)  for f in env.linux path.linux alias.linux; do [[ -f "$_shell_config/$f" ]] && source "$_shell_config/$f"; done ;;
  Darwin) for f in env.darwin path.darwin alias.darwin; do [[ -f "$_shell_config/$f" ]] && source "$_shell_config/$f"; done ;;
esac
[[ -f "$_shell_config/secrets" ]] && source "$_shell_config/secrets"
[[ -f "$_shell_config/local" ]] && source "$_shell_config/local"   # per-machine, untracked
unset _shell_config

# Shell integrations
eval "$(fzf --zsh)"
eval "$(zoxide init --cmd cd zsh)"

# opencode: PATH is set in ~/.zshenv ($HOME-relative)
