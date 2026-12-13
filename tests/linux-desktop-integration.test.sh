#!/bin/sh
set -eu

repo_dir=$(CDPATH= cd -P "$(dirname "$0")/.." && pwd)
system_xdg_mime=$(command -v xdg-mime || true)
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT
trap 'exit 1' HUP INT TERM

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

mkdir -p "$test_dir/bin" "$test_dir/home" "$test_dir/config"
export HOME="$test_dir/home"
export XDG_CONFIG_HOME="$test_dir/config"
export TEST_HANDLER="$test_dir/handler"
export TEST_DATABASE_LOG="$test_dir/database.log"
export CALLBACK_LOG="$test_dir/callback.log"
export PATH="$test_dir/bin:$PATH"

# Do not change the host desktop's associations. Mock only registration commands;
# GIO below parses and launches the actual generated .desktop entry when available.
cat > "$test_dir/bin/xdg-mime" <<'EOF'
#!/bin/sh
set -eu
case "$*" in
    'default '* )
        [ "${TEST_XDG_FAIL:-0}" = 0 ] || exit 1
        [ "$3" = x-scheme-handler/vatsim-radar ]
        printf '%s\n' "$2" > "$TEST_HANDLER"
        ;;
    'query default x-scheme-handler/vatsim-radar') cat "$TEST_HANDLER" ;;
    *) exit 1 ;;
esac
EOF
cat > "$test_dir/bin/update-desktop-database" <<'EOF'
#!/bin/sh
printf '%s\n' "$1" > "$TEST_DATABASE_LOG"
EOF
cat > "$test_dir/bin/id" <<'EOF'
#!/bin/sh
printf '%s\n' "${TEST_UID:-1000}"
EOF
chmod +x "$test_dir/bin/xdg-mime" "$test_dir/bin/update-desktop-database" "$test_dir/bin/id"

make_bundle() {
    bundle_dir=$1
    mkdir -p "$bundle_dir/resources/assets"
    sed "s/@APP_NAME@/$2/g; s/@DESKTOP_ID@/$3/g" \
        "$repo_dir/scripts/linux/install-desktop.sh" > "$bundle_dir/install-desktop.sh"
    cp "$repo_dir/scripts/linux/launch.sh" "$bundle_dir/launch.sh"
    : > "$bundle_dir/resources/assets/icon.png"
    cat > "$bundle_dir/vatsim-radar" <<'EOF'
#!/bin/sh
printf '%s\n' "$#" "$@" > "$CALLBACK_LOG"
EOF
    chmod 644 "$bundle_dir/vatsim-radar" "$bundle_dir/launch.sh"
}

expect_failure() {
    if sh "$1/install-desktop.sh" > "$test_dir/output" 2>&1; then
        fail "$2 unexpectedly succeeded"
    fi
    grep -q "$3" "$test_dir/output" || fail "$2 did not explain the failure"
}

# Include characters significant to shell commands, desktop Exec field codes,
# desktop string escaping, and the executable-name restriction on '='.
bundle="$test_dir/путь with spaces 'single' \"double\" \$cash \`tick\` \\back %u = equals"
make_bundle "$bundle" 'VATSIM Radar' 'vatsim-radar-portable.desktop'

# Default XDG_DATA_HOME, invoked from an unrelated working directory.
unset XDG_DATA_HOME
cd /
sh "$bundle/install-desktop.sh"
desktop="$HOME/.local/share/applications/vatsim-radar-portable.desktop"
[ -f "$desktop" ] || fail 'default XDG desktop entry missing'
[ -x "$bundle/vatsim-radar" ] || fail 'executable bit not restored'
grep -q '^MimeType=x-scheme-handler/vatsim-radar;$' "$desktop" || fail 'scheme MIME type missing'
[ "$(cat "$TEST_HANDLER")" = vatsim-radar-portable.desktop ] || fail 'wrong registered handler'
[ "$(cat "$TEST_DATABASE_LOG")" = "$HOME/.local/share/applications" ] || fail 'wrong desktop database'

