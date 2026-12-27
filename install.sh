#!/bin/bash

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "$0")" && pwd)"

if command -v pacman >/dev/null 2>&1; then
    PACKAGE_MANAGER="pacman"
elif command -v apt-get >/dev/null 2>&1; then
    PACKAGE_MANAGER="apt"
else
    echo "Unsupported distribution: pacman or apt-get is required." >&2
    exit 1
fi

install_packages() {
    case "${PACKAGE_MANAGER}" in
        pacman)
            sudo pacman -S --needed --noconfirm "$@"
            ;;
        apt)
            sudo apt-get install -y "$@"
            ;;
    esac
}

if [[ ! -d "${HOME}"/.asdf ]]; then
    echo "asdf not found. Installing..."
    git clone https://github.com/asdf-vm/asdf.git "${HOME}"/.asdf --branch v0.13.1
    echo "asdf is installed."
fi

if [[ ! -f "${HOME}"/.asdf/shims/ruby ]]; then
    echo "ruby not found. Installing..."
    case "${PACKAGE_MANAGER}" in
        pacman)
            install_packages base-devel rust openssl libyaml readline zlib gmp ncurses \
                libffi gdbm libdb
            ;;
        apt)
            install_packages autoconf patch build-essential rustc libssl-dev \
                libyaml-dev libreadline-dev zlib1g-dev libgmp-dev libncurses-dev \
                libffi-dev libgdbm-dev libdb-dev uuid-dev
            ;;
    esac
    asdf plugin add ruby
    asdf install ruby latest
fi

if [[ ! -f "${HOME}"/.asdf/shims/ghq ]]; then
    echo "ghq not found. Installing..."
    asdf plugin add ghq
    asdf install ghq latest
    asdf global ghq latest
fi

if [[ ! -f "${HOME}"/.asdf/shims/peco ]]; then
    echo "peco not found. Installing..."
    asdf plugin add peco
    asdf install peco latest
    asdf global peco latest
fi

if [[ ! -f "${HOME}"/.asdf/shims/uv ]]; then
    echo "uv not found. Installing..."
    asdf plugin add uv
    asdf install uv latest
    asdf global uv latest
fi

if [[ ! -f "${HOME}"/.asdf/shims/node ]]; then
    echo "nodejs not found. Installing..."
    asdf plugin add nodejs
    asdf install nodejs latest
    asdf global nodejs latest
fi

# Create symlinks
if [[ ! -d "${HOME}"/.emacs.d ]]; then
    ln -sf "${DOTFILES_DIR}"/.emacs.d "${HOME}"/.emacs.d
fi

# bash
ln -sf "${DOTFILES_DIR}"/.bash_aliases "${HOME}"/.bash_aliases
ln -sf "${DOTFILES_DIR}"/.bashrc "${HOME}"/.bashrc

# git
ln -sf "${DOTFILES_DIR}"/.gitconfig "${HOME}"/.gitconfig
ln -sf "${DOTFILES_DIR}"/.gitignore "${HOME}"/.gitignore

ln -sf "${DOTFILES_DIR}"/.gemrc "${HOME}"/.gemrc

# tmux
mkdir -p "${HOME}"/.config/tmux
ln -sf "${DOTFILES_DIR}"/.tmux.conf "${HOME}"/.config/tmux/tmux.conf

# X/XMonad
ln -sf "${DOTFILES_DIR}"/.xprofile "${HOME}"/.xprofile
mkdir -p "${HOME}"/.xmonad
ln -sf "${DOTFILES_DIR}"/.xmonad/xmonad.hs "${HOME}"/.xmonad/xmonad.hs
mkdir -p "${HOME}"/.config/polybar
ln -sf "${DOTFILES_DIR}"/polybar.config.ini "${HOME}"/.config/polybar/config.ini
ln -sf "${DOTFILES_DIR}"/polybar.launch.sh "${HOME}"/.config/polybar/launch.sh

# river/seki
# The Nix result link is also the GC root that keeps the delivery's closure alive.
SEKI_DELIVERY="${HOME}"/.local/share/seki-delivery
if [[ ! -e "${SEKI_DELIVERY}" ]]; then
    if command -v nix >/dev/null 2>&1; then
        echo "seki not found. Building..."
        nix --extra-experimental-features 'nix-command flakes' build \
            github:chiro/seki#config-delivery -o "${SEKI_DELIVERY}"
    else
        echo "nix not found. Skipping the seki build." >&2
    fi
fi
mkdir -p "${HOME}"/.config/river
ln -sf "${DOTFILES_DIR}"/river/init "${HOME}"/.config/river/init
# seki generates cabal.project itself because it names Nix store paths.
mkdir -p "${HOME}"/.config/seki
for file in Main.hs PortedConfig.hs seki-user.cabal; do
    ln -sf "${DOTFILES_DIR}"/seki/"${file}" "${HOME}"/.config/seki/"${file}"
done
if [[ ! -f "${HOME}"/.config/seki/keymap.xkb ]]; then
    xkbcli compile-keymap --rules evdev --model pc105 --layout us --options ctrl:nocaps \
        > "${HOME}"/.config/seki/keymap.xkb
