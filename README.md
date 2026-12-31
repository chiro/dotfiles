# dotfiles

Personal Linux desktop and development configuration.

## Prerequisites

The installer supports Arch Linux (`pacman`) and Debian-family systems
(`apt-get`). It expects Bash, Git, `sudo`, and a working network connection.

The installer downloads the asdf v0.20.3 Linux binary to `~/.asdf/asdf` and
verifies its SHA-256 checksum before replacing a different version. It keeps
a numbered backup of the previous binary and regenerates the shims.

For Ruby, ghq, peco, uv, and Node.js, the installer respects existing
`~/.tool-versions` entries. If a default is missing, it reuses an installed
release or installs the latest stable release and sets it with `asdf set -u`.
New peco installs use 0.5.11 because the plugin expects the older archive names.

If the GitHub CLI (`gh`) is missing, the installer uses the `github-cli` package
on Arch Linux. On Debian-family systems it adds GitHub's apt repository after
verifying the signing key's SHA-256 checksum. The system package manager
handles later updates. Run `gh auth login` once to sign in.

Desktop programs referenced by the configuration are not installed automatically yet:
Alacritty, fcitx5, brightnessctl, and the Ricty Diminished font must already be
available.

The Emacs configuration requires Emacs 29 or later for built-in `use-package`
and `setopt`.

The Wayland session runs the [seki](https://github.com/chiro/seki) window
manager on river 0.4.5 or later. If Nix with flakes is available and
`~/.local/share/seki-delivery` is missing, the installer builds seki's
`config-delivery` output there. river, Waybar, swaybg, swayidle, swaylock,
wmenu, and `xkbcli` must already be available.

## Install

```shell
./install.sh
```

The installer leaves correct links in place. It moves conflicting files,
directories (including a real `~/.emacs.d`), and broken or incorrect symlinks
to a private backup directory before creating new links. When backing up a
symlink, it leaves the file or directory it points to untouched.

The first conflict creates a directory under
`${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/backups/`. Each run uses a
separate directory and prints the backup paths. For example, a previous
`~/.config/tmux/tmux.conf` is saved as `install.XXXXXX/.config/tmux/tmux.conf`.
To restore it, remove the new symlink and move the saved file back to its
original path.

The `dot.` prefix represents a leading dot in the installed name. For example,
`~/.bashrc` points to `dot.bashrc`. Keeping user settings in `dot.claude/`
prevents Claude Code from loading them as project settings in this checkout.
The root `CLAUDE.md` still provides project guidance.

When upgrading an older checkout, check the old `.emacs.d/` in the repository
for local files such as `custom-file.el`. Git moves only tracked files. Move
any local state you want to keep into `dot.emacs.d/` before starting Emacs.

Git uses `dot.gitignore` as the global excludes file via `~/.gitignore`.
The root `.gitignore` only applies to this checkout.

The script creates these links:

| Repository path | Installed path |
| --- | --- |
| `dot.emacs.d/` | `~/.emacs.d` |
| `dot.bashrc`, `dot.bash_aliases` | `~/.bashrc`, `~/.bash_aliases` |
| `dot.gitconfig`, `dot.gitignore` | `~/.gitconfig`, `~/.gitignore` |
| `dot.gemrc` | `~/.gemrc` |
| `dot.tmux.conf` | `~/.config/tmux/tmux.conf` |
| `river/init` | `~/.config/river/init` |
| `seki/Main.hs`, `seki/seki-user.cabal` | `~/.config/seki/` |
| `waybar/config.jsonc`, `waybar/seki.py`, `waybar/style.css` | `~/.config/waybar/` |
| `dot.claude/` shared settings and agents | `~/.claude/` |
| `dot.claude/rules/pstack-models.md` | `~/.claude/rules/pstack-models.md` |
| `dot.codex/rules/` | `~/.codex/rules` |
| `dot.agents/skills/simplify/` | `~/.agents/skills/simplify` |
| `alacritty.toml` | `~/.config/alacritty/alacritty.toml` |
| `herdr.config.toml` | `~/.config/herdr/config.toml` |

seki creates `~/.config/seki/cabal.project` on its first `seki --check`,
because that file names machine-specific Nix store paths. The installer
compiles `~/.config/seki/keymap.xkb` with `xkbcli` when it is missing. After
you edit the seki configuration, run `seki --recompile` or press Mod-q.

The installer links only the pstack model preferences in `~/.claude/rules/`.
Codex rules use a directory symlink because Codex skips symlinked rule files.
Restart Codex after installation to load the rules.

[Codex user skills](https://developers.openai.com/codex/skills/) live in
`~/.agents/skills/`. The installer links `simplify` there and downloads
`sanitize-artifacts` from a pinned commit. It verifies both files before installation.
Claude Code shares the same copy through `~/.claude/skills/sanitize-artifacts`.

On upgrade, the installer backs up old `simplify` links pointing into this
checkout and matching copies of `sanitize-artifacts` under `~/.codex/skills/`.
It leaves customized legacy copies in place. If a skill appears twice, check
that directory for a local version.

The `simplify` skill reviews code for unnecessary complexity and applies focused
simplifications. Invoke it with, for example, `$simplify this change` or
`$simplify src/example/`.

Generated Emacs state, including undo history and recent files, is stored under
`$XDG_CACHE_HOME/emacs` (or `~/.cache/emacs`) rather than inside the repository.
See [docs/improvements.md](docs/improvements.md) for remaining cleanup work.

## Optional SKK input on Arch Linux

seki starts Fcitx 5 automatically. To add SKK to an existing
Fcitx 5 session, install the packages, restart Fcitx 5, and open its settings.

```shell
sudo pacman -S --needed fcitx5-skk fcitx5-configtool
fcitx5 -rd
fcitx5-configtool
```

In the **Input Method** tab, clear **Only Show Current Language** if SKK is
missing. Search for **SKK**, add it to the current group alongside your
keyboard and Mozc (if installed), and click **Apply**.

Pacman installs the standard dictionary (`SKK-JISYO.L`) through `skk-jisyo`.
DDSKK in Emacs also uses `/usr/share/skk/SKK-JISYO.L` when it is readable, and
otherwise falls back to the dictionary bundled with Emacs.

By default, Fcitx 5 stores learned entries in
`~/.local/share/fcitx5/skk/user.dict`, separate from the `~/.skk-jisyo`
dictionary used by DDSKK in Emacs.
