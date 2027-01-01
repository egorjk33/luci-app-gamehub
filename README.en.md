![Game Hub · OpenWrt / LuCI](docs/assets/header.svg)

[Русский](README.md) · **English** · [Preview 1.3.3](https://github.com/egorjk33/luci-app-gamehub/releases/tag/v1.3.3) · [Stable 1.3.1](https://github.com/egorjk33/luci-app-gamehub/releases/tag/v1.3.1)

**Preview 1.3.3.** The optional background mode tries the regular WAN path first. Retry in CS2 after a timeout to advance through GT1–GT4. Auto detection with this mode persists across boots. Chrome Bridge 1.2 can select a shared router VPN country via an authenticated Game Hub tab. The combined updater lives in addons/desktop-update in the full repository.

[Combined updater](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.3/GameHub-1.3.3-Update.ps1) · [Chrome extension](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.3/GameHub-Bridge.zip) · [All downloads](https://github.com/egorjk33/luci-app-gamehub/tree/downloads/v1.3.3)

The combined updater is for an existing 1.3.2 installation with Premium and the router proxy. The optional VPN binaries target mipsel_24kc routers with a configured pzawg interface. Bridge expects 192.168.1.1. Changing the VPN country affects the shared Wi-Fi network and every profile using that router proxy.

**Game Hub** adds a Russian-language dashboard to LuCI for one IPv4 gaming PC. It manages CS2 connections, Zapret2 profiles and component updates on the router. You can close PowerShell and the browser after setup.

[![Game Hub dashboard with sample data](docs/assets/dashboard.png)](docs/assets/overview.png)

## Before you install

Use official OpenWrt 24.10.x or 25.12.x with firewall4, root SSH access on your LAN, and a Windows PC with PowerShell 5.1 or later and OpenSSH. The router needs HTTPS access to GitHub and its matching package feeds. Back up your router first.

The installer needs at least 60,000 KiB of available RAM, 39,000 KiB in `/tmp` and 6,500 KiB on the writable overlay before packages. Allow extra space for dependencies. The installer can install LuCI, replace ip-tiny with ip-full, reload rpcd and enable cron.

The PS1 downloads Zapret2 and proprietary Tachyon Core from their respective maintainers. **Review the [Tachyon Core license](https://github.com/Dushnilin/tachyon-core/blob/v0.7.7/LICENSE) before installation.** The release does not bundle either executable. The license for Game Hub does not cover the separate programs.

## Install 1.3.3

[Windows installer](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.3/OpenWrt-GameHub-1.3.3-Portable.ps1) · [Full ZIP with source](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.3/GameHub-1.3.3-Portable.zip) · [SHA-256 checksums](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.3/SHA256SUMS)

Copy the PS1 from the ZIP’s `GameHub/dist` directory to Downloads, or build it with `python3 build.py`. Verify the SHA256SUMS supplied with this build. To upgrade an unmodified 1.3.1 or 1.3.2 Portable or supported personal USB edition, stop GT and use `-Action Upgrade` with the installation command below. Use `-Action Rollback` to restore your previous version. Zapret can stay running during either operation.

```powershell
$file = "$env:USERPROFILE\Downloads\OpenWrt-GameHub-1.3.3-Portable.ps1"
Get-FileHash $file -Algorithm SHA256
```

Replace the router address if needed. Verify the SSH host key on first use. Check the plan first, then run the second command if it looks correct.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $file -Router 192.168.1.1 -Action Check
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $file -Router 192.168.1.1
```

After `HUB-OK-install`, open **LuCI → Services → Game Hub**. Reserve the gaming PC's IPv4 address in DHCP. A fresh installation starts with GT and Zapret off. The direct-first mode with automatic server selection persists across reboots when enabled.

| Option | Use |
| --- | --- |
| `-ClientIP 192.168.1.50` | Select a PC on a directly attached LAN instead of the SSH client. |
| `-Port 2222` | Change the SSH port from 22. |
| `-Lan br-lan -Wan pppoe-wan` | Override the Linux network devices. |
| `-Storage /mnt/usb` | Use a mounted writable ext4 partition. No formatting is performed. |
| `-Storage auto` | Use internal storage when at least 24,000 KiB remain after dependencies. Otherwise use RAM and download the GT core again on first use after reboot. |
| `-Action Rebind -ClientIP 192.168.1.50` | Change the PC and re-detect interfaces. |
| `-Action Remove` | Remove the app, its settings and scheduled job. System dependencies remain. |

Stop GT and Zapret and wait for updates to finish before changing the PC or removing Game Hub. Rebind and Remove require the Portable edition.

## Dashboard

- **CS2 / FACEIT** — enable GT rotation in **Авто** before connecting. **Вручную** accepts a public IPv4 address and UDP port, without a password. Detection is heuristic. Server availability and latency depend on your network.
- **Запрет** — choose the default profile or one of 24 Flowseal adaptations and click **Применить**. Game Filter and IPSet start disabled. WAN traffic totals include all devices.
- **Обновления** — compatible third-party updates run on Sundays at 04:17 router time. Choose **Только проверять** to check only or **Вручную** for manual updates. **Вернуть исходные версии** restores bundled defaults and selects check-only mode. Firmware and the dashboard itself are excluded.

The portable build has been tested on virtual x86-64 OpenWrt 24.10.8 and 25.12.7 using preinstalled dependencies and local release archives. MIPSel configuration checks also ran under emulation. Physical hardware and live matches have not been verified for this build.

## Development and licensing

Run `python3 build.py` with Python 3.10+ to generate the PS1 in `dist/`. Run `python3 tests/check.py` on Linux for offline tests. See [developer notes](docs/development.md), [security](SECURITY.md) and [third-party notices](THIRD_PARTY.md) in Russian.

Game Hub by [egorjk33](https://github.com/egorjk33), developed with assistance from OpenAI Codex. Original code is licensed under [GPL-3.0-only](LICENSE). Third-party licenses apply separately.
