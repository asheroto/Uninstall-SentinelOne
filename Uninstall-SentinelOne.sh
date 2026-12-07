#!/bin/bash
# Script designed for Kali Linux
#
# Offline uninstall of SentinelOne from a Windows drive, run from a Linux live USB.
# Windows must be off - not merely signed out, and not Safe Mode, which still loads the
# agent's boot-start driver.
#
# Offline is the whole point. Tamper protection only works while its driver and service
# are running, and while they run they veto every file delete and every registry write.
# Booting another OS removes them from the picture, so the hives become plain files and
# the binaries become ordinary files, and there is nothing left to refuse.
#
# It is not enough to remove most of it, because the agent heals itself on the next
# boot: it re-creates service keys, its WMI autologgers and IFEO entries, and restores
# deleted or renamed binaries from ProgramData. Given anything to start from, or a
# console it can still reach, it puts itself back. So the sweep has to be complete in one
# pass, and the machine stays offline and unenrolled until a clean boot proves it.
#
# The target machine stays offline. The live environment does not: the package index is
# updated and dislocker, ntfs-3g and the hivex tools are installed from the repos, so
# internet access is required before starting.
#
# One thing cannot be reached from here: the Security Center WMI registration lives in
# the WMI repository, not in a hive. The script prints a PowerShell one-liner to run
# after the first clean boot.
#
# Shut down fully before booting the USB - hold Shift and click "Shut down", not Restart
# or hibernate. Fast Startup and hibernate leave the volume dirty, so NTFS mounts
# read-only and the newest writes are still stuck in the transaction logs.
#
# All edits happen on hive copies in /tmp and the drive is only written after y, so a
# typo costs a rerun and nothing else. Exit 0 = applied, 1 = failed or aborted.
set -euo pipefail

# ------------------------------------------------------------------------------
# Items to remove
# ------------------------------------------------------------------------------

