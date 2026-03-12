#!/usr/bin/env bash
set -euo pipefail

# ── copilot-bridge installer ─────────────────────────────────────────────────
# Installs the binary, creates a wrapper that sets required env vars,
# and registers the MCP server with Claude Code.
# ─────────────────────────────────────────────────────────────────────────────

RED='\033[0;31m'; YELLOW='\033[1;33m'; GREEN='\033[0;32m'; BOLD='\033[1m'; RESET='\033[0m'
err()  { echo -e "${RED}error:${RESET} $*" >&2; exit 1; }
warn() { echo -e "${YELLOW}warn:${RESET}  $*"; }
ok()   { echo -e "${GREEN}✓${RESET} $*"; }
info() { echo -e "  $*"; }

INSTALL_DIR="${COPILOT_BRIDGE_INSTALL_DIR:-$HOME/.local/bin}"
MCP_NAME="copilot-bridge"

# ── 1. Detect platform ────────────────────────────────────────────────────────
OS=$(uname -s | tr '[:upper:]' '[:lower:]')
ARCH=$(uname -m)
case "$ARCH" in
  x86_64)        ARCH="x64" ;;
  arm64|aarch64) ARCH="arm64" ;;
  *) err "Unsupported architecture: $ARCH" ;;
esac
case "$OS" in
  darwin) PLATFORM="macos-$ARCH" ;;
  linux)  PLATFORM="linux-$ARCH" ;;
  *) err "Unsupported OS: $OS (Windows not yet supported)" ;;
esac

# ── 2. Check for required tools ───────────────────────────────────────────────
command -v gh     >/dev/null 2>&1 || err "GitHub CLI (gh) not found. Install: https://cli.github.com"
command -v claude >/dev/null 2>&1 || err "Claude Code (claude) not found. Install: https://claude.ai/code"

# ── 3. Check Node.js version (required by Copilot SDK subprocess) ─────────────
check_node() {
  local node_bin="${1:-node}"
  command -v "$node_bin" >/dev/null 2>&1 || return 1
  local version
  version=$("$node_bin" --version 2>/dev/null | sed 's/v//')
  local major minor patch
  IFS='.' read -r major minor patch <<< "$version"
  # Requires >= 22.16.0
  [[ "$major" -gt 22 ]] && return 0
  [[ "$major" -eq 22 && "$minor" -ge 16 ]] && return 0
  return 1
}

NODE_BIN=""
# Check system node first
if check_node node; then
  NODE_BIN=$(command -v node)
# Check common version managers
elif check_node "$HOME/.asdf/shims/node"; then
  NODE_BIN="$HOME/.asdf/shims/node"
