"""Run install.sh in a temporary HOME with every external installer stubbed."""

import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
ASDF_VERSION = re.search(
    r"^ASDF_VERSION=(\S+)$", (REPO / "install.sh").read_text(), re.MULTILINE
)[1]

# sudo fails so that an unexpected package installation stops the test.
STUBS = {
    "sudo": 'echo "unexpected sudo $*" >&2; exit 1',
    "pacman": "exit 1",
    "unzip": "exit 1",
    "curl": 'echo "$*" >> "$CURL_LOG"; [ "$2" = -o ] && echo downloaded > "$3"',
    "git": '[ "$1" = clone ] && mkdir -p "$3"',
    "nix": 'mkdir -p "$HOME/.local/share/seki-delivery"',
    "xkbcli": "echo keymap",
    "fc-list": "echo 'Symbols Nerd Font Mono'",
    "fc-cache": "exit 1",
    "gh": "exit 1",
}
# Records privileged commands and their input without running them.
SUDO_LOG_STUB = """echo "$*" >> "$SUDO_LOG"
if [ "$1" = tee ]; then cat >> "$SUDO_LOG"; fi"""
ASDF_STUB = f"""case "$1 $2" in
    "version ") echo {ASDF_VERSION} ;;
    "plugin list") printf '%s\\n' ruby ghq peco uv nodejs ;;
    current\\ *|"reshim ") ;;
    *) echo "unexpected asdf $*" >&2; exit 1 ;;
esac"""


def write_stub(path, body):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(f"#!/bin/sh\n{body}\n")
    path.chmod(0o755)


class InstallTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="dotfiles install ")
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        self.home = root / "home"
        self.stubs = root / "bin"
        self.system = root / "system"
        self.path = f"{self.stubs}:/usr/bin:/bin"
        self.curl_log = root / "curl.log"
        self.sudo_log = root / "sudo.log"
        self.backups = self.home / ".local/state/dotfiles/backups"
        self.skill = self.home / ".agents/skills/sanitize-artifacts"
        for name, body in STUBS.items():
            write_stub(self.stubs / name, body)
        write_stub(self.home / ".asdf/asdf", ASDF_STUB)
        # The stubbed download cannot match the pinned checksums.
        write_stub(self.stubs / "sha256sum", "cat >/dev/null")

    def install(self):
        return subprocess.run(
            ["bash", REPO / "install.sh"],
            env={
                "HOME": str(self.home),
                "PATH": self.path,
                "CURL_LOG": str(self.curl_log),
                "SUDO_LOG": str(self.sudo_log),
            },
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=60,
        )

    def assert_installed(self):
        result = self.install()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def remove_gh(self):
        """Hide gh, including the host's copy, and record sudo calls."""
        (self.stubs / "gh").unlink()
        self.system.mkdir()
        for command in Path("/usr/bin").iterdir():
            if command.name not in ("gh", "pacman"):
                (self.system / command.name).symlink_to(command)
        self.path = f"{self.stubs}:{self.system}"
        write_stub(self.stubs / "sudo", SUDO_LOG_STUB)

    def use_apt(self):
        (self.stubs / "pacman").unlink()
        write_stub(self.stubs / "apt-get", "exit 1")
        write_stub(self.stubs / "dpkg", "echo arm64")

    def links(self):
        """Links in HOME, without descending into linked directories."""
        return [
            Path(directory, name)
            for directory, subdirectories, files in os.walk(self.home)
            if not Path(directory).is_relative_to(self.backups)
            for name in subdirectories + files
            if Path(directory, name).is_symlink()
        ]

    def write(self, relative, text):
        path = self.home / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def test_fresh_install_creates_working_links(self):
        self.assert_installed()

        for target, source in {
            ".bashrc": "dot.bashrc",
            ".emacs.d": "dot.emacs.d",
            ".claude/settings.json": "dot.claude/settings.json",
            ".codex/rules": "dot.codex/rules",
            ".agents/skills/simplify": "dot.agents/skills/simplify",
            ".config/tmux/tmux.conf": "dot.tmux.conf",
            ".config/river/init": "river/init",
            ".config/seki/Main.hs": "seki/Main.hs",
            ".config/seki/seki-user.cabal": "seki/seki-user.cabal",
            ".config/waybar/config.jsonc": "waybar/config.jsonc",
            ".config/waybar/seki.py": "waybar/seki.py",
            ".config/waybar/style.css": "waybar/style.css",
            ".config/alacritty/alacritty.toml": "alacritty.toml",
            ".config/herdr/config.toml": "herdr.config.toml",
        }.items():
            with self.subTest(target=target):
                self.assertEqual((self.home / target).readlink(), REPO / source)

        self.assertEqual(
            (self.home / ".config/seki/keymap.xkb").read_text(), "keymap\n"
        )

        shared_skill = self.home / ".claude/skills/sanitize-artifacts"
        self.assertEqual(shared_skill.readlink(), self.skill)
        for link in self.links():
            with self.subTest(link=link):
                self.assertTrue(link.exists(), "dangling link")
        self.assertFalse(self.backups.exists())

    def test_conflicts_are_backed_up_and_unrelated_files_kept(self):
        self.write(".bashrc", "my bashrc")
        self.write(".emacs.d/init.el", "my init")
        self.write(".claude/notes.md", "my notes")
        self.write(".agents/skills/other/SKILL.md", "my skill")
        (self.home / ".gitconfig").symlink_to(self.home / ".claude/notes.md")
        (self.home / ".gemrc").symlink_to("missing")

        self.assert_installed()

        (backup,) = self.backups.iterdir()
        self.assertEqual((backup / ".bashrc").read_text(), "my bashrc")
        self.assertEqual((backup / ".emacs.d/init.el").read_text(), "my init")
        self.assertEqual(
            (backup / ".gitconfig").readlink(), self.home / ".claude/notes.md"
        )
        self.assertEqual((backup / ".gemrc").readlink(), Path("missing"))
        for name in (".bashrc", ".emacs.d", ".gitconfig", ".gemrc"):
            with self.subTest(name=name):
                self.assertEqual((self.home / name).readlink(), REPO / f"dot{name}")
        self.assertEqual((self.home / ".claude/notes.md").read_text(), "my notes")
        self.assertEqual(
            (self.home / ".agents/skills/other/SKILL.md").read_text(), "my skill"
        )

    def test_second_run_changes_nothing(self):
        self.write(".bashrc", "my bashrc")
        self.assert_installed()
        links = {link: link.lstat().st_ctime_ns for link in self.links()}
        backups = sorted(self.backups.rglob("*"))
        downloads = self.curl_log.read_text()

        self.assert_installed()

        self.assertEqual(
            links, {link: link.lstat().st_ctime_ns for link in self.links()}
        )
        self.assertEqual(backups, sorted(self.backups.rglob("*")))
        self.assertEqual(downloads, self.curl_log.read_text())

    def test_missing_gh_is_installed_with_pacman(self):
        self.remove_gh()

        self.assert_installed()

        self.assertEqual(
            self.sudo_log.read_text(), "pacman -S --needed --noconfirm github-cli\n"
        )

    def test_missing_gh_is_installed_from_the_github_apt_repository(self):
        self.remove_gh()
        self.use_apt()

        self.assert_installed()

        keyring = "/etc/apt/keyrings/githubcli-archive-keyring.gpg"
        commands = self.sudo_log.read_text().splitlines()
        self.assertRegex(commands[0], rf"^install -D -m 644 \S.* {keyring}$")
        self.assertEqual(
            commands[1:],
            [
                "tee /etc/apt/sources.list.d/github-cli.list",
                f"deb [arch=arm64 signed-by={keyring}]"
                " https://cli.github.com/packages stable main",
                "apt-get update",
                "apt-get install -y gh",
            ],
        )

    def test_unverified_gh_keyring_is_not_installed(self):
        self.remove_gh()
        self.use_apt()
        (self.stubs / "sha256sum").unlink()

        result = self.install()

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("githubcli-archive-keyring.gpg", self.curl_log.read_text())
        self.assertFalse(self.sudo_log.exists())

    def test_unverified_download_keeps_existing_skill(self):
        (self.stubs / "sha256sum").unlink()
        self.write(".agents/skills/sanitize-artifacts/SKILL.md", "existing")

        result = self.install()

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("checksum verification failed", result.stderr)
        self.assertEqual((self.skill / "SKILL.md").read_text(), "existing")
        self.assertEqual(list(self.skill.parent.parent.glob(".sanitize-*")), [])


if __name__ == "__main__":
    unittest.main()
