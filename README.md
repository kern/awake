<p align="center">
  <img src="docs/icon.png" width="128" alt="Awake icon: an open eye">
</p>

<h1 align="center">Awake</h1>

<p align="center">
  <a href="https://github.com/kern/awake/actions/workflows/ci.yml"><img src="https://github.com/kern/awake/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
</p>

<p align="center">
  A menu bar switch that keeps your MacBook running, even with the lid closed.
</p>

<p align="center">
  <img src="docs/panel.png" width="342" alt="Awake's panel, with switches for keeping the Mac awake, opening at login and low battery">
</p>

Click the eye and your Mac stays up: agents, downloads, builds and network connections keep going while the screen turns off. Click again and it sleeps normally.

- **Works with the lid closed**, on battery or power, with no monitor attached.
- **Keeps computer use working.** With the lid closed, a virtual display gives agents a screen to see and click.
- **Cleans up after itself.** Quitting, crashing or force-quitting restores normal sleep.
- **Stays out of the way.** Menu bar only, with no Dock icon.

## Install

Requires macOS 14 or later and the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/kern/awake.git
cd awake
make install
```

This builds Awake, copies it to `/Applications` and opens it.

The first time you turn it on, macOS asks for an admin password. See [Permissions](#permissions) for what that allows.

## Use

| Action | Result |
| --- | --- |
| Click the eye | Turn Awake on (open eye) or off (closed eye) |
| Right-click or Control-click | Open the settings panel |

The panel has two settings:

- **Open at login** starts Awake when you log in. It comes back on if it was on when it last quit.
- **Turn off at 10% battery** lets the Mac sleep before an unplugged battery runs out. On by default.

### Screen lock

Awake can't override the macOS lock screen, and a locked Mac blocks computer use. In **System Settings > Lock Screen**, set "Require password after screen saver begins or display is turned off" to **Never**. The panel warns you if this needs changing.

With that setting, anyone who opens the lid can use your Mac.

> [!WARNING]
> A closed laptop under load can get hot. Don't leave Awake on in a bag.

## How it works

| Situation | What Awake does |
| --- | --- |
| On | Runs `pmset -a disablesleep 1`, because ordinary power assertions don't cover closing the lid |
| Lid open | Leaves the display alone, so it turns off on its usual timer |
| Lid closed, no monitor | Creates a virtual display the size of the built-in screen and keeps the session active |
| Lid closed, monitor attached | Uses the monitor, with no virtual display |
| Off, quit or crashed | Runs `pmset -a disablesleep 0` |

A small helper shell handles the last row. It waits on a pipe held by Awake, and the pipe closes however the app exits.

The virtual display uses `CGVirtualDisplay`, a private Apple API that a macOS update could break.

### Permissions

`pmset disablesleep` needs root. Rather than ask for a password every time, Awake installs one rule in `/etc/sudoers.d/awake`. It lets your user account run exactly these commands without a password:

```
/usr/bin/pmset -a disablesleep 0
/usr/bin/pmset -a disablesleep 1
```

## Troubleshooting

**The Mac won't sleep after a power loss or hard shutdown.** The setting can survive if Awake had no chance to clean up. Open Awake and turn it on, then off, or run:

```sh
sudo pmset -a disablesleep 0
```

**Check whether sleep is disabled right now:**

```sh
ioreg -r -c IOPMrootDomain -d 1 | grep SleepDisabled
```

**Check that it stays awake with the lid closed.** Run this, close the lid for a few minutes, then look for gaps in the times:

```sh
while true; do date; sleep 5; done | tee ~/awake-test.log
```

## Uninstall

Turn off **Open at login** first, then:

```sh
make uninstall
```

This removes the app and its sudo rule.

## Development

```sh
make         # build build/Awake.app
make test    # run the tests, using a fake pmset
make clean   # remove build output
```

| File | Purpose |
| --- | --- |
| `Sources/AwakeApp.swift` | Menu bar item and panel |
| `Sources/AwakeModel.swift` | On/off state, lid, monitor and battery events |
| `Sources/SleepLock.swift` | Sleep setting, admin setup and crash cleanup |
| `Sources/Policy.swift` | Battery and virtual display decisions |
| `Sources/VirtualDisplay.swift` | Virtual display for lid-closed use |
| `Sources/PanelView.swift` | Settings panel |
| `Sources/EyeIcon.swift` | Menu bar and app icon artwork |
| `scripts/make-icon/main.swift` | Generates the app icon |

## See also

Awake is one of four menu bar apps made for [@kern](https://github.com/kern)'s home desk setup. They look and work alike:

| App | What it does |
| --- | --- |
| [Alight](https://github.com/kern/alight) | Turns Elgato lights on when your camera does |
| [Abuzz](https://github.com/kern/abuzz) | Keeps your speakers from falling asleep |
| [Assort](https://github.com/kern/assort) | Sorts your Desktop, Downloads and screenshots into topic folders |

The rest of the setup is in [@kern's dotfiles](https://github.com/kern/dotfiles).

## License

[Apache License 2.0](LICENSE)