# Keys to delete, including all subkeys and values.
# Supported: HKLM\SOFTWARE, HKLM\SYSTEM and HKCR. Paths copied from regedit work.
# CurrentControlSet is mapped to the control set Windows actually boots from.
#
# Services and drivers: list the service key (HKLM\SYSTEM\CurrentControlSet\Services\Name).
# The script then also removes the service from device class filter lists (a deleted
# filter driver still listed there can stop Windows from booting) and deletes its
# .sys file from C:\Windows\System32\drivers.
EntireKeys=(
    'HKEY_CLASSES_ROOT\AppID\{1ECB7470-7BA4-4F64-A41D-BDF1B38DEED8}'
    'HKEY_CLASSES_ROOT\AppID\{4F58E51B-3F2B-4807-AB8C-2A7F143E9C3F}'
    'HKEY_CLASSES_ROOT\AppID\SentinelHelperService'
    'HKEY_CLASSES_ROOT\CLSID\{28B58EFD-EED3-49D0-9AC3-A7A9E39A6303}'
    'HKEY_CLASSES_ROOT\CLSID\{DFE127B0-F72C-40FB-BEF8-9F29CB996B9C}'
    'HKEY_CLASSES_ROOT\Interface\{0420773B-38C3-4300-AD2B-23652FEEE26C}'
    'HKEY_CLASSES_ROOT\Interface\{51821FE8-516B-4BE3-9578-31B2DFAD4042}'
    'HKEY_CLASSES_ROOT\Interface\{8E470FB5-6800-4FF6-8E0A-620F676C912E}'
    'HKEY_CLASSES_ROOT\SentinelAgent'
    'HKEY_CLASSES_ROOT\SentinelHelper'
    'HKEY_CLASSES_ROOT\SentinelOneLog'
    'HKEY_CLASSES_ROOT\TypeLib\{667D5A92-7C14-4687-B20E-A5CF06FEF1AF}'
    'HKEY_CLASSES_ROOT\TypeLib\{BED0DAEE-A8DC-40E6-AAD6-DCA5532B746C}'
    'HKEY_CLASSES_ROOT\WOW6432Node\AppID\{1ECB7470-7BA4-4F64-A41D-BDF1B38DEED8}'
    'HKEY_CLASSES_ROOT\WOW6432Node\AppID\{4F58E51B-3F2B-4807-AB8C-2A7F143E9C3F}'
    'HKEY_CLASSES_ROOT\WOW6432Node\AppID\SentinelHelperService'
    'HKEY_CLASSES_ROOT\WOW6432Node\Interface\{0420773B-38C3-4300-AD2B-23652FEEE26C}'
    'HKEY_CLASSES_ROOT\WOW6432Node\Interface\{51821FE8-516B-4BE3-9578-31B2DFAD4042}'
    'HKEY_CLASSES_ROOT\WOW6432Node\Interface\{8E470FB5-6800-4FF6-8E0A-620F676C912E}'
    'HKEY_CLASSES_ROOT\WOW6432Node\TypeLib\{667D5A92-7C14-4687-B20E-A5CF06FEF1AF}'
    'HKEY_CLASSES_ROOT\WOW6432Node\TypeLib\{BED0DAEE-A8DC-40E6-AAD6-DCA5532B746C}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\AppID\{1ECB7470-7BA4-4F64-A41D-BDF1B38DEED8}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\AppID\{4F58E51B-3F2B-4807-AB8C-2A7F143E9C3F}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\AppID\SentinelHelperService'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\CLSID\{28B58EFD-EED3-49D0-9AC3-A7A9E39A6303}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\CLSID\{DFE127B0-F72C-40FB-BEF8-9F29CB996B9C}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\Interface\{0420773B-38C3-4300-AD2B-23652FEEE26C}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\Interface\{51821FE8-516B-4BE3-9578-31B2DFAD4042}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\Interface\{8E470FB5-6800-4FF6-8E0A-620F676C912E}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\SentinelAgent'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\SentinelHelper'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\SentinelOneLog'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\TypeLib\{667D5A92-7C14-4687-B20E-A5CF06FEF1AF}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\TypeLib\{BED0DAEE-A8DC-40E6-AAD6-DCA5532B746C}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\WOW6432Node\AppID\{1ECB7470-7BA4-4F64-A41D-BDF1B38DEED8}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\WOW6432Node\AppID\{4F58E51B-3F2B-4807-AB8C-2A7F143E9C3F}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\WOW6432Node\AppID\SentinelHelperService'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\WOW6432Node\Interface\{0420773B-38C3-4300-AD2B-23652FEEE26C}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\WOW6432Node\Interface\{51821FE8-516B-4BE3-9578-31B2DFAD4042}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\WOW6432Node\Interface\{8E470FB5-6800-4FF6-8E0A-620F676C912E}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\WOW6432Node\TypeLib\{667D5A92-7C14-4687-B20E-A5CF06FEF1AF}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Classes\WOW6432Node\TypeLib\{BED0DAEE-A8DC-40E6-AAD6-DCA5532B746C}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SentinelAgent.exe'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SentinelCtl.exe'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SentinelHelperService.exe'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SentinelRemediation.exe'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SentinelServiceHost.exe'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SentinelStaticEngine.exe'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SentinelStaticEngineScanner.exe'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Sentinel Labs'
    'HKEY_LOCAL_MACHINE\SOFTWARE\SentinelOneLog'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Classes\AppID\{1ECB7470-7BA4-4F64-A41D-BDF1B38DEED8}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Classes\AppID\{4F58E51B-3F2B-4807-AB8C-2A7F143E9C3F}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Classes\AppID\SentinelHelperService'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Classes\Interface\{0420773B-38C3-4300-AD2B-23652FEEE26C}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Classes\Interface\{51821FE8-516B-4BE3-9578-31B2DFAD4042}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Classes\Interface\{8E470FB5-6800-4FF6-8E0A-620F676C912E}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Classes\TypeLib\{667D5A92-7C14-4687-B20E-A5CF06FEF1AF}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Classes\TypeLib\{BED0DAEE-A8DC-40E6-AAD6-DCA5532B746C}'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Sentinel Labs'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SentinelAgent.exe'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SentinelCtl.exe'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SentinelHelperService.exe'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SentinelRemediation.exe'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SentinelServiceHost.exe'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SentinelStaticEngine.exe'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\SentinelStaticEngineScanner.exe'
    'HKEY_LOCAL_MACHINE\SYSTEM\ControlSet001\Control\WMI\Autologger\SentinelLogger'
    'HKEY_LOCAL_MACHINE\SYSTEM\ControlSet001\Control\WMI\Autologger\SentinelLogSession0'
    'HKEY_LOCAL_MACHINE\SYSTEM\ControlSet001\Control\WMI\Autologger\SentinelStatic'
    'HKEY_LOCAL_MACHINE\SYSTEM\ControlSet001\Services\LogProcessorService'
    'HKEY_LOCAL_MACHINE\SYSTEM\ControlSet001\Services\SentinelAgent'
    'HKEY_LOCAL_MACHINE\SYSTEM\ControlSet001\Services\SentinelHelperService'
    'HKEY_LOCAL_MACHINE\SYSTEM\ControlSet001\Services\SentinelMonitor'
    'HKEY_LOCAL_MACHINE\SYSTEM\ControlSet001\Services\SentinelStaticEngine'
    'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\WMI\Autologger\SentinelLogger'
    'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\WMI\Autologger\SentinelLogSession0'
    'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\WMI\Autologger\SentinelStatic'
    'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\LogProcessorService'
    'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\SentinelAgent'
    'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\SentinelHelperService'
    'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\SentinelMonitor'
    'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\SentinelStaticEngine'
    'HKEY_LOCAL_MACHINE\SYSTEM\Setup\FirstBoot\Services\LogProcessorService'
    'HKEY_LOCAL_MACHINE\SYSTEM\Setup\FirstBoot\Services\SentinelAgent'
    'HKEY_LOCAL_MACHINE\SYSTEM\Setup\FirstBoot\Services\SentinelHelperService'
    'HKEY_LOCAL_MACHINE\SYSTEM\Setup\FirstBoot\Services\SentinelMonitor'
    'HKEY_LOCAL_MACHINE\SYSTEM\Setup\FirstBoot\Services\SentinelStaticEngine'
)

