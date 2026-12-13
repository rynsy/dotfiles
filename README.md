# dotfiles

GNU Stow-managed dotfiles for Arch Linux (Hyprland/omarchy), macOS, and Windows. Cross-platform provisioning with a single source of truth.

## Quick Start

### Arch Linux (full)

```bash
git clone git@github.com:rynsy/dotfiles.git ~/dotfiles
cd ~/dotfiles
./install.sh
```

### Arch Linux (minimal)

Installs only core packages (stow, zsh, fzf, zoxide, tmux, neovim, git) -- no GUI tools:

```bash
./install.sh --minimal
```

### macOS

Auto-installs Homebrew if missing, then installs packages via brew:

```bash
git clone git@github.com:rynsy/dotfiles.git ~/dotfiles
cd ~/dotfiles
./install.sh
```

Minimal mode works the same: `./install.sh --minimal`

### Windows

Requires Developer Mode for symlinks (Settings > Update & Security > For developers):

```powershell
git clone git@github.com:rynsy/dotfiles.git $HOME\dotfiles
cd $HOME\dotfiles
.\install.ps1
```

Installs packages via winget and creates config symlinks manually (no Stow on Windows).

## Packages

| Package | Target | Contents |
|---------|--------|----------|
| `nvim` | `~/.config/nvim/` | LazyVim config, keymaps, plugins, transparency |
| `zsh` | `~/.zshenv`, `~/.config/zsh/` | zinit, p10k prompt, zsh-specific config |
| `bash` | `~/.bashrc`, `~/.bash_profile` | Bash config sourcing shared shell config |
| `shell` | `~/.config/shell/` | Shared config: aliases, env, path, secrets (used by zsh and bash) |
| `powershell` | `~/.config/powershell/` | Cross-platform PowerShell profile with equivalent aliases |
| `claude` | `~/.claude/`, `~/.config/systemd/user/study-flush.*` | Claude Code settings, hooks, study-time tracking |
| `antigravity` | `~/.gemini/config/hooks.json`, `~/.gemini/config/hooks/` | Antigravity lifecycle hooks (tmux status/title, session-start, commit gate, stop-dirty, study heartbeats) |
| `tmux` | `~/.config/tmux/` | tmux.conf, sessionizer script, catppuccin theme |
| `git` | `~/.gitconfig` | User, aliases, credential helpers |
| `ssh` | `~/.ssh/config` | Dev host config |
| `ghostty` | `~/.config/ghostty/` | Primary terminal config with platform includes |
| `alacritty` | `~/.config/alacritty/` | Fallback terminal config with platform includes |

All packages are stowed on all platforms. Configs self-filter via platform-specific includes (e.g., `linux.conf`/`macos.conf` silently skipped if missing).

## Post-Install

1. **Decrypt secrets:**
   ```bash
   cd ~/dotfiles/shell/.config/shell/config.d
   ansible-vault decrypt secrets.encrypted --output secrets
   ```
2. **Install TPM plugins:** `~/.tmux/plugins/tpm/bin/install_plugins`
3. **Launch nvim** to install plugins (first run may take a moment)
4. **Open a new zsh shell** to install zinit plugins and p10k prompt

## Stow Commands

```bash
cd ~/dotfiles
stow --no-folding <package>    # create symlinks
stow -D <package>              # remove symlinks
stow -R <package>              # restow (remove + create)
```

`--no-folding` is required -- it creates per-file symlinks so omarchy's `theme.lua` and `omarchy-theme-hotreload.lua` coexist alongside stow-managed nvim files.

## Agent session archive

`claude/.claude/hooks/agent-sessions-archive` copies `~/.claude/projects/` to
`/mnt/staging/agent-sessions/<host>/` on unit1 once a day (over SSH from other hosts, locally on
unit1). It never deletes at the destination, so transcripts stay there after Claude Code's own
cleanup removes them here.

Folders that must not be archived go in `~/.config/agent-sessions/exclude` (rsync patterns, one per
line; not in this repo). The file must exist, even if empty: without it nothing is copied.

```bash
systemctl --user daemon-reload && \
systemctl --user enable --now agent-sessions-archive.timer
```

## Structure

Shared shell config lives in `shell/.config/shell/config.d/` and is sourced by both zsh and bash. Platform-specific overrides (e.g., `alias.linux`, `path.darwin`) are loaded conditionally via `uname`. App configs (Ghostty, Alacritty) use the same platform-include pattern: a base config imports platform-specific files that are silently skipped if missing.

