# KVM Virtual Machines

Your libvirt/KVM virtual machines at a glance: state, IP, usage, start/stop, console and SSH

<!-- TODO: screenshot: screenshots/popup.png (window only: spectacle -b -n -a) -->

## Features

- TODO
- English and Polish.

## Requirements

- KDE Plasma 6
- Python 3 (standard library only)

## Installation

**From the KDE Store:** right-click the panel → *Add Widgets…* → *Get New Widgets…* → *Download New Plasma
Widgets* and search for "KVM Virtual Machines".

**From a release:** download the `.plasmoid` file from
[Releases](https://github.com/spidero/kvm-plasmoid/releases) and run

```sh
kpackagetool6 -t Plasma/Applet -i kvm-virtual-machines-<version>.plasmoid
```

(use `-u` instead of `-i` to upgrade). Then add the widget to a panel or the desktop.

**From source:**

```sh
git clone https://github.com/spidero/kvm-plasmoid.git
cd kvm-plasmoid
tools/install.sh
```

## Settings

| Setting | Default | |
|---|---|---|
| Refresh every | 60 s | the popup also refreshes when opened; middle-click the icon to refresh |

## Development

```sh
python3 -m unittest discover -s tests   # helper tests
tools/i18n.py extract && tools/i18n.py update && tools/i18n.py check   # translations
tools/install.sh                        # install / upgrade for the current user
plasmawindowed io.github.spidero.kvmvirtualmachines                   # run in a window
tools/build.sh                          # dist/kvm-virtual-machines-<version>.plasmoid
```

A widget already on a panel keeps the old QML in memory: restart Plasma after an upgrade
(`systemctl --user restart plasma-plasmashell`).

Releases: set `Version` in `package/metadata.json`, tag `vX.Y.Z`; CI attaches the `.plasmoid` to the GitHub release.

## Support

KVM Virtual Machines is free and open source. If it is useful to you, you can support its development:

- [GitHub Sponsors](https://github.com/sponsors/spidero)
- [PayPal](https://paypal.me/spidero)

Support is a voluntary donation and does not buy features or priority. Bug reports and ideas are welcome in
[Issues](https://github.com/spidero/kvm-plasmoid/issues).

## License

GPL-3.0-or-later
