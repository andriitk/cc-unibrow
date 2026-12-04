#!/bin/sh
# Unibrow installer: builds the app from source and installs it. Safe to run
# again to update. Connecting Claude Code is one click in the app's menu.
#
#   curl -fsSL https://raw.githubusercontent.com/andriitk/unibrow/main/install.sh | sh
#
# Options (after `sh -s --` when piped):
#   --uninstall   remove the app and its data (and the retired Claude Code
#                 plugin, if it is still installed)
#   --help
#
# Environment:
#   UNIBROW_REF      git branch or tag to build (default: main)
#   UNIBROW_SRC      where the source is kept (default: ~/.local/share/unibrow/src)
#   APP_DIR          where Unibrow.app goes (default: ~/Applications)
set -eu

REPO="andriitk/unibrow"
# The retired Claude Code plugin; only ever removed here.
PLUGIN="cc-unibrow@cc-unibrow"
REF="${UNIBROW_REF:-main}"
SRC="${UNIBROW_SRC:-$HOME/.local/share/unibrow/src}"
# The source folder under the name it had before 0.4.9: moved once, so the checkout is reused.
OLD_SHARE="$HOME/.local/share/cc-unibrow"
if [ -z "${UNIBROW_SRC:-}" ] && [ -d "$OLD_SHARE" ] && [ ! -e "$HOME/.local/share/unibrow" ]; then
    mv "$OLD_SHARE" "$HOME/.local/share/unibrow"
fi

bold() { printf '\033[1m%s\033[0m\n' "$*"; }
step() { printf '\033[1;33m›\033[0m %s\n' "$*"; }
ok() { printf '\033[1;32m✓\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!\033[0m %s\n' "$*" >&2; }
fail() { printf '\033[1;31m✗\033[0m %s\n' "$*" >&2; exit 1; }

usage() {
    sed -n '2,15p' "$0" 2>/dev/null | sed 's/^# \{0,1\}//' || true
}

action=install
for arg in "$@"; do
    case "$arg" in
        # Accepted for old command lines: the plugin is no longer installed.
        --no-plugin) ;;
        --uninstall) action=uninstall ;;
        -h|--help) usage; exit 0 ;;
        *) fail "Unknown option: $arg (see --help)" ;;
    esac
done

# ── Checks ───────────────────────────────────────────────────────────────────

[ "$(uname -s)" = "Darwin" ] || fail "Unibrow is a macOS app."

major=$(sw_vers -productVersion | cut -d. -f1)
[ "$major" -ge 14 ] || fail "Unibrow needs macOS 14 Sonoma or later (this Mac: $(sw_vers -productVersion))."

have_claude=0
command -v claude >/dev/null 2>&1 && have_claude=1

# ── Uninstall ────────────────────────────────────────────────────────────────

if [ "$action" = uninstall ]; then
    bold "Uninstalling Unibrow"
    if [ "$have_claude" = 1 ]; then
        claude plugin uninstall "$PLUGIN" >/dev/null 2>&1 && ok "Removed the Claude Code plugin" || true
    fi
    if [ -f "$SRC/Makefile" ]; then
        make -C "$SRC" --no-print-directory uninstall
    else
        app="${APP_DIR:-$HOME/Applications}/Unibrow.app"
        # Unibrow's hooks out of Claude Code's settings before the app goes.
        [ -x "$app/Contents/MacOS/Unibrow" ] && "$app/Contents/MacOS/Unibrow" disconnect >/dev/null 2>&1 || true
        osascript -e 'quit app "Unibrow"' >/dev/null 2>&1 || true
        rm -rf "${APP_DIR:-$HOME/Applications}/Unibrow.app" "$HOME/Library/Application Support/Unibrow" \
            "$HOME/Library/Application Support/cc-unibrow"
    fi
    case "$SRC" in
        "$HOME"/.local/share/unibrow/src) rm -rf "$SRC" ;;
    esac
    ok "Unibrow removed"
    exit 0
fi

# ── Build tools ──────────────────────────────────────────────────────────────

if ! xcrun --find swift >/dev/null 2>&1 || ! command -v git >/dev/null 2>&1; then
    warn "Swift and git come with Apple's Command Line Tools, which are not installed."
    warn "Run this, finish the installer that opens, then run this script again:"
    printf '\n    xcode-select --install\n\n' >&2
    exit 1
fi

# ── Source ───────────────────────────────────────────────────────────────────

bold "Installing Unibrow ($REF)"

# Use a local checkout only when this script was run as a file from inside
# one. Piped through `sh`, $0 is "sh" and dirname is the user's current
# directory, which must never be mistaken for our source (it could be any
# other project with a Makefile).
script_dir=""
if [ -f "$0" ]; then
    script_dir=$(cd "$(dirname "$0")" && pwd)
fi
if [ -n "$script_dir" ] && [ -d "$script_dir/Sources/UnibrowHook" ] && [ -f "$script_dir/Makefile" ]; then
    # Run from a checkout: build that checkout as it is.
    SRC="$script_dir"
    step "Using the source in $SRC"
elif [ -d "$SRC/.git" ]; then
    step "Updating the source in $SRC"
    git -C "$SRC" fetch --quiet --depth 1 origin "$REF"
    git -C "$SRC" checkout --quiet --force FETCH_HEAD
else
    step "Downloading the source to $SRC"
    mkdir -p "$(dirname "$SRC")"
    git clone --quiet --depth 1 --branch "$REF" "https://github.com/$REPO.git" "$SRC"
fi

# ── App ──────────────────────────────────────────────────────────────────────

step "Building and installing the app (about a minute the first time)"
make -C "$SRC" --no-print-directory install
ok "Unibrow.app installed and running — look for the eyebrow in the menu bar"

printf '\n'
bold "Done. Choose Connect in Unibrow's menu, then start a new Claude Code session."