# Single values to delete, written as 'key path|value name'. The key itself is kept.
# Use @ as the value name for the (Default) value.
Values=(
    'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run|Sentinel Agent'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Run|Sentinel Agent'
)

# Keys to delete by looking inside them: every subkey of the parent is read, and any
# subkey whose named value holds the given data is deleted with everything under it.
# Written as 'parent key path|value name|value data'. Names and data are compared
# case-insensitively, the way Windows compares them.
#
# Uninstall and Security Center entries are named after GUIDs and product codes, which
# differ per install, so they cannot be listed as fixed paths.
MatchKeys=(
    'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall|DisplayName|Sentinel Agent'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall|DisplayName|Sentinel Agent'
    'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Security Center\Provider\Av|DISPLAYNAME|Sentinel Agent'
    'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Security Center\Provider\Av|DISPLAYNAME|Sentinel Agent'
)

# Folders to delete, with everything in them. Write them as C:\ paths.
Folders=(
    'C:\ProgramData\Sentinel'
    'C:\Program Files\SentinelOne'
)

# ------------------------------------------------------------------------------
# Safety lists
# ------------------------------------------------------------------------------

# Keys this script refuses to delete, as a guard against a typo wiping something vital.
ProtectedKeys=(
    'SOFTWARE' 'SYSTEM'
    'SOFTWARE\Microsoft' 'SOFTWARE\Microsoft\Windows' 'SOFTWARE\Microsoft\Windows\CurrentVersion'
    'SOFTWARE\Classes' 'SOFTWARE\WOW6432Node' 'SOFTWARE\Policies'
    'SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
    'SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce'
    'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
    'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
    'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32'
    'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'
    'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
    'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\RunOnce'
    'SOFTWARE\Classes\CLSID' 'SOFTWARE\Classes\Interface' 'SOFTWARE\Classes\TypeLib'
    'SOFTWARE\Classes\AppID' 'SOFTWARE\Classes\Directory'
    'SOFTWARE\Classes\Folder' 'SOFTWARE\Classes\Drive'
    'SYSTEM\Select' 'SYSTEM\Setup' 'SYSTEM\MountedDevices'
)
# Every control set and its main branches (ControlSet001, ...\Services, ...).
ProtectedControlSetPattern='^SYSTEM\\CONTROLSET[0-9]+(\\(SERVICES|CONTROL|ENUM|HARDWARE PROFILES))?$'

# Folders where nothing inside may be deleted either (lowercase, relative to C:\).
ProtectedTrees=('windows' 'recovery' 'system volume information' '$recycle.bin')

# Folders this script refuses to delete. Subfolders inside them are allowed.
ProtectedFolders=(
    'program files' 'program files (x86)' 'programdata'
    'program files/common files' 'program files (x86)/common files'
    'programdata/microsoft' 'programdata/microsoft/windows'
    'programdata/microsoft/windows/start menu' 'programdata/microsoft/windows/start menu/programs'
    'users'
)

# Every user profile, and the standard folders in it, are protected.
# Subfolders such as C:\Users\name\AppData\Local\Example are allowed.
ProtectedProfilePattern='^users/[^/]+(/(appdata(/(local|locallow|roaming))?|desktop|documents|downloads|pictures|music|videos|favorites|onedrive[^/]*))?$'

# ------------------------------------------------------------------------------
# Setup and mount
# ------------------------------------------------------------------------------

WindowsPath="/mnt/windows"
DislockerPath="/mnt/dislocker"
Stamp="$(date +%Y%m%d-%H%M%S)"
BackupPath="$HOME/WindowsRegistryBackup-$Stamp"
WorkDir="/tmp/uninstall-$Stamp"
Failures=0
UnmountFailed=0

