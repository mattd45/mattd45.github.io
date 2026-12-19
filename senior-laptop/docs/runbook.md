# Runbook

Authored in the cloud; everything under "Device checklist" must be done on the laptop or with her.
See the plan (`docs/superpowers/plans/2026-11-03-secure-senior-workstation.md`) for the numbered tasks.

## Device checklist (device-pending)
- [ ] Task 1: purchase checks, BIOS update/password, wipe Windows, install Debian (LUKS2 + btrfs), TPM unlock spike; record OS, kernel, Wi-Fi chip, RAM here.
- [ ] Task 1 step 3, purchase checklist: photos of the laptop with the serial matching the box; powers on; keyboard, USB ports and Wi-Fi work; battery holds charge; no BIOS password or locks; confirm the spare RAM slot; pay cash on collection.
- [ ] Task 1b: observe her (habits, text size, pointer speed, her name); show her a picture of Home and check where she'd click; update `docs/ux-spec.md`.
- [ ] Task 2: run `provision.sh --only 01`, `verify/run.sh --only 01`; confirm the `greetd` package exists on the chosen Debian; reboot and confirm auto-login with no login screen; snapshot rollback test (install a package, `snapper rollback`, reboot) and write the boot-fallback steps here.
- [ ] Task 3: Wi-Fi saved and joins on its own; `verify --only 02,03`; Tailscale apt URLs from memory (check against tailscale.com docs); RustDesk spike (unattended screen access over the tailnet; set `RUSTDESK_DEB`); admin `tailscale ssh` from another machine.
- [ ] Task 4: `verify --only 04`; `lynis audit system` baseline score; confirm Firefox runs from a noexec `/home`; confirm `/home` is a btrfs subvolume `@home` (fstab line assumes it).
- [ ] Task 5: `about:policies` shows the policies (which of `/etc/firefox/policies` or the `distribution` dir is read); uBlock filter-list IDs; sign in to Gmail, Docs and Facebook as grandma and extend `browser/allowlist.txt` for every blocked domain; confirm what Firefox's built-in "Blocked Page" looks like to her; run Firefox a week in AppArmor complain mode, review with `aa-logprof`, then enforce.
- [ ] Task 6: `verify --only 06` (EICAR through ClamAV; delete `~grandma/Downloads/clean-check.pdf` afterwards); `free -m` with Firefox and clamd running; real Firefox download lands in quarantine then Downloads.
- [ ] Task 7: shell has only been syntax-checked (GTK cannot load in the build container): run it on the laptop, click every tile and bar button by mouse, confirm a double-click opens one window, Back/Print (wtype) and Volume (wpctl) work, Turn off asks once, toasts appear (spool, offline, printer, new device); confirm sway `nop` binds really stop Ctrl+W/Ctrl+Q/F11; confirm xkb layout `gb` matches her keyboard; confirm the `internal:` tiles and Downloads viewer open a PDF via `file://`.
- [ ] Task 8: identify the printer (make/model, `lsusb`, `driverless`, `lpinfo -v`) and pick the driver per spec 6.7; plug in her mouse, keyboard and printer, then run `provision.sh --only 08`; `verify --only 08,09`; printed test page; a spare USB stick must not mount; an unknown USB mouse must be blocked and the shell must toast "A new device was blocked" (the `usbguard watch` output format is from memory: check `usb_blocked_flag` fires). Admin recovery: `usbguard list-devices -b`, `usbguard allow-device <id> -p`. Replacing her mouse later means re-running step 08 with it plugged in.
- [ ] Task 9: create a healthchecks.io check (5-minute period, ~15-minute grace, email to the admin) and put its URL in `config.env`; `verify --only 10`; `senior-laptop-alert "test"` reaches the admin; Wi-Fi off for 15 minutes raises the alert and turning it back on clears it; confirm a stopped `clamav-daemon` triggers an OnFailure alert.

