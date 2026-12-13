# Linux installation and troubleshooting

## Choose a build

Use the build matching your CPU: `x64` for Intel/AMD 64-bit, or `arm64` for 64-bit ARM.
32-bit systems are not supported.

### Fedora / RPM

Install the RPM with your package manager so runtime dependencies and the desktop
entry (including `x-scheme-handler/vatsim-radar`) are installed together:

```sh
sudo dnf install ./vatsim-radar-linux-x64.rpm
```

Other RPM-based distributions should use their own package manager. Package names
and available runtime dependencies vary between distributions.

### Debian / Ubuntu

```sh
sudo apt install ./vatsim-radar-linux-x64.deb
```

### ZIP: desktop integration for the current user

The ZIP supports standard freedesktop-compatible Linux desktops, including KDE,
GNOME, and Xfce on Wayland or X11. It is not a self-contained Linux runtime: you
still need a distribution supported by the bundled Electron version and its
system libraries. It is not intended for headless systems or musl-only systems
such as a stock Alpine installation.

1. Extract **all** files to a permanent folder you own, for example
   `~/Applications/VATSIM Radar`. Do not run the app from an archive preview.
2. Open a terminal in the extracted folder and run:

   ```sh
   sh ./install-desktop.sh
   ```

   Run this as your regular desktop user, **not with sudo**. No system-wide files
   are changed. The script needs `xdg-utils`; `desktop-file-utils` is recommended.
   These packages are available through most desktop distributions' package managers.
3. Start **VATSIM Radar** from the application menu and try login again. Allow
   Firefox or your other browser to open the external application when prompted.

The installer creates a desktop entry in `${XDG_DATA_HOME:-$HOME/.local/share}/applications`
and selects it as the handler for `vatsim-radar://` links. Paths with spaces and
shell-special characters are escaped; no path is passed through `eval` or a shell
command string. The callback URI is passed intact as an argument to the app.

You can run the installer again safely. If you move the extracted folder or update
to a new folder, **rerun it from the new folder**. Close the old application first.
Linux builds do not use the Windows/macOS in-app updater.

Stable and Next portable builds have distinct desktop entries, but both use the
same callback scheme. The last copy explicitly registered with this script receives
login callbacks. Register the copy you intend to log in to and close other copies
before starting login. Installing native packages may also change the association.

To remove a portable installation, delete its menu entry and extracted folder.
The stable menu entry is `vatsim-radar-portable.desktop`, and the Next entry is
`vatsim-radar-next-portable.desktop` in the applications directory above. If another
copy is installed, register that copy again or select it in your desktop's default
application settings.

## Diagnose browser login callbacks

```sh
xdg-mime query default x-scheme-handler/vatsim-radar
xdg-open 'vatsim-radar:///auth/vatsim'
```

The first command must name an installed desktop entry. The second should launch
or activate the app; it does **not** complete login without a real OAuth callback.
Do not post real callback URLs in bug reports: they can contain authentication data.

If the application opens but the browser still does not return after authorization:

- Check Firefox's external-protocol permission/remembered application choice.
- Restart the browser after changing the association. If the launcher is still
  missing, log out and back in to refresh desktop caches.
- Sandboxed browsers may use `xdg-desktop-portal`; make sure your desktop's portal
  backend is installed and running (KDE on Fedora normally provides this).
- Rerun the ZIP installer in your graphical desktop session, not via SSH or sudo.

## If the ZIP itself does not start

Launch from a terminal in the extracted folder to see the actual error:

```sh
sh ./launch.sh
```

- **Permission denied:** run the integration installer to restore the executable
  bit. A `noexec` filesystem cannot run the app even with that bit set: move the
  complete folder to an executable filesystem.
- **Exec format error:** download the build matching your CPU architecture.
- **Missing shared library / GLIBC version:** use a supported, up-to-date
  distribution and install the required runtime libraries. Prefer the native
  DEB/RPM because its package manager resolves dependencies. For example,
  `libasound.so.2` is provided by `alsa-lib` on Fedora, `libasound2t64` on newer
  Ubuntu/Debian releases, or `libasound2` on older releases. Even if you do not
  use audio, Electron needs this library to start. You can list missing libraries
  with `ldd ./vatsim-radar | grep 'not found'`.
- **Sandbox error:** use your distribution's supported user-namespace/sandbox
  configuration or its native package. Do not run as root, add `--no-sandbox`,
  or blindly change `chrome-sandbox` to setuid as a workaround.

Desktop registration fixes callback routing, not incompatible system libraries,
GPU drivers, sandbox policies, or browser portal configuration. If reporting a
startup failure, include the terminal error, distro, CPU architecture, desktop,
and Wayland/X11 session type. Remove any tokens or callback URLs from logs.

## Release testing

For both native packages and ZIP desktop integration, test:

1. Launch from the menu and check the scheme association.
2. Complete VATSIM and Navigraph login in Firefox and Chromium-based browsers.
3. Verify callback delivery to the running app and launching a closed app by URI.
4. Verify a minimized/hidden app receives the callback (Wayland may request user
   attention rather than forcibly focus a window).
5. For ZIPs, test paths with spaces, rerunning the installer, and moving the folder
   followed by reinstallation. Check both default and custom `XDG_DATA_HOME`.
6. Check Fedora/KDE/Wayland and Ubuntu/GNOME; repeat on X11 where available.

Automated script tests validate desktop file generation and URI argument forwarding,
not a real browser OAuth flow or every supported distribution.