uri='vatsim-radar:///auth/vatsim?code=test%20value&state=a%2Fb'
sh "$bundle/launch.sh" "$uri"
printf '1\n%s\n' "$uri" > "$test_dir/expected-callback"
cmp "$CALLBACK_LOG" "$test_dir/expected-callback" || fail 'launcher changed callback arguments'

if command -v desktop-file-validate >/dev/null 2>&1; then
    desktop-file-validate "$desktop"
fi
if command -v gio >/dev/null 2>&1; then
    rm "$CALLBACK_LOG"
    gio launch "$desktop" "$uri"
    attempts=0
    while [ ! -f "$CALLBACK_LOG" ]; do
        attempts=$((attempts + 1))
        [ "$attempts" -lt 50 ] || fail 'desktop launcher did not invoke the binary'
        sleep 0.1
    done
    cmp "$CALLBACK_LOG" "$test_dir/expected-callback" || fail 'desktop entry changed callback arguments'
else
    printf 'SKIP: GIO desktop launch test (gio not installed)\n'
fi

# Reinstalling from a new location updates paths, without accumulating entries.
old_desktop=$(cat "$desktop")
moved_bundle="$test_dir/new location"
mv "$bundle" "$moved_bundle"
sh "$moved_bundle/install-desktop.sh"
[ "$(cat "$desktop")" != "$old_desktop" ] || fail 'moving did not update desktop paths'
sh "$moved_bundle/install-desktop.sh"
[ "$(find "$HOME/.local/share/applications" -name '*.desktop' | wc -l)" -eq 1 ] || fail 'duplicate desktop entries'

# Custom XDG paths and the Next channel remain independent of the stable entry.
export XDG_DATA_HOME="$test_dir/custom data"
export XDG_CONFIG_HOME="$test_dir/new config directory"
next_bundle="$test_dir/next"
make_bundle "$next_bundle" 'VATSIM Radar Next' 'vatsim-radar-next-portable.desktop'
sh "$next_bundle/install-desktop.sh"
next_desktop="$XDG_DATA_HOME/applications/vatsim-radar-next-portable.desktop"
grep -q '^Name=VATSIM Radar Next$' "$next_desktop" || fail 'Next display name missing'
[ -f "$desktop" ] || fail 'Next installation removed stable desktop entry'
[ "$(cat "$TEST_HANDLER")" = vatsim-radar-next-portable.desktop ] || fail 'Next handler not selected'
[ "$(cat "$TEST_DATABASE_LOG")" = "$XDG_DATA_HOME/applications" ] || fail 'custom desktop database ignored'
[ -d "$XDG_CONFIG_HOME" ] || fail 'XDG_CONFIG_HOME was not created'

if [ -n "$system_xdg_mime" ]; then
    # Exercise xdg-utils too, but force the generic backend and isolated XDG paths
    # so no running KDE/GNOME service or host-user settings can be changed.
    XDG_CURRENT_DESKTOP=X-Generic "$system_xdg_mime" default \
        vatsim-radar-next-portable.desktop x-scheme-handler/vatsim-radar
    real_handler=$(XDG_CURRENT_DESKTOP=X-Generic "$system_xdg_mime" query default x-scheme-handler/vatsim-radar)
    [ "$real_handler" = vatsim-radar-next-portable.desktop ] || fail 'real xdg-mime association failed'
fi

export TEST_UID=0
expect_failure "$next_bundle" 'root installation' 'without sudo'
unset TEST_UID
export XDG_DATA_HOME=relative/path
expect_failure "$next_bundle" 'relative XDG path' 'absolute path'
export XDG_DATA_HOME="$test_dir/custom data"
saved_config_home=$XDG_CONFIG_HOME
export XDG_CONFIG_HOME=relative/path
expect_failure "$next_bundle" 'relative XDG config path' 'absolute path'
export XDG_CONFIG_HOME=$saved_config_home
export TEST_XDG_FAIL=1
expect_failure "$next_bundle" 'failed MIME registration' 'Could not register'
unset TEST_XDG_FAIL
rm "$next_bundle/resources/assets/icon.png"
expect_failure "$next_bundle" 'incomplete archive' 'Missing icon'

printf 'PASS: Linux desktop registration, escaping, URI forwarding, reinstall, XDG paths, channels, and error handling\n'
