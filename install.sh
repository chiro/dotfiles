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

# Debian's own gh package lags behind, so use GitHub's apt repository. The
# checksum is published in cli/cli's docs/install_linux.md.
install_gh() (
    if [[ "${PACKAGE_MANAGER}" == pacman ]]; then
        install_packages github-cli
        exit
    fi

    keyring=/etc/apt/keyrings/githubcli-archive-keyring.gpg
    checksum=6084d5d7bd8e288441e0e94fc6275570895da18e6751f70f057485dc2d1a811b
    tmp=$(mktemp)
    trap 'rm -f -- "$tmp"' EXIT
    curl -fsSL -o "$tmp" https://cli.github.com/packages/githubcli-archive-keyring.gpg
    echo "$checksum  $tmp" | sha256sum -c -
    # apt reads the keyring as an unprivileged user.
    sudo install -D -m 644 "$tmp" "$keyring"
    echo "deb [arch=$(dpkg --print-architecture) signed-by=$keyring] https://cli.github.com/packages stable main" |
        sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
    sudo apt-get update
    install_packages gh
)

if ! command -v gh >/dev/null; then
    install_gh
fi

# Create symlinks
backup_dir=
backup_config() {
    local target="$HOME/$1"
    if [[ -z "$backup_dir" ]]; then
        local root="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/backups"
        mkdir -p -- "$root"
        backup_dir=$(mktemp -d "$root/install.XXXXXX")
    fi
    local backup="$backup_dir/$1"
    mkdir -p -- "${backup%/*}"
    mv -T -- "$target" "$backup"
    echo "Saved $target to $backup"
}

# The second argument is relative to HOME, both here and in the backup tree.
link_config() {
    local source=$1 target="$HOME/$2" backup=
    if [[ ! -e "$source" ]]; then
        echo "Missing link source: $source" >&2
        return 1
    fi
    # Also handles relative links and parents already linked into the checkout.
    if [[ "$target" -ef "$source" ]]; then
        return 0
    fi

    mkdir -p -- "${target%/*}"
    if [[ -e "$target" || -L "$target" ]]; then
        backup_config "$2"
        backup="$backup_dir/$2"
    fi

    # Never follow an existing directory or overwrite a newly created target.
    if ! ln -sT -- "$source" "$target"; then
        if [[ -n "$backup" ]]; then
            mv -nT -- "$backup" "$target"
        fi
        return 1
    fi
}

# Install only the listed paths. Claude Code shares individual files while
# Codex discovers regular rule files inside a symlinked rules directory.
for path in \
    dot.emacs.d dot.bash_aliases dot.bashrc dot.gitconfig dot.gitignore dot.gemrc \
    dot.claude/CLAUDE.md dot.claude/settings.json \
    dot.claude/agents/code-searcher.md dot.claude/rules/pstack-models.md \
    dot.codex/rules dot.agents/skills/simplify
do
    link_config "$DOTFILES_DIR/$path" "${path#dot}"
done

# tmux uses a different name under ~/.config.
link_config "$DOTFILES_DIR/dot.tmux.conf" .config/tmux/tmux.conf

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
link_config "$DOTFILES_DIR/river/init" .config/river/init
# seki generates cabal.project itself because it names Nix store paths.
for file in Main.hs seki-user.cabal; do
    link_config "$DOTFILES_DIR/seki/$file" ".config/seki/$file"
done
if [[ ! -f "${HOME}"/.config/seki/keymap.xkb ]]; then
    if command -v xkbcli >/dev/null 2>&1; then
        xkbcli compile-keymap --rules evdev --model pc105 --layout us --options ctrl:nocaps \
            > "${HOME}"/.config/seki/keymap.xkb
    else
        echo "xkbcli not found. Skipping keymap generation." >&2
    fi
fi
link_config "$DOTFILES_DIR/waybar/config.jsonc" .config/waybar/config.jsonc
link_config "$DOTFILES_DIR/waybar/seki.py" .config/waybar/seki.py
link_config "$DOTFILES_DIR/waybar/style.css" .config/waybar/style.css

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

# sanitize-artifacts has no license upstream. Verify both pinned files before
# publishing the skill where Codex and Claude Code can discover it.
SANITIZE_ARTIFACTS_URL=https://raw.githubusercontent.com/kotek-7/dotfiles/14d1dbf15498e3988bd089e0d06381ae6f6019a1/dot_agents/skills/sanitize-artifacts
sanitize_artifacts_current() (
    cd "$1" 2>/dev/null || exit 1
    sha256sum --status -c - <<'EOF'
7b556fd4b7426863ce4e509bfa0035f5c4ba161ff93071923535f3cded039501  SKILL.md
5da01314f15a91a7bee861890b524bd4f69127448de60433df861430fb231abd  agents/openai.yaml
EOF
)

skill_dir="$HOME/.agents/skills/sanitize-artifacts"
if ! sanitize_artifacts_current "$skill_dir"; then
    tmp_skill=$(mktemp -d "$HOME/.agents/.sanitize-artifacts.XXXXXX")
    trap 'rm -rf -- "$tmp_skill"' EXIT
    mkdir "$tmp_skill/agents"
    for file in SKILL.md agents/openai.yaml; do
        curl -fsSL -o "$tmp_skill/$file" "$SANITIZE_ARTIFACTS_URL/$file"
    done
    if ! sanitize_artifacts_current "$tmp_skill"; then
        echo "sanitize-artifacts checksum verification failed" >&2
        exit 1
    fi
    skill_backup=
    if [[ -e "$skill_dir" || -L "$skill_dir" ]]; then
        backup_config .agents/skills/sanitize-artifacts
        skill_backup="$backup_dir/.agents/skills/sanitize-artifacts"
    fi
    if ! mv -T -- "$tmp_skill" "$skill_dir"; then
        if [[ -n "$skill_backup" ]]; then
            mv -nT -- "$skill_backup" "$skill_dir"
        fi
        exit 1
    fi
    trap - EXIT
fi

# Codex scans both locations. Retire only links and copies from older installers.
legacy_skills="$HOME/.codex/skills"
case "$(readlink "$legacy_skills/simplify" || true)" in
    "$DOTFILES_DIR/codex/skills/simplify"|"$DOTFILES_DIR/dot.codex/skills/simplify")
        backup_config .codex/skills/simplify ;;
esac
legacy_skill="$legacy_skills/sanitize-artifacts"
if [[ -d "$legacy_skill" && ! -L "$legacy_skill" && ! "$legacy_skill" -ef "$skill_dir" ]] &&
    diff -qr --no-dereference "$skill_dir" "$legacy_skill" >/dev/null; then
    backup_config .codex/skills/sanitize-artifacts
fi
link_config "$skill_dir" .claude/skills/sanitize-artifacts

# Alacritty
link_config "$DOTFILES_DIR/alacritty.toml" .config/alacritty/alacritty.toml
if [[ ! -d "${HOME}"/.config/alacritty/themes ]]; then
    git clone https://github.com/alacritty/alacritty-theme "${HOME}"/.config/alacritty/themes
fi

# herdr
link_config "$DOTFILES_DIR/herdr.config.toml" .config/herdr/config.toml
