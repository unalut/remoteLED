#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUNDLE_ID="de.sumaberlin.remoteled"
PLIST_PATH="$HOME/Library/LaunchAgents/${BUNDLE_ID}.plist"

APP_DIR="/Applications"
CLI_DIR=""
INSTALL_CLI=1
FORCE_PREBUILT=0
UNINSTALL=0

default_cli_dir() {
    if [ -d "/usr/local/bin" ] && [ -w "/usr/local/bin" ]; then
        printf '%s\n' "/usr/local/bin"
    elif [ ! -e "/usr/local/bin" ] && [ -w "/usr/local" ]; then
        printf '%s\n' "/usr/local/bin"
    elif [ -d "/opt/homebrew/bin" ] && [ -w "/opt/homebrew/bin" ]; then
        printf '%s\n' "/opt/homebrew/bin"
    else
        printf '%s\n' "$HOME/.local/bin"
    fi
}

print_usage() {
    cat <<'EOF'
RemoteLED Installer

Usage:
  ./install.sh [options]

Options:
  --app-dir <dir>   Target directory for RemoteLED.app (default: /Applications)
  --cli-dir <dir>   Target directory for remoteled CLI
                    (default: /usr/local/bin or /opt/homebrew/bin if writable, else ~/.local/bin)
  --no-cli          Install RemoteLED.app only (skip CLI binary)
  --prebuilt        Install prebuilt RemoteLED.app and remoteled next to install.sh
  --uninstall       Remove installed RemoteLED.app, remoteled CLI, and matching LaunchAgent
  -h, --help        Show this help message
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --app-dir)
            [ "$#" -ge 2 ] || { echo "Error: --app-dir requires a directory argument." >&2; exit 1; }
            APP_DIR="$2"
            shift 2
            ;;
        --cli-dir)
            [ "$#" -ge 2 ] || { echo "Error: --cli-dir requires a directory argument." >&2; exit 1; }
            CLI_DIR="$2"
            shift 2
            ;;
        --no-cli)
            INSTALL_CLI=0
            shift
            ;;
        --prebuilt)
            FORCE_PREBUILT=1
            shift
            ;;
        --uninstall)
            UNINSTALL=1
            shift
            ;;
        -h|--help)
            print_usage
            exit 0
            ;;
        *)
            echo "Error: Unknown option: $1" >&2
            print_usage >&2
            exit 1
            ;;
    esac
done

if [ -z "$CLI_DIR" ]; then
    CLI_DIR="$(default_cli_dir)"
fi

if [ "$UNINSTALL" -eq 1 ]; then
    APP_DEST="${APP_DIR%/}/RemoteLED.app"
    RESOLVED_APP_DIR="$APP_DIR"
    if [ -d "$APP_DIR" ]; then
        RESOLVED_APP_DIR="$(cd "$APP_DIR" && pwd)"
    fi
    RESOLVED_APP_DEST="${RESOLVED_APP_DIR%/}/RemoteLED.app"
    CLI_DEST="${CLI_DIR%/}/remoteled"

    echo "Uninstalling RemoteLED..."
    if [ -e "$APP_DEST" ]; then
        if ! rm -rf "$APP_DEST" 2>/dev/null; then
            echo "Error: Permission denied removing $APP_DEST. Try running with sudo." >&2
            exit 1
        fi
        echo "  • Removed app: $APP_DEST"
    else
        echo "  • App not found at $APP_DEST (skipped)"
    fi

    if [ "$INSTALL_CLI" -eq 1 ]; then
        if [ -e "$CLI_DEST" ] || [ -L "$CLI_DEST" ]; then
            if ! rm -f "$CLI_DEST" 2>/dev/null; then
                echo "Error: Permission denied removing $CLI_DEST. Try running with sudo." >&2
                exit 1
            fi
            echo "  • Removed CLI: $CLI_DEST"
        else
            echo "  • CLI not found at $CLI_DEST (skipped)"
        fi
    fi

    if [ -f "$PLIST_PATH" ]; then
        if [ "$RESOLVED_APP_DIR" = "/Applications" ] || grep -Fq "<string>${RESOLVED_APP_DEST}</string>" "$PLIST_PATH" || grep -Fq "<string>${APP_DEST}</string>" "$PLIST_PATH"; then
            launchctl bootout "gui/$(id -u)/${BUNDLE_ID}" >/dev/null 2>&1 || true
            rm -f "$PLIST_PATH"
            echo "  • Removed LaunchAgent: $PLIST_PATH"
        fi
    fi

    echo "Uninstall complete."
    exit 0
fi