## Bring-up log (laptop-bringup branch, 2026-12-19)
- **Hardware:** Lenovo IdeaPad 3 15IAU7 (type 82RK, BIOS JKCN52WW), Intel Core i3-1215U, 4 GB RAM (3.6 GiB usable; spare slot not yet checked, 8 GB wanted), 256 GB NVMe, Wi-Fi Realtek RTL8852BE (`rtw89_8852be`, works; needs the airplane/Fn state clear), built-in keyboard (i8042) and touchpad (I2C) are not USB. Internal USB: webcam (174f:2465) and Bluetooth (0bda:4853), both blocked by USBGuard.
- **OS:** Debian 13 trixie, kernel 6.12.122+deb13-amd64, UEFI, btrfs: `@rootfs` (installer) + `@home` (created by hand after install, fstab `subvol=@home`), no swap partition (zram), no disk encryption (TPM spike skipped by owner ruling). Installer user `setup` (the installer reserves `admin`); the kit creates `admin`.
- **Installer notes:** the Debian installer cannot create btrfs subvolumes: make `@home` after install (mount subvolid=5, `btrfs subvolume create @home`, copy /home, fstab line, mount). The installed system had wpa_supplicant but NO DHCP client and NetworkManager absent, and `/etc/network/interfaces` listed wlp2s0, which makes NetworkManager treat it as unmanaged: reduce that file to loopback, install network-manager, then run script 02.
- **Stages run and passing on the device:** 01, 03, 04, 05, 06 (EICAR caught, clean PDF delivered), 07 (one Home window after the getty@tty1 fix), 08 (NO_PRINTER=1, USBGuard enforcing), 09; verify 01,03,04,05,06,07,08,09,10 PASS. Script 10 run: LAN SSH is off, remote admin is Tailscale SSH only (tested from the desktop with no key). Full `verify/run.sh` PASS 01-11 and 99 after a reboot; Lynis hardening index 80 (target 80). Remote login: `ssh admin@100.95.228.47` (or `tailscale ssh admin@senior-laptop` where supported); `sudo` as admin needs the admin password, which the owner must set at the laptop.
- **SSH from the desktop:** key `~/.ssh/id_ed25519_senior_laptop` (dedicated). SSH stays on until `provision.sh --only 10` (decisions.md B1). Tailscale node `senior-laptop` joined the owner's tailnet.
- **Conservation Mode:** verified on the device: `VPC2004:00/conservation_mode` reads 1 after boot.
- **Still to remove at the end:** the temporary `setup` account and `/etc/sudoers.d/90-setup-temp`.
- Tests on the hardened laptop: `/tmp` is noexec after script 04, so run `TMPDIR=/var/tmp/pt python3 -m pytest` (create it 1777) or six tests that run fake scripts fail. Run the kit as `bash provision.sh` / `bash verify/run.sh` (the `/home` mount is noexec).
- Bench vs her house: bench has NO_PRINTER=1 and no WIFI_SSID; at her house set WIFI_SSID/PSK, plug the printer in, set NO_PRINTER=0 and re-run `provision.sh --only 02,08`.

## Order of work
Buy and inspect (Task 1) -> install Debian, set BIOS password -> `provision.sh` (scripts 01-09) -> `verify/run.sh` -> sign in and tune the allow-list (Task 5) -> printer and USBGuard (Task 8, with her devices plugged in) -> audit (below) -> usability test (below) -> delivery (below).

## Google and Facebook account security (Task 10 step 1)
- Turn on 2-step verification for her Google and Facebook accounts; keep the backup codes and recovery email/phone with the administrator (never in this repo).
- Add the administrator as a recovery contact where the service allows it; check "recent security activity" on both accounts.

## Audit (Task 10 step 3)
1. On the laptop: `sudo lynis audit system`; record the hardening index (target >= 80) and fix or justify each high finding. `verify/checks/99-acceptance.sh` repeats this check.
2. From another machine on her network, boot a Kali live USB and run `nmap -p- <laptop LAN IP>` and, over Tailscale, `nmap -p- <laptop tailnet IP>`; expected: no open TCP ports (the tailnet shows only what Tailscale offers). Also `nmap -sU --top-ports 100 <laptop LAN IP>` and note any open UDP port.
3. Run an OpenSCAP scan with the closest available profile and record the findings here.

## Manual acceptance (spec section 9)
| Test | Result |
|---|---|
| Install a package, open a terminal, reach settings: all impossible | |
| A non-allow-listed site shows the blocked page; a fullscreen fake-alert page is blocked | |
| Unknown USB stick ignored; printer works; unknown USB mouse blocked with a message | |
| EICAR caught; clean PDF delivered; scanner stopped leaves files held with a message | |
| Firefox cannot read files outside Downloads (check `dmesg`/AppArmor log) | |
| Snapshot rollback works; rebuild from scripts and the golden image succeeds | |
| After a reboot: Home loads, Tailscale SSH and screen access work | |

