# KVM Virtual Machines

A KDE Plasma 6 widget for your libvirt/KVM virtual machines: see what is running, start and stop machines,
open a console or SSH into them, right from the panel.

![Popup with machines on the local host and a remote homelab server](screenshots/popup.png)

## Features

- **All your machines at a glance**, grouped by connection: the local system (`qemu:///system`), your user
  session (`qemu:///session`) and remote hosts over SSH (`qemu+ssh://user@server/system`).
- **State, IP address and usage:** running / paused / shut off / crashed, CPU %, guest memory in use, disks,
  network and disk throughput, uptime of local machines.
- **Actions:** start, shut down, reboot, pause and resume, force off (asks first), start with the host (autostart).
- **Console:** opens `virt-viewer`, or Virtual Machine Manager when virt-viewer is not installed.
- **SSH in one click:** opens your terminal with `ssh user@<guest IP>`; guests of a remote host are reached through
  that host (`ssh -J`). Default user and a user per machine in the settings. Click an address to copy it.
- **Problems stand out:** a crashed machine, or one that libvirt paused because of an I/O error (for example a full
  host disk), turns the panel badge red.
- **Desktop notifications** when a machine stops, crashes or is paused (optionally also when it starts). Changes you
  make from the widget are not notified.
- Unreachable hosts are shown in grey instead of raising an alarm (configurable).
- English and Polish.

## Requirements

- KDE Plasma 6
- `virsh` (package `libvirt-clients` or `libvirt`), Python 3 (standard library only)
- Access to libvirt without a password prompt: for `qemu:///system` your user is usually in the `libvirt` group;
  remote hosts need SSH key login.
- Optional: `virt-viewer` or `virt-manager` for the console.

IP addresses come from the DHCP leases of libvirt networks (the default NAT network works out of the box); for
bridged guests install the QEMU guest agent in the guest.

## Installation

**From the [KDE Store](https://store.kde.org/p/2383312):** right-click the panel, *Add Widgets...*,
*Get New Widgets...*, search for "KVM Virtual Machines".

**From a release:** download the `.plasmoid` file from
[Releases](https://github.com/spidero/kvm-plasmoid/releases) and run

```sh
kpackagetool6 -t Plasma/Applet -i kvm-virtual-machines-<version>.plasmoid
```

(use `-u` instead of `-i` to upgrade). Then add the widget to a panel, the system tray or the desktop.

**From source:**

```sh
git clone https://github.com/spidero/kvm-plasmoid.git
cd kvm-plasmoid
tools/install.sh
```

## Settings

| Setting | Default | |
|---|---|---|
| Connections | `qemu:///system`, `qemu:///session` | one libvirt URI per line; an empty session is hidden |
| Refresh every | 15 s | the popup also refreshes when opened; middle-click the icon to refresh |
| Treat unreachable connections as errors | off | |
| SSH user / SSH user per machine | from `~/.ssh/config` | `machine=user`, one per line |
| Terminal command | `konsole -e` | e.g. `kitty`, `alacritty -e`, `gnome-terminal --` |
| virsh / timeout | `virsh` / 10 s | |
| Notifications | stops, crashes, pauses | optionally starts too |

## How it works

The QML part runs `contents/code/kvm_status.py`, which calls, for each connection in parallel,
`virsh domstats --raw` (state, vCPUs, memory, disks, CPU time, traffic) and `virsh list --autostart`, then
`virsh domifaddr` for running machines (DHCP lease, then guest agent, then ARP). CPU % and throughput are computed
from the difference to the previous refresh, kept with the notification state in `~/.cache/kvm-plasmoid/`.
Actions run `virsh start|shutdown|reboot|suspend|resume|destroy|autostart`. Nothing else is changed.

## Development

```sh
python3 -m unittest discover -s tests   # helper tests (use tools/demo-virsh, a fake virsh)
tools/i18n.py extract && tools/i18n.py update && tools/i18n.py check   # translations
tools/install.sh                        # install / upgrade for the current user
plasmawindowed io.github.spidero.kvmvirtualmachines   # run in a window
tools/build.sh                          # dist/kvm-virtual-machines-<version>.plasmoid
```

To try the UI without real machines, set *virsh* in the settings to the absolute path of `tools/demo-virsh` and add
the connection `qemu+ssh://admin@homelab/system`.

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
