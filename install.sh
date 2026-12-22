#!/usr/bin/env bash
#
# Install the fergusonllmbot agent on this laptop.
#
# What it does (idempotent):
#   1. Installs OpenCode (a single static binary) into ~/.opencode/bin and
#      links it into ~/.local/bin. No Node, no Python, no venv.
#   2. Links this repo's OpenCode config and instructions into
#      ~/.config/opencode/ so every laptop runs the same settings
#      (Ollama only, the 262k model, update checks and sharing off).
#   3. Symlinks this repo's `bot` launcher, `update-all` and `bot-netwatch` into ~/.local/bin.
#   4. Optionally (BOT_INSTALL_AIDER=1) installs Aider via uv for BOT_ENGINE=aider.
#
# After this, open a terminal in ANY repo and run `bot`.
#
set -euo pipefail

LOCAL_BIN="$HOME/.local/bin"
mkdir -p "$LOCAL_BIN"
export PATH="$LOCAL_BIN:$HOME/.opencode/bin:$PATH"
REPO_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"

# 1) OpenCode -----------------------------------------------------------------
# The official installer downloads the prebuilt binary for this platform from
# the npm registry into ~/.opencode/bin. --no-modify-path: we link it into
# ~/.local/bin ourselves instead of letting it edit shell rc files.
echo "==> Installing/updating OpenCode..."
curl -fsSL https://opencode.ai/install -o "${TMPDIR:-/tmp}/opencode-install.sh"
bash "${TMPDIR:-/tmp}/opencode-install.sh" --no-modify-path
rm -f "${TMPDIR:-/tmp}/opencode-install.sh"
ln -sf "$HOME/.opencode/bin/opencode" "$LOCAL_BIN/opencode"
echo "==> $("$LOCAL_BIN/opencode" --version)"

# 2) OpenCode config + instructions -------------------------------------------
# Symlinks, so `git pull` in this repo updates every laptop. An existing
# hand-written file is kept next to it as *.bak.
CFG_DIR="$HOME/.config/opencode"
mkdir -p "$CFG_DIR"
for f in opencode.json AGENTS.md; do
  if [ -e "$CFG_DIR/$f" ] && [ ! -L "$CFG_DIR/$f" ]; then
    mv "$CFG_DIR/$f" "$CFG_DIR/$f.bak"
    echo "==> kept your old $CFG_DIR/$f as $f.bak"
  fi
  ln -sf "$REPO_DIR/config/opencode/$f" "$CFG_DIR/$f"
done
echo "==> Linked $CFG_DIR/{opencode.json,AGENTS.md} -> $REPO_DIR/config/opencode/"

# 3) the `bot` launcher and update-all ----------------------------------------
chmod +x "$REPO_DIR/bot" "$REPO_DIR/scripts/update-all" "$REPO_DIR/scripts/bot-netwatch"
ln -sf "$REPO_DIR/bot" "$LOCAL_BIN/bot"
echo "==> Linked $LOCAL_BIN/bot -> $REPO_DIR/bot"
ln -sf "$REPO_DIR/scripts/update-all" "$LOCAL_BIN/update-all"
echo "==> Linked $LOCAL_BIN/update-all -> $REPO_DIR/scripts/update-all"
ln -sf "$REPO_DIR/scripts/bot-netwatch" "$LOCAL_BIN/bot-netwatch"
echo "==> Linked $LOCAL_BIN/bot-netwatch -> $REPO_DIR/scripts/bot-netwatch"

# 4) Aider (optional fallback: BOT_ENGINE=aider bot) -------------------------
# uv manages its own Python and an isolated tool env. Python 3.12 pinned:
# newer Pythons lack prebuilt numpy wheels. [browser] adds the Streamlit web
# chat (BOT_GUI=1, Aider engine only).
if [ "${BOT_INSTALL_AIDER:-0}" != 0 ]; then
  if ! command -v uv >/dev/null 2>&1; then
    echo "==> Installing uv (single static binary, manages its own Python)..."
    curl -LsSf https://astral.sh/uv/install.sh | sh
  fi
  echo "==> Installing/updating Aider via uv (isolated environment, Python 3.12)..."
  uv tool install --force --python 3.12 'aider-chat[browser]'
elif command -v aider >/dev/null 2>&1; then
  echo "==> Aider is still installed; BOT_ENGINE=aider bot uses it. (BOT_INSTALL_AIDER=1 ./install.sh updates it.)"
fi

# 5) PATH check -------------------------------------------------------------
case ":$PATH:" in
  *":$LOCAL_BIN:"*) ;;
  *) echo "!!  Add this to your shell rc:  export PATH=\"\$HOME/.local/bin:\$PATH\"" ;;
esac

echo
echo "Done. Make sure Tailscale is up (so 'nathan-legion' is reachable), then:"
echo "    cd ~/your/project && bot"
