# Working on these dotfiles

This repository manages a personal Linux desktop. Many files in `$HOME` are
symlinks into this checkout, so edits can affect running applications.
Check `git status --short` and inspect the relevant links before editing.
The installation table in [README.md](README.md) maps sources to destinations.

## Installation and links

- Run `./install.sh` for machine setup. It uses pacman on Arch Linux or
  apt-get on Debian-based systems, bootstraps asdf and development tools
  (Ruby, ghq, peco, uv and Node.js), installs missing font symbols and creates
  links. It can invoke sudo, download files and replace existing paths.
- For routine validation, test the affected installer block with a temporary
  `HOME` and unset or redirect `XDG_STATE_HOME` to keep backups there. A
  temporary home alone does not isolate package installs. Check a fresh
  install, an existing destination and a second run.
- Add home-relative links to the explicit `dot.*` list in `install.sh`.
  For example, `dot.bashrc` maps to `~/.bashrc`. For other layouts, call
  `link_config` with an absolute source and a destination relative to `$HOME`.
  It backs up conflicting paths. Preserve unrelated files and update the
  README link table. Files covered by a directory link need no separate entry.
- Keep credentials, personal dictionaries, editor history and generated
  machine-specific files out of Git. Review untracked files before staging.

## Where to make changes

- Wayland uses river, seki and Waybar. `river/init` sets the session environment
  and launches seki. `seki/Main.hs` selects `dailyConfig` in
  `seki/PortedConfig.hs`. Waybar reads seki state through `waybar/seki.py`.
- The X11 setup uses `dot.xprofile`, `dot.xmonad/xmonad.hs`, `polybar.config.ini`
  and `polybar.launch.sh`. See [dot.xmonad/CLAUDE.md](dot.xmonad/CLAUDE.md) for
  XMonad details. Keep changes specific to the requested desktop session.
- Emacs 29+ uses built-in `use-package` with MELPA. `dot.emacs.d/init.el` loads
  `dot.emacs.d/inits/` in filename order via `init-loader`. Follow the numeric
  prefixes for new modules (00–09 core, 10–19 navigation and completion,
  20–39 languages and modes, 40 LSP, 90+ UI and utilities).
- Shell settings live in `dot.bashrc` and `dot.bash_aliases`. Other entry points are
  `alacritty.toml`, `dot.tmux.conf`, `dot.gitconfig` and `dot.gitignore` (global Git excludes).

## Agent configuration

- Keep shared repository instructions here. The root `CLAUDE.md` imports
  this file. The separate `dot.claude/CLAUDE.md` is installed as user-wide
  guidance. Keep project-specific instructions out of it.
- `dot.claude/settings.json`, selected agents and `dot.claude/rules/pstack-models.md`
  also apply across projects. Check for changes written by Claude Code.
  Keep local Claude Code overrides in the ignored `.claude/` directory.
- User skills live in `~/.agents/skills/`. Link individual skills from
  `dot.agents/skills/` to preserve other installed skills. Keep the upstream
  `sanitize-artifacts` commit and checksums in `install.sh` in sync.
- `dot.codex/rules/` is linked as a directory. Keep command approvals narrow.
  A prefix also matches later arguments. Include `justification`, `match` and
  `not_match` examples for new rules. Check at least one nearby command that
  should remain outside the approval.

## Validation and commits

Run checks relevant to the change from the repository root.
GitHub Actions runs those in `.github/workflows/check.yml` on pushes to `main`
and pull requests. Codex rules and the desktop configuration need local checks.

- Installer and shell scripts — `bash -n install.sh`, `shellcheck install.sh`
  and `sh -n river/init`. Use the script's own shell for syntax checks.
- Installer links and backups — `python3 -B -m unittest discover -s tests -p 'test_*.py'`.
  The tests run all of `install.sh` in a temporary home with external commands
  stubbed. Extend them when changing what the installer links or replaces.
- Waybar helper — `python3 -B -m unittest discover -s waybar -p 'test_*.py'`.
- Claude Code — `python3 -m json.tool dot.claude/settings.json >/dev/null`.
  Waybar uses JSONC, which permits comments.
- Codex rules — use `codex execpolicy check` to inspect the decision without
  running the command. For example, only the first call should match an
  allow rule for the local QEMU connection.

  ```sh
  codex execpolicy check -r dot.codex/rules/default.rules -- virsh --readonly -c qemu:///system list --all
  codex execpolicy check -r dot.codex/rules/default.rules -- virsh -c qemu:///system list --all
  ```

- Preserve unrelated changes. When committing, stage only the intended
  paths or hunks, inspect `git diff --cached` and run `git diff --cached --check`.
  Keep one logical change per commit. For permission reviews, separate
  changes by command.