# Enable automatic time synchronization
sudo timedatectl set-ntp true

# Disable the conflicting Live USB repository
sudo sed -i '/^deb .*file:\/\+run\/live\/medium/s/^/#/' /etc/apt/sources.list

# Wait for time synchronization
for _ in {1..60}; do
    [[ "$(timedatectl show -p NTPSynchronized --value)" == "yes" ]] && break
    sleep 1
done

# Update package index and install utilities
sudo apt update
sudo apt install -y dislocker ntfs-3g libhivex-bin libwin-hivex-perl

# Load storage drivers
sudo modprobe vmd
sudo modprobe nvme
sudo modprobe ahci
sudo udevadm settle

# Echo AHCI mode note
echo "IMPORTANT: The computer's BIOS/UEFI storage mode must be set to AHCI. This script will not work in RAID mode."
echo "           Set it back to RAID/RST afterwards if that is how Windows was installed."

# Create mount directories
sudo mkdir -p "$WindowsPath" "$DislockerPath"

# Detect an existing Windows mount
if mountpoint -q "$WindowsPath"; then
    echo "Windows partition is already mounted."
    findmnt "$WindowsPath"
else
    # Check for Intel RST remapping
    DmesgLog=$(sudo dmesg 2>/dev/null || true)
        if grep -qi 'remapped NVMe devices' <<<"$DmesgLog"; then
        echo "Intel RST remapping detected. Check BIOS storage configuration."
        exit 1
    fi

    # Display available partitions. The Windows volume is the big NTFS or BitLocker
    # one, normally the third partition of the disk. The small vfat EFI partition
    # and the recovery partition are the wrong ones.
    lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS
    echo
    echo "Enter the Windows OS partition, for example nvme0n1p3 or sda3."
    echo "That is the large NTFS (or BitLocker) partition, not the EFI or recovery one."
    read -rp "Windows partition: " Partition
    Partition="${Partition// /}"
    Partition="/dev/${Partition#/dev/}"

    # Verify partition exists
    if [[ ! -b "$Partition" ]]; then
        echo "Invalid partition: $Partition"
        exit 1
    fi

    # Detect filesystem
    FileSystem=$(sudo blkid -s TYPE -o value "$Partition" || true)
    echo "Detected filesystem: ${FileSystem:-unknown}"
    if [[ "${FileSystem,,}" != "ntfs" && "${FileSystem,,}" != "bitlocker" ]]; then
        echo "Expected an NTFS or BitLocker partition, got '${FileSystem:-unknown}'. Check the partition name."
        exit 1
    fi

    # Unlock BitLocker with write access if necessary
    if [[ "${FileSystem,,}" == "bitlocker" ]]; then
        if ! mountpoint -q "$DislockerPath"; then
            # A suspended volume carries a clear key, so try that first and only
            # prompt for the recovery password if it is not there.
            sudo dislocker -V "$Partition" -c -- "$DislockerPath" 2>/dev/null \
                || sudo dislocker -V "$Partition" -p -- "$DislockerPath"
        fi
        Partition="$DislockerPath/dislocker-file"
    fi

    # Mount Windows with write access
    sudo mount -t ntfs-3g -o rw "$Partition" "$WindowsPath"
fi

# Locate registry hives
RegistryPath="$WindowsPath/Windows/System32/config"

if [[ ! -f "$RegistryPath/SYSTEM" || ! -f "$RegistryPath/SOFTWARE" ]]; then
    echo "Required Windows registry hives not found."
    exit 1
fi

# Back up registry hives and transaction logs
mkdir -p "$BackupPath"

for Hive in SYSTEM SOFTWARE SYSTEM.LOG1 SYSTEM.LOG2 SOFTWARE.LOG1 SOFTWARE.LOG2; do
    if [[ -f "$RegistryPath/$Hive" ]]; then
        sudo cp -p "$RegistryPath/$Hive" "$BackupPath/"
        sudo cmp "$RegistryPath/$Hive" "$BackupPath/$Hive"
        echo "Backup verified: $Hive"
    fi
done

echo "Registry backup location: $BackupPath"

# Working copies. All registry edits happen here first.
mkdir -p "$WorkDir"
sudo cp "$RegistryPath/SYSTEM" "$RegistryPath/SOFTWARE" "$WorkDir/"

# The control set Windows boots from, used in place of CurrentControlSet.
Current=$(sudo hivexget "$WorkDir/SYSTEM" '\Select' Current)
Current="${Current##*:}"
Current="${Current//[!0-9]/}"
printf -v ControlSet 'ControlSet%03d' "$((10#$Current))"
echo "Active control set: $ControlSet"

