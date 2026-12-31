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
| `antigravity` | `~/.gemini/config/hooks.json`, `~/.gemini/config/hooks/` | Antigravity lifecycle hooks (tmux status/title, session-start, guard, commit gate, stop-dirty, study heartbeats) |
| `grok` | `~/.grok/hooks/guard.sh` (stowed), `~/.grok/hooks/guard.json` (copied by install.sh: Grok's sandbox refuses a symlinked hook config) | Grok guard adapter (every tool, fail-closed) |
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

## Agent guard on every lane

`claude/.claude/hooks/guard.sh` holds the rules an agent may not break: merge authority,
no `kubectl` writes, nothing sent to other people's repos, no client-hub or diary paths, no
edits in `~/code/<repo>`. Its header lists them and `guard-selftest` tests them. There is one
copy of the rules, and each CLI reaches it its own way:

| Lane | How guard.sh runs | Unattended runs |
|---|---|---|
| Claude Code | `PreToolUse` hook in `claude/.claude/settings.json` | `claude -p --permission-mode auto`, never `--dangerously-skip-permissions` |
| Antigravity (`agy`) | `antigravity/.gemini/config/hooks/guard.sh`, a `PreToolUse` adapter on every tool (`hooks.json`, hook `guard`) | `agy -p --mode plan` for review; never `--dangerously-skip-permissions` |
| Grok CLI / Grok Build | `grok/.grok/hooks/guard.sh`, a fail-closed `PreToolUse` adapter on every tool (`guard.json`). The Claude settings hook still loads as a second check. | `grok-unattended` only (below) |

Limits to know:

- Antigravity runs a user hook **fail-open**: if the hook crashes or times out, the
  tool call goes ahead. The Grok adapter sets `failClosed`, so a crash or timeout denies.
- The Claude settings hook Grok also loads stays fail-open. The native adapter is the
  fail-closed path; both call the same `guard.sh`.
- The Antigravity adapter finds file arguments by name (`path`, `file`, `dir`, `uri`, `target`).
  A tool that names a path some other way is not checked.
- In testing, `agy -p` wrote a file outside the workspace with no approval and no hook
  involved. Treat print mode as approving everything: the guard hook is the only check there.
- GitHub MCP rules cover Claude Code's plugin names and Grok's `github__*` names.
- A daemon-route file call is checked against `resolvedPath` when Grok sends it. A truncated
  tool input is denied, because a cut path cannot be checked.
- Grok Build's `Execute` tool can write through `host.write` without a separate file-tool
  call. That path is not covered.

Every block by `guard.sh`, the commit gate or `stop-dirty.sh` appends one JSON line to
`${XDG_STATE_HOME:-~/.local/state}/agent-guard/denies.jsonl`: `at` (UTC), `rule`, `lane`, `tool`, `cwd`.
It never holds the command, a file path or the reason. Count with `jq -r .rule denies.jsonl | sort | uniq -c`.

**Grok, unattended.** `shell/.local/bin/grok-unattended "<prompt>"` runs Grok headless in plan
mode inside its `read-only` sandbox. That is the default, for research. Plan mode refuses
edits, but it still runs a shell command that an allow rule covers, and Grok loads the allow
rules from `~/.claude/settings*.json`; the sandbox is what keeps those commands from writing
outside `~/.grok` and temp dirs. `GROK_WRITE=1 grok-unattended "<prompt>"` runs auto mode with
no sandbox, for implementation work. It starts only if the Grok adapter is installed,
`grok inspect` shows guard.sh loaded as a `PreToolUse` hook, and the installed guard.sh
knows Grok's tool names. `--always-approve`,
`--permission-mode` and `--sandbox` are refused, so a caller can't widen the mode. Scripts,
timers and launchers call the wrapper, never `grok -p`. In a headless run Grok loads your own
hooks without asking for folder trust, so the guard applies in any folder.

**Antigravity `gh` permission.** `~/.gemini/antigravity-cli/settings.json` is not in this repo
(the CLI rewrites it). Its `permissions.allow` should hold read-only `gh` prefixes instead of
`command(gh)`, so an interactive session asks before a merge or a comment even if the hook
fails:

```bash
f=~/.gemini/antigravity-cli/settings.json && cp "$f" "$f.bak" && \
jq '.permissions.allow = ((.permissions.allow - ["command(gh)"]) + ["command(gh pr view)","command(gh pr list)","command(gh pr diff)","command(gh pr checks)","command(gh issue view)","command(gh issue list)","command(gh run view)","command(gh run list)","command(gh repo view)","command(gh project item-list)"] | unique)' "$f.bak" > "$f" && \
jq .permissions.allow "$f"
```

Self-tests: `claude/.claude/hooks/guard-selftest` (rules, including Grok's tool names),
`claude/.claude/hooks/hooks-selftest` (wrapper), `antigravity/.gemini/config/hooks/hooks-selftest`
(Antigravity adapter), `grok/.grok/hooks/hooks-selftest` (Grok adapter).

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
