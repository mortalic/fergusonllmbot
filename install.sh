#!/usr/bin/env bash
#
# Install the fergusonllmbot agent on this laptop.
#
# What it does (idempotent):
#   1. Installs `uv` (a single static Rust binary) if missing — it manages its
#      own Python and isolated tool environments, so there is NO venv to babysit.
#   2. Installs Aider as an isolated `uv tool` -> a global `aider` command,
#      with its browser extra so `BOT_GUI=1 bot` (web chat) works too.
#   3. Symlinks this repo's `bot` launcher into ~/.local/bin.
#
# After this, open a terminal in ANY repo and run `bot`.
#
set -euo pipefail

LOCAL_BIN="$HOME/.local/bin"
mkdir -p "$LOCAL_BIN"

# 1) uv ---------------------------------------------------------------------
if ! command -v uv >/dev/null 2>&1; then
  echo "==> Installing uv (single static binary, manages its own Python)..."
  curl -LsSf https://astral.sh/uv/install.sh | sh
fi
export PATH="$LOCAL_BIN:$PATH"

# 2) aider (isolated; no venv to activate) ----------------------------------
# Pin Python 3.12: newer Pythons lack prebuilt numpy wheels and would try to
# compile from source (needs a C/C++ toolchain). uv fetches 3.12 automatically.
# The [browser] extra adds Streamlit for Aider's web chat (BOT_GUI=1 in `bot`).
echo "==> Installing/updating Aider via uv (isolated environment, Python 3.12)..."
uv tool install --force --python 3.12 'aider-chat[browser]'

# 3) the `bot` launcher -----------------------------------------------------
REPO_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
chmod +x "$REPO_DIR/bot"
ln -sf "$REPO_DIR/bot" "$LOCAL_BIN/bot"
echo "==> Linked $LOCAL_BIN/bot -> $REPO_DIR/bot"
chmod +x "$REPO_DIR/scripts/update-all"
ln -sf "$REPO_DIR/scripts/update-all" "$LOCAL_BIN/update-all"
echo "==> Linked $LOCAL_BIN/update-all -> $REPO_DIR/scripts/update-all"

# 4) PATH check -------------------------------------------------------------
case ":$PATH:" in
  *":$LOCAL_BIN:"*) ;;
  *) echo "!!  Add this to your shell rc:  export PATH=\"\$HOME/.local/bin:\$PATH\"" ;;
esac

echo
echo "Done. Make sure Tailscale is up (so 'nathan-legion' is reachable), then:"
echo "    cd ~/your/project && bot"
