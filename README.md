# VATSIM Radar Desktop

Desktop application for [VATSIM Radar](https://vatsim-radar.com).

## Linux installation and browser login

- **Fedora and other RPM-based distributions:** install the `.rpm` using your package manager.
- **Debian/Ubuntu:** install the `.deb` using your package manager.
- **Other supported Linux desktops:** extract the complete `.zip` into a permanent folder,
  then run `sh ./install-desktop.sh` from that folder **without sudo**. This adds a menu
  entry and registers the browser login callback for your user.

Extracting a ZIP and running the binary alone does **not** register `vatsim-radar://`
links. Browser login cannot return to the application until desktop integration is installed.

See [Linux installation, troubleshooting, and testing](docs/linux.md). The same guide
is included as `README-linux.md` in Linux bundles.

## Development

```sh
corepack enable
yarn install
yarn start
```

Configure the environment using `.env.example`. Use `yarn make` to build installers.
Linux DEB/RPM builds require `dpkg`, `fakeroot`, and `rpmbuild` on the build machine.
Run the portable desktop integration tests on Linux with:

```sh
sh tests/linux-desktop-integration.test.sh
```
