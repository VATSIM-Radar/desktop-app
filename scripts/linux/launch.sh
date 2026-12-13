#!/bin/sh
set -eu

# Resolve the bundle, not the working directory supplied by a browser or desktop.
app_dir=$(CDPATH= cd -P "$(dirname "$0")" && pwd)
exec "$app_dir/vatsim-radar" "$@"