if ! mkdir -p "$APP_DIR" 2>/dev/null || [ ! -w "$APP_DIR" ]; then
    echo "Error: Cannot write to $APP_DIR." >&2
    echo "Try: sudo $0 or $0 --app-dir \"\$HOME/Applications\"" >&2
    exit 1
fi
APP_DIR="$(cd "$APP_DIR" && pwd)"
APP_DEST="$APP_DIR/RemoteLED.app"

if [ "$INSTALL_CLI" -eq 1 ]; then
    if ! mkdir -p "$CLI_DIR" 2>/dev/null || [ ! -w "$CLI_DIR" ]; then
        echo "Error: Cannot write to $CLI_DIR." >&2
        echo "Try: sudo $0 or $0 --cli-dir \"\$HOME/.local/bin\"" >&2
        exit 1
    fi
    CLI_DIR="$(cd "$CLI_DIR" && pwd)"
    CLI_DEST="$CLI_DIR/remoteled"
fi

BUILD_TMP=""
cleanup() {
    if [ -n "$BUILD_TMP" ] && [ -d "$BUILD_TMP" ]; then
        rm -rf "$BUILD_TMP"
    fi
}
trap cleanup EXIT

USE_PREBUILT=0
if [ "$FORCE_PREBUILT" -eq 1 ]; then
    USE_PREBUILT=1
elif [ -d "$SCRIPT_DIR/RemoteLED.app" ] && { [ "$INSTALL_CLI" -eq 0 ] || [ -x "$SCRIPT_DIR/remoteled" ]; } && [ ! -d "$SCRIPT_DIR/Sources" ]; then
    USE_PREBUILT=1
fi

if [ "$USE_PREBUILT" -eq 1 ]; then
    SRC_APP="$SCRIPT_DIR/RemoteLED.app"
    SRC_CLI="$SCRIPT_DIR/remoteled"
    [ -d "$SRC_APP" ] || { echo "Error: Prebuilt RemoteLED.app not found next to install.sh." >&2; exit 1; }
    if [ "$INSTALL_CLI" -eq 1 ] && [ ! -f "$SRC_CLI" ]; then
        echo "Error: Prebuilt remoteled CLI not found next to install.sh." >&2
        exit 1
    fi
    echo "Installing prebuilt RemoteLED..."
else
    [ -x "$SCRIPT_DIR/build.sh" ] && [ -d "$SCRIPT_DIR/Sources" ] || {
        echo "Error: Neither prebuilt binaries nor build.sh + Sources/ were found in $SCRIPT_DIR." >&2
        exit 1
    }
    command -v swiftc >/dev/null 2>&1 || {
        echo "Error: swiftc is required to build from source. Install Xcode Command Line Tools (xcode-select --install) or use a prebuilt release." >&2
        exit 1
    }
    BUILD_TMP="$(mktemp -d)"
    echo "Building RemoteLED from source..."
    OUT_DIR="$BUILD_TMP" "$SCRIPT_DIR/build.sh"
    SRC_APP="$BUILD_TMP/RemoteLED.app"
    SRC_CLI="$BUILD_TMP/remoteled"
fi

echo "Installing RemoteLED.app -> $APP_DEST"
if ! rm -rf "$APP_DEST" 2>/dev/null || ! ditto "$SRC_APP" "$APP_DEST"; then
    echo "Error: Failed to install RemoteLED.app to $APP_DEST. Try running with sudo or use --app-dir \"\$HOME/Applications\"." >&2
    exit 1
fi
xattr -dr com.apple.quarantine "$APP_DEST" >/dev/null 2>&1 || true

if [ "$INSTALL_CLI" -eq 1 ]; then
    echo "Installing remoteled CLI -> $CLI_DEST"
    if ! install -m 755 "$SRC_CLI" "$CLI_DEST"; then
        echo "Error: Failed to install remoteled CLI to $CLI_DEST. Try running with sudo or use --cli-dir \"\$HOME/.local/bin\"." >&2
        exit 1
    fi
    xattr -dr com.apple.quarantine "$CLI_DEST" >/dev/null 2>&1 || true
fi

echo ""
echo "Installation complete:"
echo "  • Menu Bar App: $APP_DEST"
if [ "$INSTALL_CLI" -eq 1 ]; then
    echo "  • CLI Tool    : $CLI_DEST"
    case ":$PATH:" in
        *":$CLI_DIR:"*) ;;
        *)
            echo ""
            echo "Note: $CLI_DIR is not in your PATH. Add it to ~/.zshrc:"
            echo "  export PATH=\"$CLI_DIR:\$PATH\""
            ;;
    esac
fi
echo ""
echo "Next steps:"
echo "  • Launch app: open \"$APP_DEST\""
if [ "$INSTALL_CLI" -eq 1 ]; then
    echo "  • CLI usage : ${CLI_DEST} help"
fi