# ------------------------------------------------------------------------------
# Helpers
# ------------------------------------------------------------------------------

fail() { echo "FAIL  $*" >&2; Failures=$((Failures + 1)); }

# Splits a registry path into RegHive (SYSTEM or SOFTWARE) and RegKey (path inside the hive).
parse_reg_path() {
    local p="${1#Computer\\}" root rest="" hive key=""
    p="${p%\\}"
    root="${p%%\\*}"
    [[ "$p" == *\\* ]] && rest="${p#*\\}"
    case "${root^^}" in
        HKEY_LOCAL_MACHINE|HKLM|HKLM:) ;;
        HKEY_CLASSES_ROOT|HKCR|HKCR:) rest="SOFTWARE\\Classes${rest:+\\$rest}" ;;
        *) return 1 ;;
    esac
    hive="${rest%%\\*}"
    [[ "$rest" == *\\* ]] && key="${rest#*\\}"
    case "${hive^^}" in
        SOFTWARE) RegHive=SOFTWARE ;;
        SYSTEM)
            RegHive=SYSTEM
            if [[ "${key^^}" == CURRENTCONTROLSET || "${key^^}" == CURRENTCONTROLSET\\* ]]; then
                key="$ControlSet${key:17}"
            fi
            ;;
        *) return 1 ;;
    esac
    RegKey="$key"
}

is_protected_key() {
    local full="${RegHive}${RegKey:+\\$RegKey}" k
    [[ -z "$RegKey" ]] && return 0
    [[ "${full^^}" =~ $ProtectedControlSetPattern ]] && return 0
    for k in "${ProtectedKeys[@]}"; do
        [[ "${full^^}" == "${k^^}" ]] && return 0
    done
    return 1
}

key_exists()   { sudo hivexget "$1" "\\$2" >/dev/null 2>&1; }
value_exists() { sudo hivexget "$1" "\\$2" "$3" >/dev/null 2>&1; }

# Prints the names of the subkeys of a key whose value Name holds Data, ignoring case.
# Prints nothing if the key or the value is absent.
matching_subkeys() {
    local HiveFile="$1" Key="$2" Name="$3" Data="$4"
    sudo perl - "$HiveFile" "$Key" "$Name" "$Data" <<'PERL'
use strict;
use warnings;
use Win::Hivex;

my ($file, $key, $name, $want) = @ARGV;
my $h = Win::Hivex->open($file);

my $node = $h->root;
for my $part (split /\\/, $key) {
    $node = eval { $h->node_get_child($node, $part) } or exit 0;
}

$want = lc $want;
for my $child ($h->node_children($node)) {
    my $value = eval { $h->node_get_value($child, $name) } or next;
    my $data = eval { $h->value_string($value) };
    next unless defined $data;
    print $h->node_name($child), "\n" if lc($data) eq $want;
}
PERL
}

# Finds a path on the mounted drive ignoring capitalization, the way Windows does.
# Prints the real path, or nothing if it doesn't exist.
resolve_path() {
    local dir="$WindowsPath" part match
    local IFS='/'
    for part in $1; do
        if [[ -e "$dir/$part" ]]; then
            dir="$dir/$part"
        else
            match=$(find "$dir" -mindepth 1 -maxdepth 1 -iname "$part" -print -quit 2>/dev/null || true)
            [[ -z "$match" ]] && return 0
            dir="$match"
        fi
    done
    printf '%s\n' "$dir"
}