`install.sh` handles both Arch Linux (pacman) and macOS (Homebrew). `install.ps1` is a standalone Windows script using winget. The two scripts are independent by design.

## Study-time tracking

Rough study time per day for the lifelog warehouse. In a Claude Code or Antigravity session that
uses the `socratic-tutor` skill, each message you send appends one line to
`~/.local/state/study/heartbeats.jsonl`: UTC timestamp, session id, host. No message text and no
topic.

Folders that must never be tracked are listed, one name per line, in `~/.config/study/skip-dirs`
(not in this repo). A session whose path (or any Antigravity `workspacePaths` entry) contains one
of them records nothing. The file must exist, even if empty: without it the hook records nothing at
all, so a new host stays off until you create it.

| Piece | Where |
|---|---|
| Claude Code hook (`UserPromptSubmit`, `PostToolUse` on `Skill`) | `claude/.claude/hooks/study-heartbeat.sh` |
| Antigravity adapter (`PreInvocation`, `PostToolUse` on `read_file\|view_file`) | `antigravity/.gemini/config/hooks/study-heartbeat.sh` |
| Posts unsent lines to `lifelog.home.rynsy.com` (kind `study_heartbeat`) | `claude/.claude/hooks/study-flush` |
| Runs the flush every 15 minutes | `claude/.config/systemd/user/study-flush.{service,timer}` |
| Self-tests against temp dirs and local listeners | `claude/.claude/hooks/study-selftest`, `antigravity/.gemini/config/hooks/hooks-selftest` |

State, all in `~/.local/state/study/`: `heartbeats.jsonl` (append-only), `sent` (how many of its
lines are posted), `sessions/<id>` (an empty file per tutor session), `paused`.

Session boundaries (both Claude Code and Antigravity): a tutor session stops counting after 30 idle
minutes (`STUDY_IDLE_MINUTES`) or immediately on `/study-done`, and restarts on `/socratic-tutor`
or a fresh skill load. When resuming an older tutor conversation after >30 minutes idle, start the
resumed turn with `/socratic-tutor` to resume counting.

Antigravity skill path note: do not symlink `~/.gemini/config/skills/socratic-tutor` into
`~/.agents/skills/` (which `npx skills add -g` does by default). Antigravity's built-in protection
boundary denies `read_file` on resolved paths under `~/.agents/`, which prevents both natural-language
skill loading and `PostToolUse` tracking. Keep a real directory at
`~/.gemini/config/skills/socratic-tutor/` or symlink it to `~/.claude/skills/socratic-tutor`.

```bash
# first time on a machine: link the new files, then turn the timer on
~/dotfiles/sync.sh && \
systemctl --user daemon-reload && \
systemctl --user enable --now study-flush.timer

# pause tracking (nothing is recorded while the file exists), and resume
touch ~/.local/state/study/paused
rm ~/.local/state/study/paused

# stop sending (lines keep queueing and go out when the timer is back)
systemctl --user disable --now study-flush.timer

# send now, and see what the timer did
~/.claude/hooks/study-flush
journalctl --user -u study-flush -n 20
```

Off the LAN and Tailscale the POST fails and the lines stay queued; the endpoint upserts by id, so
a repeat is harmless. The 5-minute rule (a slot with a message counts as 5 minutes) lives in
lifelog's dbt (`silver.study_block`, `gold.study_daily`), not here. A session resumed with
`--fork-session` gets a new id and is not counted until the skill loads again.

## What's Excluded

- **omarchy-managed nvim files**: `theme.lua`, `omarchy-theme-hotreload.lua` (symlinks managed by omarchy)
- **TPM plugins**: `~/.config/tmux/plugins/`, `~/.tmux/plugins/` (installed at runtime by TPM)
- **Generated files**: `lazy-lock.json`, `.zcompdump`, `.zcompcache/`
- **Secrets/tokens**: SSH keys, `~/.config/gh/hosts.yml`, `~/.claude/.credentials.json`
- **Claude runtime data**: history, cache, projects, session data

## Archive

The `archive/manjaro-i3-sway` branch preserves old configs: i3, sway, vim, manjaro, autorandr, bluetuith, alacritty, waybar, lazygit, and backup scripts.
