<p align="center">
  <img src="https://raw.githubusercontent.com/homielab/mountmate/main/docs/assets/icon.png" alt="MountMate icon" width="128" height="128" />
</p>

<h1 align="center">MountMate</h1>

<p align="center">
  <b>Mount, unmount and eject external drives and network shares from the macOS menu bar.</b>
</p>

<p align="center">
  <a href="https://github.com/homielab/mountmate/releases"><img src="https://img.shields.io/github/v/release/homielab/mountmate?label=release&style=flat-square" alt="Latest release" /></a>
  <a href="https://github.com/homielab/mountmate/releases"><img src="https://img.shields.io/github/downloads/homielab/mountmate/total?style=flat-square" alt="Downloads" /></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-black?style=flat-square" alt="macOS 13+" />
  <a href="https://formulae.brew.sh/cask/mountmate"><img src="https://img.shields.io/badge/homebrew-mountmate-blue?style=flat-square" alt="Homebrew" /></a>
  <a href="https://github.com/homielab/mountmate/actions/workflows/release.yml"><img src="https://github.com/homielab/mountmate/actions/workflows/release.yml/badge.svg" alt="Release" /></a>
</p>

<p align="center">
  <a href="https://github.com/homielab/mountmate/releases">Download</a> ·
  <a href="FEATURES.md">Features</a> ·
  <a href="#troubleshooting">Troubleshooting</a> ·
  <a href="README-vi.md">Tiếng Việt</a>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/homielab/mountmate/main/docs/screenshots/light.png" width="300" alt="MountMate in light mode" />
  <img src="https://raw.githubusercontent.com/homielab/mountmate/main/docs/screenshots/dark.png" width="300" alt="MountMate in dark mode" />
</p>

## Why MountMate

macOS mounts a drive when you plug it in, but gives you no easy way to mount it again after you unmount it. A spinning HDD left plugged in also wakes up for Finder and Spotlight, with noise, slowdowns and wasted energy.

MountMate fixes that with one click from the menu bar: no Terminal, no Disk Utility. It suits backup drives, disks you only need now and then, and network shares that drop and need reconnecting.

![MountMate settings and popover](https://raw.githubusercontent.com/homielab/mountmate/main/docs/screenshots/light-full.png)

## Features

- **One-click control**: mount, unmount, mount read-only and force eject any external drive.
- **Free space at a glance** for drives and mounted network shares.
- **Bulk actions**: Unmount All, Mount All and Eject All External Disks from the popover or global keyboard shortcuts; Mount and Unmount All Network Shares have their own shortcuts.
- **Automatic unmount** when the Mac sleeps, the screen locks or a disk sits idle, and mount again on wake or unlock.
- **Block auto-mount** of USB disks at plug-in or login, optionally at startup too (`/etc/fstab`).
- **Custom mount points** for volumes and network shares.
- **Encrypted drives**: unlock APFS volumes and encrypted Mac OS Extended drives, optionally saving the password in the Keychain.
- **Network shares**: auto-mount SMB, NFS and WebDAV (Nextcloud, Synology) at login, with Keep Alive to reconnect when they drop. Existing AFP shares still work, with a deprecation notice.
- **Health warnings**: "Almost full" and SMART alerts, plus optional notifications.
- **Your list, your way**: ignore, protect or pin volumes, show Apple RAID as one disk, choose what the popover lists.
- **Automation**: thirteen Shortcuts actions (also Spotlight, Siri and Automator) that pass mount points and mount state to the next step.
- **Native and light**: no Electron, 7 languages, keyboard and VoiceOver support; the only dependency is Sparkle for updates.

See [FEATURES.md](FEATURES.md) for details on each one.

## Installation

Requires **macOS 13 Ventura** or later.

**Homebrew**

```bash
brew install mountmate
```

**Manual**: download the latest [`.dmg`](https://github.com/homielab/mountmate/releases), open it, drag `MountMate.app` to **Applications** and launch it from there.

**First launch**

- If macOS warns about an unidentified developer, open **System Settings → Privacy & Security → Open Anyway**.
- Stay online so macOS can verify the app. Sparkle installs later updates (**Settings → About & Updates**).
- MountMate asks for your administrator password only to edit `/etc/fstab` (Also Block at Startup, custom mount points). Grant **Full Disk Access** (System Settings → Privacy & Security) to let it read volumes in protected folders.

## Privacy

MountMate runs entirely offline on native macOS APIs and command-line tools.

- No tracking or analytics.
- No network access except Sparkle's update check.
- No access to your files.
- No root process: admin rights are requested only to write `/etc/fstab`.

## Troubleshooting

### Network share errors

When an SMB or AFP share fails to mount, MountMate names the cause, what to check, and the original error code (for example `Error code: 80 (EAUTH)`). Include that line when you report a problem.

| Error | Meaning | What to do |
| --- | --- | --- |
| `EAUTH` | Authentication failed | Check the username and password. For a Windows domain account use `DOMAIN\user` or `user@domain` (`DOMAIN;user` also works). |
| `EACCES` | Access denied | The server refused this account for the share. Check its permissions; if it started after a server update, ask whether the server still accepts SMB 2/3 with NTLMv2. |
| `ENETFSPWDNEEDSCHANGE`, `ENETFSPWDPOLICY`, `ENETFSACCOUNTRESTRICTED` | Password expired, policy or account restricted | Fix the account on the server. |
| `ENETFSNOAUTHMECHSUPP`, `ENETFSNOPROTOVERSSUPP` | No supported sign-in method or protocol | The server must allow NTLMv2/Kerberos and SMB 2 or 3. |
| `ENOENT`, `ECONNREFUSED`, `EHOSTUNREACH` | Share not found, connection refused, server unreachable | Check the share name, that file sharing is on, and the network. |

### Sending logs

Reproduce the problem, open **Settings → General → Logs**, click **Copy Diagnostics** and paste the result into your issue. The report contains the MountMate and macOS versions, your on/off settings and the last hour of MountMate's log. It contains no passwords, paths, or disk and share names, only counts (disks by connection and file system, disks with a failing SMART status, volumes almost full).

<details>
<summary>Collect logs from Terminal instead</summary>

MountMate logs to the macOS unified log under the subsystem `com.homielab.mountmate`, with one category per area (`drive`, `network`, `keepAlive`, `persistence`, `mounter`, `hotkey`, `shell`, `app`).

Save the last hour and attach `mountmate.log` to your issue:

```bash
log show --predicate 'subsystem == "com.homielab.mountmate"' --last 1h --info > ~/Desktop/mountmate.log
```

Watch live while you mount or unmount:

```bash
log stream --predicate 'subsystem == "com.homielab.mountmate"' --level info
```

You can also filter on the same subsystem in Console.app. Passwords are never logged; share names, volume names, paths and error details appear as `<private>`.

</details>

## Contributing

Bug reports and ideas are welcome: [open an issue](https://github.com/homielab/mountmate/issues) (the form asks for the error code and a log). Pull requests too; see [CONTRIBUTING.md](CONTRIBUTING.md) for conventions and [DEVELOPMENT.md](DEVELOPMENT.md) for build, tests, architecture and releases.

## Support

If MountMate saves you time, consider supporting its development:

[![Support on Ko-fi](https://ko-fi.com/img/githubbutton_sm.svg)](https://ko-fi.com/homielab)

## License

[MIT](LICENSE) © HomieLab
