[![GitHub Downloads - All Releases](https://img.shields.io/github/downloads/asheroto/Uninstall-SentinelOne/total?label=release%20downloads)](https://github.com/asheroto/Uninstall-SentinelOne/releases)
[![Release](https://img.shields.io/github/v/release/asheroto/Uninstall-SentinelOne)](https://github.com/asheroto/Uninstall-SentinelOne/releases)
[![GitHub Release Date - Published_At](https://img.shields.io/github/release-date/asheroto/Uninstall-SentinelOne)](https://github.com/asheroto/Uninstall-SentinelOne/releases)

[![GitHub Sponsor](https://img.shields.io/github/sponsors/asheroto?label=Sponsor&logo=GitHub)](https://github.com/sponsors/asheroto?frequency=one-time&sponsor=asheroto)
<a href="https://ko-fi.com/asheroto"><img src="https://ko-fi.com/img/githubbutton_sm.svg" alt="Ko-Fi Button" height="20px"></a>
<a href="https://www.buymeacoffee.com/asheroto"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me a Coffee" height="40px"></a>

# SentinelOne Offline Uninstaller

Removes SentinelOne from a Windows installation by editing the registry hives and
deleting files directly on the NTFS volume, from a Kali Linux live session, with
Windows shut down.

## When this is needed

This is for machines you administer, when the normal, console-driven uninstall is not
available to you, such as:

- SentinelOne was issued an uninstall command but the agent is stuck and will not
  remove itself, while still blocking changes from inside Windows.
- A former MSP will not cooperate with the incoming one and will not send the uninstall
  command or hand over the uninstall passphrase.
- The management console no longer has the device - the tenant or site was deleted,
  migrated or decommissioned - so there is no way to push an uninstall or retrieve the
  passphrase.
- The uninstall passphrase for a passphrase-protected agent is lost or unknown.
- The agent is corrupted or half-installed and blocks its own reinstall or the
  installation of another EDR.
- A machine was imaged or cloned from a template that still carried the agent, leaving
  an orphaned install the console never knew about.

## Requirements

- 64-bit live USB. Secure Boot off, or a shim-signed image.
- The BitLocker recovery password if the volume is encrypted. To skip typing it,
  run `Suspend-BitLocker -MountPoint C: -RebootCount 0` in Windows before shutting
  down; the volume stays encrypted but unlocks without a password.
- Windows fully shut down with Shift held ("Shut down"), never hibernated.
- Space for the hive backup (roughly 50 to 100 MB). It is written to the live
  session's own home directory, which on a live USB is in RAM and lost at reboot -
  copy it to the USB or another drive if you want to keep it.
- Storage controller in AHCI mode. If the BIOS is set to RAID/RST the drive is not
  visible at all, so switch it to AHCI first and then switch it back before booting
  Windows again, or Windows fails to start with `INACCESSIBLE_BOOT_DEVICE`. A system
  already in AHCI needs no change.

## Usage

1. Fully shut Windows down: hold Shift and click "Shut down". Not Restart, not
   hibernate, not sign out. A normal shutdown with Fast Startup on only hibernates
   the kernel, which leaves the volume dirty - `ntfs-3g` then mounts it read-only and
   the newest registry writes are stranded in the transaction logs. Holding Shift
   forces a true shutdown that closes the volume cleanly.
2. Boot the target machine from a [Kali live USB](https://www.kali.org/get-kali/#kali-live),
   with the BIOS set up as described in [Requirements](#requirements).
3. Open a terminal in the live session, download the script and run it:

   ```sh
   wget -O uninstallsentinelone asheroto.com/uninstallsentinelone
   ```

   ```sh
   bash uninstallsentinelone
   ```

   It installs its own dependencies with `sudo apt`, so the live session needs
   network access.
4. The script lists the available partitions and asks which one is Windows; type
   it (for example `nvme0n1p3`). Pick the NTFS or BitLocker partition that holds
   `Windows\System32\config`. For a BitLocker volume, have the recovery password
   ready.
5. Review the `WILL DELETE` lines, then answer `y` to apply. Anything other than
   `y` leaves the drive untouched.
6. Before booting Windows, undo any BIOS changes you made (AHCI back to RAID/RST,
   Secure Boot back on).
7. Boot Windows and run this in an elevated PowerShell (the script also prints it at
   the end). It clears the Security Center registration, which lives in the WMI
   repository and cannot be reached offline:

   ```powershell
   Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct | Where-Object displayName -eq 'Sentinel Agent' | Remove-CimInstance
   ```

   Then confirm the agent is gone before re-enrolling:
   `Get-Service Sentinel*` returns nothing and `C:\Program Files\SentinelOne` no
   longer exists.

The list of keys, values and folders to remove lives at the top of the script
(`EntireKeys`, `Values`, `MatchKeys`, `Folders`). Most of it was provided by
SentinelOne support for a stuck-agent removal, with a few entries added from
leftovers found on real machines afterward - it is a known removal list, not a
blind guess. Edit those arrays to adjust what is swept; the safety lists below them
refuse to delete anything vital.

## Safety model

- Every edit is made on throwaway copies of the hives in `/tmp`, never on the hives on
  the drive.
- After each delete the script re-reads the copy to confirm the key or value is actually
  gone, and counts anything still there as a failure.
- Only then is the drive touched, and only after the script prints exactly what will
  change and you answer `y`. Anything other than `y` leaves the drive untouched.
- Hives and transaction logs are backed up to the live session's home directory and
  cmp-verified before anything else happens.
- Original hives and logs are preserved as `.old` beside the installed ones. Restoring
  means copying the `.old` files back with the drive offline, or restoring the backup.
- Filter-list cleanup is fatal on error, because a dangling filter driver reference can
  make Windows unbootable.
- A read-only mount is detected and refused with the Fast Startup hint.
- `sync` runs before unmount.

## Why offline from Linux

<details>
<summary>Why not just remove it from Windows, and why Kali</summary>

### Why Linux, and not Windows

**The hives are locked while Windows runs.** `SYSTEM` and `SOFTWARE` are held open by
the kernel with no sharing. `reg load` can mount a copy for some edits, but the services
and drivers being removed are live objects owned by the service control manager, and
pending-delete state plus the SCM's own bookkeeping partially restore them on the next
boot. Offline, the hives are plain files.

**Tamper protection wins in-place.** SentinelOne's self-protection blocks `sc delete`,
driver removal and registry writes even from an elevated shell, and its watchdog
re-registers services and restores keys within seconds. Offline there is no agent
process, no driver loaded, no watchdog.

**The files are in use.** `SentinelAgent.sys`, `SentinelMonitor.sys` and everything
under `Program Files\SentinelOne` are mapped or locked. Offline they are ordinary files
that `rm` can take.

**Real hive editing tools exist only on the Unix side.** `hivex` parses and writes the
binary hive format: delete keys with subkeys, read `ImagePath`, rewrite `REG_MULTI_SZ`
filter lists, commit. Windows ships no command-line equivalent; regedit cannot open an
offline hive, and `reg load` cannot remove keys wholesale or preserve the binary
semantics.

**NTFS writes without a Windows driver, and without NTFS permissions.** `ntfs-3g`
ignores NTFS ACLs and ownership entirely, so files and keys that Windows itself would
refuse to touch - the ones SentinelOne locks down with restrictive permissions - come
off anyway. It also mounts read-write and resolves paths case-insensitively the way
Windows does, so `C:\Program Files\SentinelOne` is found no matter how it is cased on
disk.

**BitLocker.** An encrypted volume is opaque to Linux until it is unlocked. `dislocker`
turns it into a plain block device from the recovery password alone, so `ntfs-3g` can
then mount it read-write.

**Nothing is installed on the host.** A live boot leaves the machine as it was; the only
persistent changes are the ones confirmed at the prompt.

**A running Windows would undo part of the work at next boot** from its own cached
state: services marked for deletion, WMI autologgers, IFEO entries, `FirstBoot\Services`.

### Why Kali specifically

Kali is a live, forensics-oriented Debian that already carries the whole toolchain:
`dislocker`, `ntfs-3g`, `libhivex-bin` (`hivexget`, `hivexregedit`) and
`libwin-hivex-perl` (`Win::Hivex`). A single `apt install` line provides them, the live
session runs root-capable with the storage stack available, and it is built to be run
from removable media.

Any Debian, Ubuntu or Mint live image behaves the same; Kali is simply the least
friction. Fedora and Arch work with the same packages from their own repositories.

### Alternatives, and why they are weaker

- **WinRE / WinPE.** Windows is also not running, so the principle holds, but there is
  no hivex, no ntfs-3g, BitLocker handling is limited to the recovery console, and hive
  editing is restricted to `reg load` / `reg delete` with different semantics.
- **Custom WinPE with tools injected.** Possible, but considerably more setup, and
  WinPE still goes through the Windows NTFS driver, which enforces ACLs. Permission-
  locked files mean reaching for `takeown` / `icacls`, and in practice that does not
  always win - some ACLs refuse even that, which is what pushed this toward Linux,
  where `ntfs-3g` ignores the permission model outright.
- **In place on running Windows.** The obvious first thing to try, and the reason you
  end up here: tamper protection blocks the service, driver, file and registry
  changes, and the watchdog undoes anything that slips through.

</details>

## Known limits

- Registry paths outside `HKLM\SOFTWARE`, `HKLM\SYSTEM` and `HKCR` are rejected.
- Driver files are removed only when the service's `ImagePath` points into
  `system32\drivers`. An image path anywhere else is printed as a `NOTE` and left in
  place, so you can confirm the folder list covers it or remove it by hand.
- Any SentinelOne scheduled tasks and the cached `.msi` under `C:\Windows\Installer`
  are left behind. With the agent files gone they cannot bring it back, so removing
  them is optional cleanup.
- The Security Center registration lives in the WMI repository, not in a hive, so it
  cannot be removed offline. The script prints a PowerShell one-liner to run after the
  first clean boot; until it runs, Windows Security may list a phantom Sentinel Agent
  and leave Defender's antivirus role passive.