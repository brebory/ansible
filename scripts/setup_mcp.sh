#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=scripts/lib/find_godot.sh
source "$ROOT_DIR/scripts/lib/find_godot.sh"

echo "==> Checking Ansible playtesting & capture toolchain..."

set +e
GODOT_BIN="$(find_godot_bin)"
GODOT_RC=$?
set -e

if [[ "$GODOT_RC" -eq 2 ]]; then
  echo "  [INVALID] Configured GODOT_BIN/GODOT_PATH is invalid or not executable"
  exit 1
elif [[ "$GODOT_RC" -eq 0 && -n "${GODOT_BIN:-}" ]]; then
  echo "  [OK] Godot: $("$GODOT_BIN" --version) ($GODOT_BIN)"
else
  echo "  [MISSING] Godot 4.5+ not found on PATH, GODOT_BIN, GODOT_PATH, or standard install paths"
  exit 1
fi

if command -v ffmpeg >/dev/null 2>&1; then
  echo "  [OK] ffmpeg: $(ffmpeg -version | head -n 1)"
else
  echo "  [MISSING] ffmpeg not installed"
  exit 1
fi

if command -v npx >/dev/null 2>&1; then
  echo "  [OK] npx available (configured in .mcp.json for Erodenn/godot-mcp-runtime)"
elif command -v npx.cmd >/dev/null 2>&1; then
  echo "  [OK] npx.cmd available (Windows Node.js wrapper for Erodenn/godot-mcp-runtime)"
else
  echo "  [MISSING] Node.js / npx not installed (required for godot-mcp-runtime)"
  exit 1
fi

case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    GUI_GODOT="$GODOT_BIN"
    if [[ "$GUI_GODOT" == *_console.exe && -x "${GUI_GODOT%_console.exe}.exe" ]]; then
      GUI_GODOT="${GUI_GODOT%_console.exe}.exe"
    fi
    if command -v cygpath >/dev/null 2>&1; then
      GUI_GODOT_WIN="$(cygpath -w "$GUI_GODOT")"
    else
      GUI_GODOT_WIN="$GUI_GODOT"
    fi

    if [[ -n "${GODOT_PATH:-}" ]]; then
      echo "  [OK] GODOT_PATH is set for godot-mcp-runtime: $GODOT_PATH"
    elif ! command -v godot >/dev/null 2>&1; then
      echo ""
      echo "  [NOTE] godot-mcp-runtime reads GODOT_PATH (not GODOT_BIN) and only auto-probes"
      echo "         C:\\Program Files\\Godot\\Godot.exe when godot is not on PATH."
      echo "         Set GODOT_PATH before launching your MCP client or godot-mcp-runtime:"
      echo "           PowerShell: \$env:GODOT_PATH = \"$GUI_GODOT_WIN\""
      echo "           Git Bash:   export GODOT_PATH=\"$GUI_GODOT_WIN\""
      echo "         In PowerShell, invoke 'npx.cmd' (or Git Bash 'npx') if npx.ps1 is blocked by ExecutionPolicy."
    fi
    ;;
esac

echo ""
echo "MCP server config (.mcp.json) uses: npx -y godot-mcp-runtime"
echo "Point your MCP client at this repo root to launch & drive client/ live."