is_protected_folder() {
    local lc="${1,,}" t
    for t in "${ProtectedTrees[@]}"; do
        [[ "$lc" == "$t" || "$lc" == "$t"/* ]] && return 0
    done
    for t in "${ProtectedFolders[@]}"; do
        [[ "$lc" == "$t" ]] && return 0
    done
    [[ "$lc" =~ $ProtectedProfilePattern ]]
}

# ------------------------------------------------------------------------------
# Registry changes (on the working copies)
# ------------------------------------------------------------------------------

echo
echo "Registry changes (working copies only):"

DeletedServices=()
DriverFiles=()   # Paths relative to C:\, for example Windows/System32/drivers/x.sys
ServicePattern='^CONTROLSET[0-9]+\\SERVICES\\([^\\]+)$'

# Deletes one key and everything under it, recording services and their driver files.
delete_reg_key() {
    local Path="$1" HiveFile ServiceName DriverFile ImagePath Lower Prefix

    if ! parse_reg_path "$Path"; then fail "$Path (only HKLM\\SOFTWARE, HKLM\\SYSTEM and HKCR are supported)"; return 0; fi
    if is_protected_key; then fail "$Path (protected key, refusing to delete)"; return 0; fi
    HiveFile="$WorkDir/$RegHive"
    if ! key_exists "$HiveFile" "$RegKey"; then echo "OK    $Path (not present)"; return 0; fi

    # For a service key, note the service name and its driver file before the key is gone.
    ServiceName=""
    DriverFile=""
    if [[ "$RegHive" == SYSTEM && "${RegKey^^}" =~ $ServicePattern ]]; then
        ServiceName="${RegKey##*\\}"
        ImagePath=$(sudo hivexget "$HiveFile" "\\$RegKey" ImagePath 2>/dev/null || true)
        ImagePath="${ImagePath//\"/}"
        Lower="${ImagePath,,}"
        for Prefix in '\??\c:\windows\' '\systemroot\' '%systemroot%\' 'c:\windows\' '\windows\'; do
            [[ "$Lower" == "$Prefix"* ]] && Lower="${Lower#"$Prefix"}"
        done
        if [[ "$Lower" =~ ^system32\\drivers\\[^\\]+\.sys$ ]]; then
            DriverFile="Windows/System32/drivers/${Lower##*\\}"
        elif [[ -n "$ImagePath" ]]; then
            # Image path is outside system32\drivers, so it is not auto-removed.
            # Report it; the folder list is expected to cover it (e.g. Program Files\SentinelOne).
            echo "NOTE  $Path image path is outside system32\\drivers: $ImagePath"
            echo "      Not auto-removed - confirm the folder list covers it, or delete it by hand."
        fi
    fi

    printf 'Windows Registry Editor Version 5.00\n\n[-HKEY_LOCAL_MACHINE\\%s\\%s]\n' \
        "$RegHive" "$RegKey" > "$WorkDir/delkey.reg"
    if ! sudo hivexregedit --merge --prefix "HKEY_LOCAL_MACHINE\\$RegHive" "$HiveFile" "$WorkDir/delkey.reg" \
        || key_exists "$HiveFile" "$RegKey"; then
        fail "$Path (key still exists after delete)"
    else
        echo "DEL   $Path"
        [[ -n "$ServiceName" ]] && DeletedServices+=("$ServiceName")
        [[ -n "$DriverFile" ]] && DriverFiles+=("$DriverFile")
    fi
    return 0
}

for Path in "${EntireKeys[@]}"; do
    delete_reg_key "$Path"
done

for Entry in "${Values[@]}"; do
    Path="${Entry%|*}"
    Name="${Entry##*|}"
    Label="$Path -> $Name"
    if ! parse_reg_path "$Path"; then fail "$Label (only HKLM\\SOFTWARE, HKLM\\SYSTEM and HKCR are supported)"; continue; fi
    HiveFile="$WorkDir/$RegHive"
    if ! value_exists "$HiveFile" "$RegKey" "$Name"; then echo "OK    $Label (not present)"; continue; fi

    if [[ "$Name" == "@" ]]; then
        RegLine='@=-'
    else
        Escaped="${Name//\\/\\\\}"
        Escaped="${Escaped//\"/\\\"}"
        RegLine="\"$Escaped\"=-"
    fi
    printf 'Windows Registry Editor Version 5.00\n\n[HKEY_LOCAL_MACHINE\\%s\\%s]\n%s\n' \
        "$RegHive" "$RegKey" "$RegLine" > "$WorkDir/change.reg"

    if ! sudo hivexregedit --merge --prefix "HKEY_LOCAL_MACHINE\\$RegHive" "$HiveFile" "$WorkDir/change.reg" \
        || value_exists "$HiveFile" "$RegKey" "$Name"; then
        fail "$Label (value still exists after delete)"
    else
        echo "DEL   $Label"
    fi
done

# Keys found by content. The parent keys are kept; only the matching subkeys go.
for Entry in "${MatchKeys[@]}"; do
    Parent="${Entry%%|*}"
    Rest="${Entry#*|}"
    Name="${Rest%%|*}"
    Data="${Rest#*|}"
    Label="$Parent ($Name = $Data)"

    if ! parse_reg_path "$Parent"; then fail "$Label (only HKLM\\SOFTWARE, HKLM\\SYSTEM and HKCR are supported)"; continue; fi
    HiveFile="$WorkDir/$RegHive"
    if ! key_exists "$HiveFile" "$RegKey"; then echo "OK    $Label (parent not present)"; continue; fi

    Matches=$(matching_subkeys "$HiveFile" "$RegKey" "$Name" "$Data")
    if [[ -z "$Matches" ]]; then echo "OK    $Label (no match)"; continue; fi

    while IFS= read -r Child; do
        [[ -z "$Child" ]] && continue
        delete_reg_key "HKEY_LOCAL_MACHINE\\$RegHive\\$RegKey\\$Child"
    done <<<"$Matches"
done

# Remove deleted services from device class filter lists (UpperFilters / LowerFilters).
# Windows can fail to boot if a disk or volume class still lists a filter driver that is gone.
if [[ ${#DeletedServices[@]} -gt 0 ]]; then
    if ! sudo perl - "$WorkDir/SYSTEM" "$ControlSet" "${DeletedServices[@]}" <<'PERL'
use strict;
use warnings;
use Win::Hivex;
use Encode qw(encode);

my ($file, $controlSet, @names) = @ARGV;
my %drop = map { lc($_) => 1 } @names;
my $h = Win::Hivex->open($file, write => 1);

# node_get_value croaks instead of returning undef when a value is absent
sub getval {
    my ($node, $name) = @_;
    my $v = eval { $h->node_get_value($node, $name) };
    return $v ? $v : undef;
}

my $classes = $h->root;
for my $part ($controlSet, 'Control', 'Class') {
    my $n = eval { $h->node_get_child($classes, $part) } or die "Key not found: $part\n";
    $classes = $n;
}

my $changed = 0;
for my $class ($h->node_children($classes)) {
    my $nameValue = getval($class, 'Class');
    my $label = $nameValue ? $h->value_string($nameValue) : $h->node_name($class);
    for my $valueName ('UpperFilters', 'LowerFilters') {
        my $value = getval($class, $valueName) or next;
        my ($type) = eval { $h->value_type($value) };
        next unless defined $type && $type == 7;   # REG_MULTI_SZ
        my @old = eval { $h->value_multiple_strings($value) };
        next unless @old;
        my @keep = grep { !$drop{lc $_} } @old;
        next if @keep == @old;
        # MULTI_SZ is each string null-terminated plus a final null; an emptied
        # list still needs two, or hivex gets an odd-length buffer.
        my $data = @keep
            ? encode('UTF-16LE', join('', map { "$_\0" } @keep) . "\0")
            : encode('UTF-16LE', "\0\0");
        $h->node_set_value($class, { key => $valueName, t => 7, value => $data });
        printf "DEL   %s removed from %s class %s\n",
            join(', ', grep { $drop{lc $_} } @old), $label, $valueName;
        $changed++;
    }
}
$h->commit() if $changed;
PERL
    then
        echo "FAIL  Could not clean device class filter lists. Stopping, because installing"
        echo "      a SYSTEM hive with a deleted filter driver still listed can stop Windows from booting."
        echo "      The Windows drive has not been changed."
        exit 1
    fi
fi

# ------------------------------------------------------------------------------
# Folder check (nothing is deleted until confirmed)
# ------------------------------------------------------------------------------

echo
echo "Folders:"
FoldersToDelete=()

for Folder in "${Folders[@]}"; do
    if [[ ! "$Folder" =~ ^[Cc]:\\ ]]; then fail "$Folder (write folders as C:\\ paths)"; continue; fi
    Rel="${Folder:3}"
    Rel="${Rel//\\//}"
    Rel="${Rel%/}"
    if [[ -z "$Rel" || "$Rel" =~ (^|/)\.\.?(/|$) ]]; then fail "$Folder (not a valid folder path)"; continue; fi
    if is_protected_folder "$Rel"; then fail "$Folder (protected folder, refusing to delete)"; continue; fi

    Real=$(resolve_path "$Rel")
    if [[ -z "$Real" ]]; then echo "OK    $Folder (not present)"; continue; fi
    echo "WILL DELETE  $Folder"
    FoldersToDelete+=("$Real")
done

# Driver files of deleted services. Only files directly in System32\drivers are taken.
for Rel in "${DriverFiles[@]}"; do
    Shown="C:\\${Rel//\//\\}"
    Real=$(resolve_path "$Rel")
    if [[ -z "$Real" ]]; then echo "OK    $Shown (not present)"; continue; fi
    echo "WILL DELETE  $Shown"
    FoldersToDelete+=("$Real")
done

# ------------------------------------------------------------------------------
# Apply to the Windows drive
# ------------------------------------------------------------------------------

ChangedHives=()
for Hive in SYSTEM SOFTWARE; do
    sudo cmp -s "$WorkDir/$Hive" "$RegistryPath/$Hive" || ChangedHives+=("$Hive")
done

echo
if [[ ${#ChangedHives[@]} -eq 0 && ${#FoldersToDelete[@]} -eq 0 ]]; then
    echo "Nothing to change on the Windows drive."
    [[ $Failures -gt 0 ]] && { echo "$Failures item(s) failed."; exit 1; }
    exit 0
fi

echo "Registry hives to replace: ${ChangedHives[*]:-none}"
echo "Folders and driver files to delete: ${#FoldersToDelete[@]}"
[[ $Failures -gt 0 ]] && echo "WARNING: $Failures item(s) above failed and will be left as they are."
read -rp "Apply these changes to Windows? (y/N): " Confirm

if [[ "${Confirm,,}" != "y" ]]; then
    echo "Windows drive left unchanged. Edited hive copies are in $WorkDir"
    exit 1
fi

# Verify Windows is mounted with write access
if ! findmnt -n -o OPTIONS "$WindowsPath" | grep -qw rw; then
    echo "Windows partition is read-only. Shut Windows down fully (Shift + Shut down) and try again."
    exit 1
fi

# Check for existing .old files before renaming anything
for Hive in "${ChangedHives[@]}"; do
    for File in "$Hive" "$Hive.LOG1" "$Hive.LOG2"; do
        if [[ -e "$RegistryPath/$File.old" ]]; then
            echo "Existing backup detected: $RegistryPath/$File.old"
            echo "Move it somewhere safe (the full backup is in $BackupPath) and run again."
            exit 1
        fi
    done
done

for Hive in "${ChangedHives[@]}"; do
    # Stage and verify the modified hive
    sudo cp "$WorkDir/$Hive" "$RegistryPath/$Hive.new"
    sudo cmp "$WorkDir/$Hive" "$RegistryPath/$Hive.new"

    # Preserve the original hive and transaction logs. The old logs must not
    # be replayed onto the new hive, so they are renamed too.
    for File in "$Hive" "$Hive.LOG1" "$Hive.LOG2"; do
        if [[ -f "$RegistryPath/$File" ]]; then
            sudo mv "$RegistryPath/$File" "$RegistryPath/$File.old"
            echo "Original preserved: $File.old"
        fi
    done

    # Install and verify the modified hive
    sudo mv "$RegistryPath/$Hive.new" "$RegistryPath/$Hive"
    sudo cmp "$WorkDir/$Hive" "$RegistryPath/$Hive"
    echo "Installed modified hive: $Hive"
done

for Real in "${FoldersToDelete[@]}"; do
    Shown="C:\\$(printf '%s' "${Real#"$WindowsPath"/}" | tr '/' '\\')"
    if sudo rm -rf -- "$Real" && [[ ! -e "$Real" ]]; then
        echo "DEL   $Shown"
    else
        fail "$Shown (still exists after delete)"
    fi
done

# Leave the mount, or umount fails with "target is busy" when the shell's cwd is inside it
cd /

# Flush disk writes
sync

# Unmount Windows, retrying once if something still holds the mount open
if ! sudo umount "$WindowsPath"; then
    echo "Unmount failed - something still has $WindowsPath open."
    sleep 2
    if ! sudo umount "$WindowsPath"; then
        echo "Leave any file manager or shell sitting in $WindowsPath, then run: sudo umount $WindowsPath"
        echo "The changes are already written and flushed; only the unmount is outstanding."
        UnmountFailed=1
    fi
fi

# Unmount BitLocker, if it was used
if [[ $UnmountFailed -eq 0 ]] && mountpoint -q "$DislockerPath"; then
    sudo umount "$DislockerPath" || echo "Could not close the BitLocker mapping; it clears on reboot."
fi

echo
echo "Registry backup: $BackupPath"
if [[ $Failures -gt 0 ]]; then
    echo "$Failures item(s) failed. Check the FAIL lines above."
else
    echo "Done. Windows is ready to reboot."
fi
[[ $UnmountFailed -gt 0 ]] && echo "Note: the Windows volume is still mounted at $WindowsPath."

echo
echo "After the first clean boot, clear the Security Center registration. That record"
echo "lives in the WMI repository, not in a hive, so it cannot be reached from here."
echo "In an administrator PowerShell:"
echo
echo '  Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct |'
echo "    Where-Object displayName -eq 'Sentinel Agent' | Remove-CimInstance"
echo
echo "Until that is done Windows Security may keep listing a phantom Sentinel Agent and"
echo "leave Defender's antivirus role passive."

echo
echo "Before booting Windows again:"
echo "  - go back into the UEFI/BIOS setup"
echo "  - re-enable Secure Boot if you turned it off"
echo "  - set the storage controller back to RAID/RST if you changed it to AHCI,"
echo "    or Windows may not boot (INACCESSIBLE_BOOT_DEVICE)"
echo "Then boot Windows and confirm the agent is gone."

if [[ $Failures -gt 0 || $UnmountFailed -gt 0 ]]; then
    exit 1
fi