else
  # Search asdf installs for a compatible version
  for dir in "$HOME/.asdf/installs/nodejs"/*/; do
    candidate="${dir}bin/node"
    if [[ -x "$candidate" ]] && check_node "$candidate"; then
      NODE_BIN="$candidate"
      break
    fi
  done
fi

if [[ -z "$NODE_BIN" ]]; then
  warn "Node.js v22.16.0+ not found in PATH."
  warn "The Copilot SDK spawns a Node subprocess — it must be available at runtime."
  warn ""
  warn "Install options:"
  info "  asdf:    asdf install nodejs 22.16.0 && asdf global nodejs 22.16.0"
  info "  nvm:     nvm install 22.16.0 && nvm use 22.16.0"
  info "  fnm:     fnm install 22.16.0 && fnm use 22.16.0"
  info "  website: https://nodejs.org"
  warn ""
  warn "After installing, re-run this script."
  echo ""
  read -rp "Continue anyway? (y/N) " confirm
  [[ "$confirm" =~ ^[Yy]$ ]] || exit 1
  NODE_DIR=""
else
  NODE_DIR=$(dirname "$NODE_BIN")
  ok "Node.js found: $NODE_BIN ($(node --version 2>/dev/null || "$NODE_BIN" --version))"
fi

# ── 4. Check gh auth ──────────────────────────────────────────────────────────
if ! gh auth status >/dev/null 2>&1; then
  err "Not authenticated with GitHub. Run: gh auth login"
fi
ok "GitHub CLI authenticated"

# ── 5. Locate binary (support both release tarball and direct download) ───────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_SRC=""

if [[ -f "$SCRIPT_DIR/copilot-bridge-bin" ]]; then
  # Running from extracted tarball
  BIN_SRC="$SCRIPT_DIR/copilot-bridge-bin"
else
  # Try to download from GitHub releases
  REPO="Khairul989/copilot-bridge"
  echo "Fetching latest release..."
  LATEST=$(gh release view --repo "$REPO" --json tagName -q .tagName 2>/dev/null || echo "")
  if [[ -z "$LATEST" ]]; then
    err "Could not find a release. Download manually from: https://github.com/Khairul989/copilot-bridge/releases"
  fi
  ASSET="copilot-bridge-${PLATFORM}.tar.gz"
  TMP=$(mktemp -d)
  gh release download "$LATEST" --repo "$REPO" --pattern "$ASSET" --dir "$TMP" \
    || err "No binary for platform $PLATFORM in release $LATEST"
  tar -xzf "$TMP/$ASSET" -C "$TMP"
  BIN_SRC="$TMP/copilot-bridge-${PLATFORM}/copilot-bridge-bin"
fi

[[ -f "$BIN_SRC" ]] || err "Binary not found at: $BIN_SRC"

# ── 6. Install binary ─────────────────────────────────────────────────────────
mkdir -p "$INSTALL_DIR"
BIN_DEST="$INSTALL_DIR/copilot-bridge-bin"
WRAPPER="$INSTALL_DIR/copilot-bridge"

cp "$BIN_SRC" "$BIN_DEST"
chmod +x "$BIN_DEST"
ok "Binary installed: $BIN_DEST"

# ── 7. Create wrapper ─────────────────────────────────────────────────────────
# The wrapper sets NODE_OPTIONS and, if needed, prepends the Node v22.16+ dir to PATH.
NODE_PATH_LINE=""
if [[ -n "$NODE_DIR" && "$NODE_DIR" != "/usr/bin" && "$NODE_DIR" != "/usr/local/bin" ]]; then
  NODE_PATH_LINE="export PATH=\"${NODE_DIR}:\$PATH\""
fi

cat > "$WRAPPER" << WRAPPER_EOF
#!/usr/bin/env bash
# copilot-bridge wrapper — sets env required by Copilot SDK subprocess
${NODE_PATH_LINE}
export NODE_OPTIONS="\${NODE_OPTIONS:+\$NODE_OPTIONS }--experimental-sqlite"
exec "$BIN_DEST" "\$@"
WRAPPER_EOF

chmod +x "$WRAPPER"
ok "Wrapper created: $WRAPPER"

# ── 8. Register MCP ───────────────────────────────────────────────────────────
if claude mcp list 2>/dev/null | grep -q "^$MCP_NAME:"; then
  claude mcp remove "$MCP_NAME" >/dev/null 2>&1 || true
fi
claude mcp add "$MCP_NAME" -- "$WRAPPER"
ok "MCP server registered as '$MCP_NAME'"

# ── 9. PATH reminder ──────────────────────────────────────────────────────────
if [[ ":$PATH:" != *":$INSTALL_DIR:"* ]]; then
  warn "$INSTALL_DIR is not in your PATH."
  warn "Add this to your shell profile (~/.zshrc or ~/.bashrc):"
  info "  export PATH=\"\$HOME/.local/bin:\$PATH\""
fi

echo ""
echo -e "${BOLD}All done!${RESET} Restart Claude Code to activate copilot-bridge."
echo ""
echo "Try it: ask Claude to run 'copilot_list_models' to verify the connection."