## Admin recovery (consoles are masked)
- **Remote:** `tailscale ssh admin@senior-laptop`. If her Wi-Fi fails, turn on the phone hotspot saved as `HOTSPOT_SSID`; the laptop joins it and you can fix her Wi-Fi remotely (`nmcli`).
- **Local (no network at all):** BIOS password, then at boot hold Shift for GRUB, press `e`, append `init=/bin/bash` to the `linux` line, boot, `mount -o remount,rw /`, fix the problem, `exec /sbin/init`. (Root is locked, so rescue mode will not work; this is deliberate.)
- **Blocked mouse/keyboard:** `usbguard list-devices -b`, then `usbguard allow-device <id> -p`.
- **Rollback:** `snapper list`, `snapper rollback <number>`, reboot.

## Rebuild and golden image (Task 10 step 5)
After a clean install: `provision.sh`, `verify/run.sh`, then take an image of the disk (for example with `dd` or Clonezilla from a live USB) and store it off the laptop. Time a rebuild from the runbook; target under one hour.

## Usability test with her (spec 7.3)
1. Give one sentence of introduction ("Press the big button for what you want, and press Home to start again") and the printed card.
2. Ask her to: read an email, open Facebook, write a letter and print it, open a downloaded file, find Help, turn it off. Do not help.
3. Record per task: done unaided / needed a hint / failed, and what she said. Fix wording, sizes or flow and repeat until she does all of them unaided. Check again after one week.

## Delivery (Task 10b)
**Before delivery (on the bench)**
1. Collect: her home Wi-Fi name and password, Gmail and Facebook logins and a way to receive 2-step codes, her printer (or its model), and a list of files on her old Windows computer.
2. Sign in to Gmail, Docs and Facebook in the kiosk profiles as grandma; turn on 2-step verification; reboot and confirm the sessions persist and every screen she will see is covered by the allow-list.
3. Upload her documents and photos from the old computer to Google Drive; leave the old computer untouched until she is comfortable.
4. Install and test her printer (or its replacement) with real prints from Docs and Gmail.
5. Burn-in: 48 hours with the health-check on; no alerts, Conservation Mode on, one update cycle completed with a snapshot.

**Delivery day**
6. Place it, plug it in, press power: Home appears and it joins her Wi-Fi (if not, use the hotspot fallback). Confirm remote access, print a test page, give the one-sentence introduction and leave the printed card (`docs/printed-card.md`).

**One week later**
7. Remote check-in and a phone call; fix anything she stumbled on.

## After the code review (read before first boot on the laptop)
- **Check Home from inside an app.** The bottom bar is drawn on the overlay layer so it stays visible over fullscreen Firefox (it covers roughly the bottom 84px of the page). On the laptop open Gmail, Facebook and Docs and click Home, Back, Print and Help from inside each. If the bar is not visible over a kiosk window, stop Firefox going fullscreen with a sway rule instead.
- **Tailscale key expiry:** in the Tailscale admin console choose "Disable key expiry" for this device (node keys otherwise expire after about 180 days and you silently lose remote access while the heartbeat still passes).
- **Snapshot rollback on Debian:** Debian's btrfs install mounts root with an explicit `subvol=@rootfs`, which can make `snapper rollback` change nothing. Test it as part of Task 2. If it does nothing, roll back by hand: from GRUB press `e`, change `rootflags=subvol=@rootfs` to `rootflags=subvol=<snapshot path>`, boot, confirm, then make that permanent.
- **`/home` layout:** the hardening step only adds `noexec,nosuid,nodev` to the existing `/home` entry and refuses to run if there is none; it never replaces your layout.
- **Running some steps:** `provision.sh --only 04,05` and `verify/run.sh --only 08,09` take comma-separated numbers; a number that matches nothing is an error.
- **Replacing her mouse, keyboard or printer:** plug it in and re-run `provision.sh --only 08` (port moves no longer count as new devices; a multifunction printer is accepted). A blocked device now shows the "new device was blocked" message for any kind of device, and the message clears when you allow the device.
- **PDF downloads:** Firefox is told to save PDFs instead of opening them from the quarantine folder; confirm on the laptop that a Gmail PDF attachment ends up in My Downloads and opens from there.
- **Virus signatures:** the airlock holds every file (and tells you) if signatures are older than three days; confirm `freshclam` runs and `AlertExceedsMax yes` is in `/etc/clamav/clamd.conf`.
