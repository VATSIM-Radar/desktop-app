#!/bin/sh
set -eu

# These values are filled in by the Linux postPackage hook.
app_name='@APP_NAME@'
desktop_id='@DESKTOP_ID@'
mime_type='x-scheme-handler/vatsim-radar'

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

case "${1:-}" in
    --help|-h)
        printf 'Usage: sh install-desktop.sh\nRegisters this extracted copy for the current user. Do not run with sudo.\n'
        exit 0
        ;;
    '') ;;
    *) fail 'Unknown argument. Use --help for usage.' ;;
esac

[ "$(uname -s)" = Linux ] || fail 'This installer is for Linux desktops only.'
[ "$(id -u)" != 0 ] || fail 'Run this script as your desktop user, without sudo.'
command -v xdg-mime >/dev/null 2>&1 || fail 'xdg-mime is missing. Install xdg-utils using your distribution package manager, then retry.'

app_dir=$(CDPATH= cd -P "$(dirname "$0")" && pwd)
binary="$app_dir/vatsim-radar"
launcher="$app_dir/launch.sh"
icon="$app_dir/resources/assets/icon.png"
[ -f "$binary" ] || fail "Missing executable: $binary. Extract the entire ZIP before running this script."
[ -f "$launcher" ] || fail "Missing launcher: $launcher. Extract the entire ZIP."
[ -f "$icon" ] || fail "Missing icon: $icon. Extract the entire ZIP."

data_home=${XDG_DATA_HOME:-"$HOME/.local/share"}
config_home=${XDG_CONFIG_HOME:-"$HOME/.config"}
for xdg_path in "$data_home" "$config_home"; do
    case "$xdg_path" in
        /*) ;;
        *) fail 'XDG_DATA_HOME and XDG_CONFIG_HOME must be absolute paths.' ;;
    esac
done

# Control characters cannot safely be represented in a desktop entry.
if printf '%s\n' "$app_dir" "$data_home" "$config_home" | LC_ALL=C grep -q '[[:cntrl:]]'; then
    fail 'Move the application to a path without control characters and check your XDG paths.'
fi

# Exec has two escaping layers: command-line quoting, then desktop string escaping.
# Launch via /bin/sh so even a bundle path containing "=" is not an executable name.
escaped_launcher=$(printf '%s' "$launcher" |
    sed 's/\\/\\\\/g; s/["`$]/\\&/g; s/%/%%/g' |
    sed 's/\\/\\\\/g')
escaped_icon=$(printf '%s' "$icon" | sed 's/\\/\\\\/g')

# Some archive extractors lose executable permissions. Do not alter sandbox ownership
# or permissions, require root, or disable Chromium's sandbox.
chmod u+x "$binary" "$launcher"

applications_dir="$data_home/applications"
mkdir -p "$applications_dir" "$config_home"
desktop_file="$applications_dir/$desktop_id"
temporary_file=$(mktemp "$applications_dir/.vatsim-radar-XXXXXX")
trap 'rm -f "$temporary_file"' EXIT
trap 'exit 1' HUP INT TERM

cat > "$temporary_file" <<EOF
[Desktop Entry]
Type=Application
Version=1.0
Name=$app_name
Comment=VATSIM Radar desktop application
Exec=/bin/sh "$escaped_launcher" %U
Icon=$escaped_icon
Terminal=false
Categories=Network;
MimeType=$mime_type;
EOF
chmod 644 "$temporary_file"
mv -f "$temporary_file" "$desktop_file"

if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$applications_dir" ||
        printf 'Warning: desktop database refresh failed; your desktop may need a new login session.\n' >&2
else
    printf 'Note: install desktop-file-utils if your desktop does not discover the new launcher.\n' >&2
fi

xdg-mime default "$desktop_id" "$mime_type" ||
    fail "Could not register the login callback. Retry in a terminal inside your graphical desktop session. Desktop entry: $desktop_file"

registered_handler=$(xdg-mime query default "$mime_type" || true)
if [ "$registered_handler" != "$desktop_id" ]; then
    fail "The desktop did not confirm the handler. Expected $desktop_id, got: $registered_handler. Select $app_name for vatsim-radar links in your desktop settings, then retry login."
fi

printf 'Installed: %s\nLogin callback handler: %s\n' "$desktop_file" "$registered_handler"
printf 'Start %s from your application menu, then retry login.\n' "$app_name"
printf 'If you move or replace this folder, run this installer again from the new location.\n'
