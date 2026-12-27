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

ASDF_VERSION=v0.20.3

install_asdf_binary() (
    local arch checksum tmp
    case "$(uname -m)" in
        x86_64)
            arch=amd64
            checksum=25b1521a800d1f6b4428666e17bea39e6f6775823b0713695a884b0589ccab13
            ;;
        aarch64|arm64)
            arch=arm64
            checksum=afb98cf77bdf44742f8b59690b01e60c41111d58176e67eb683c9ed87dcd95ca
            ;;
        i?86)
            arch=386
            checksum=41ed7637bf4baf4016b20f28ef82f46a64d4bf626a61b253c2f812f207950c29
            ;;
        *)
            echo "Unsupported architecture for asdf: $(uname -m)" >&2
            exit 1
            ;;
    esac

    mkdir -p "$HOME/.asdf"
    tmp=$(mktemp -d "$HOME/.asdf/.install.XXXXXX")
    trap 'rm -rf -- "$tmp"' EXIT
    curl -fsSL -o "$tmp/asdf.tar.gz" \
        "https://github.com/asdf-vm/asdf/releases/download/$ASDF_VERSION/asdf-$ASDF_VERSION-linux-$arch.tar.gz"
    echo "$checksum  $tmp/asdf.tar.gz" | sha256sum -c -
    tar -xzf "$tmp/asdf.tar.gz" -C "$tmp" asdf
    mv -T --backup=numbered "$tmp/asdf" "$HOME/.asdf/asdf"
)

if ! command -v curl >/dev/null || ! command -v unzip >/dev/null; then
    install_packages curl unzip
fi

# Local builds may omit the leading v in the version string.
current_asdf=$("$HOME/.asdf/asdf" version 2>/dev/null || true)
current_asdf=${current_asdf%% *}
if [[ ${current_asdf#v} != "${ASDF_VERSION#v}" ]]; then
    install_asdf_binary
fi
export PATH="$HOME/.asdf:${ASDF_DATA_DIR:-$HOME/.asdf}/shims:$PATH"

install_ruby_dependencies() {
    case "${PACKAGE_MANAGER}" in
        pacman)
            install_packages base-devel rust openssl libyaml readline zlib gmp ncurses \
                libffi gdbm
            ;;
        apt)
            install_packages autoconf patch build-essential rustc libssl-dev \
                libyaml-dev libreadline-dev zlib1g-dev libgmp-dev libncurses-dev \
                libffi-dev libgdbm-dev libdb-dev uuid-dev
            ;;
    esac
}

ensure_asdf_tool() {
    local tool=$1 version current
    if current=$(asdf current "$tool"); then
        return
    elif [[ $? != 126 ]]; then
        # A version is configured but missing. Leave external selections alone.
        if grep -Eq "^${tool}[[:space:]]+(system([[:space:]]|$)|path:)" <<< "$current"; then
            return
        fi
        if [[ $tool == ruby ]]; then
            install_ruby_dependencies
        fi
        asdf install "$tool"
        return
    fi

    # Exit 126 means no default. Reuse an installed release if possible.
    version=$(asdf list "$tool" | awk '$1 ~ /^[0-9]/ { v=$1 } END { print v }')
    if [[ -z "$version" ]]; then
        if [[ $tool == ruby ]]; then
            install_ruby_dependencies
        fi
        if [[ $tool == peco ]]; then
            # asdf-peco still expects the archive names used before 0.6.0.
            version=0.5.11
        else
            version=$(asdf latest "$tool")
        fi
        asdf install "$tool" "$version"
    fi
    asdf set -u "$tool" "$version"
}

# Resolve defaults from the home directory, independent of the caller's project.
(
    cd "$HOME"
    plugins=$(asdf plugin list)
    for tool in ruby ghq peco uv nodejs; do
        if ! grep -Fxq "$tool" <<< "$plugins"; then
            asdf plugin add "$tool"
        fi
        ensure_asdf_tool "$tool"
    done
    # Regenerate shims left by the pre-0.16 shell implementation.
    asdf reshim
)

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