fi
mkdir -p "${HOME}"/.config/waybar
ln -sf "${DOTFILES_DIR}"/waybar/config.jsonc "${HOME}"/.config/waybar/config.jsonc
ln -sf "${DOTFILES_DIR}"/waybar/seki.py "${HOME}"/.config/waybar/seki.py
ln -sf "${DOTFILES_DIR}"/waybar/style.css "${HOME}"/.config/waybar/style.css

# Read all of fc-list's output so SIGPIPE cannot mask a match under pipefail.
if ! fc-list : family 2>/dev/null | grep -F "Symbols Nerd Font Mono" >/dev/null; then
    echo "Symbols Nerd Font Mono not found. Installing..."
    install_packages curl fontconfig
    mkdir -p "${HOME}"/.local/share/fonts/NerdFontsSymbolsOnly
    curl -fsSL \
        https://github.com/ryanoasis/nerd-fonts/releases/latest/download/NerdFontsSymbolsOnly.tar.xz \
        | tar -xJ -C "${HOME}"/.local/share/fonts/NerdFontsSymbolsOnly
    fc-cache -f "${HOME}"/.local/share/fonts/NerdFontsSymbolsOnly
fi

# Claude Code
mkdir -p "${HOME}"/.claude/agents
ln -sf "${DOTFILES_DIR}"/.claude/CLAUDE.md "${HOME}"/.claude/CLAUDE.md
ln -sf "${DOTFILES_DIR}"/.claude/settings.json "${HOME}"/.claude/settings.json
ln -sf "${DOTFILES_DIR}"/.claude/agents/code-searcher.md "${HOME}"/.claude/agents/code-searcher.md

# Claude Code pstack model preferences
mkdir -p "${HOME}"/.claude/rules
PSTACK_SOURCE="${DOTFILES_DIR}/.claude/rules/pstack-models.md"
PSTACK_TARGET="${HOME}/.claude/rules/pstack-models.md"
if [[ -f "${PSTACK_TARGET}" && ! -L "${PSTACK_TARGET}" ]] && ! cmp -s "${PSTACK_SOURCE}" "${PSTACK_TARGET}"; then
    PSTACK_BACKUP="$(mktemp "${HOME}"/.claude/pstack-models.md.backup.XXXXXX)"
    cp "${PSTACK_TARGET}" "${PSTACK_BACKUP}"
    echo "Existing pstack model preferences saved to ${PSTACK_BACKUP}"
fi
ln -sfnT "${PSTACK_SOURCE}" "${PSTACK_TARGET}"

# Codex
mkdir -p "${HOME}"/.codex
# Codex discovers regular rule files inside a symlinked rules directory.
if [[ -d "${HOME}"/.codex/rules && ! -L "${HOME}"/.codex/rules ]]; then
    CODEX_RULES_BACKUP="$(mktemp -d "${HOME}"/.codex/rules.backup.XXXXXX)"
    mv "${HOME}"/.codex/rules "${CODEX_RULES_BACKUP}"/rules
    echo "Existing Codex rules saved to ${CODEX_RULES_BACKUP}/rules"
fi
ln -sfnT "${DOTFILES_DIR}"/codex/rules "${HOME}"/.codex/rules
mkdir -p "${HOME}"/.codex/skills
ln -sfnT "${DOTFILES_DIR}"/codex/skills/simplify "${HOME}"/.codex/skills/simplify

# sanitize-artifacts has no license upstream, so download it instead of vendoring it.
# Pinned to a commit so upstream changes are reviewed before agents load them.
SANITIZE_ARTIFACTS_URL=https://raw.githubusercontent.com/kotek-7/dotfiles/14d1dbf15498e3988bd089e0d06381ae6f6019a1/dot_agents/skills/sanitize-artifacts
if ! command -v curl >/dev/null; then
    install_packages curl
fi
mkdir -p "${HOME}"/.codex/skills/sanitize-artifacts/agents
for file in SKILL.md agents/openai.yaml; do
    curl -fsSL -o "${HOME}"/.codex/skills/sanitize-artifacts/"${file}" "${SANITIZE_ARTIFACTS_URL}"/"${file}"
done
mkdir -p "${HOME}"/.claude/skills
ln -sfnT "${HOME}"/.codex/skills/sanitize-artifacts "${HOME}"/.claude/skills/sanitize-artifacts

# Alacritty
mkdir -p "${HOME}"/.config/alacritty
ln -sf "${DOTFILES_DIR}"/alacritty.toml "${HOME}"/.config/alacritty/alacritty.toml
if [[ ! -d "${HOME}"/.config/alacritty/themes ]]; then
    git clone https://github.com/alacritty/alacritty-theme "${HOME}"/.config/alacritty/themes
fi

# herdr
mkdir -p "${HOME}"/.config/herdr
ln -sf "${DOTFILES_DIR}"/herdr.config.toml "${HOME}"/.config/herdr/config.toml
