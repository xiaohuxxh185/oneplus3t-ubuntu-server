#!/usr/bin/env bash
# Build Ubuntu 24.04 arm64 rootfs image + boot images for OnePlus 3T.
# Inputs:  out/kernel/ (from build-kernel.sh or downloaded artifact)
#          env SSH_PASSWORD_HASH (sha512crypt hash from GitHub Secret,
#          required; plaintext never enters repo or logs)
#          env SSH_PUBLIC_KEY (optional public key for user ubuntu)
#          env WIFI_PSK (WPA-PSK for WIFI_SSID from GitHub Secret,
#          required; first boot must auto-connect, no computer handy)
# Outputs: out/image/{combined-boot-*.img,rootfs.ext4.zst,
#          build-manifest.json,sha256sums}
# Must run as root (chroot). Native arm64 host.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source config/build.env

[ "$(id -u)" -eq 0 ] || { echo "must run as root" >&2; exit 1; }
[ "$(uname -m)" = "aarch64" ] || { echo "must run on arm64 (native runner)" >&2; exit 1; }
[ -n "${SSH_PASSWORD_HASH:-}" ] || {
  echo "ERROR: SSH_PASSWORD_HASH empty; refusing to build an image with no first-login password" >&2
  echo "Set the SSH_PASSWORD_HASH repository secret (sha512crypt hash only)." >&2; exit 1; }
case "$SSH_PASSWORD_HASH" in '$6$'*) ;; *)
  echo "ERROR: SSH_PASSWORD_HASH is not a sha512crypt hash" >&2; exit 1 ;; esac
export SSH_PASSWORD_HASH
[ -n "${WIFI_PSK:-}" ] || {
  echo "ERROR: WIFI_PSK empty; final image must auto-connect WiFi on first boot" >&2
  echo "Set the WIFI_PSK repository secret (WPA-PSK for $WIFI_SSID)." >&2; exit 1; }
export WIFI_PSK

KDIR="$PWD/out/kernel"
OUT="$PWD/out/image"
WORK="${WORK:-$PWD/work}"
ROOTFS="$WORK/rootfs"
mkdir -p "$OUT" "$WORK"
[ -f "$KDIR/Image.gz" ] && [ -f "$KDIR/modules.tar.zst" ] || {
  echo "kernel artifacts missing in $KDIR; run build-kernel first" >&2; exit 1; }
KREL="$(cat "$KDIR/kernel-release.txt")"
KCOMMIT="$(cat "$KDIR/kernel-commit.txt" 2>/dev/null || echo unknown)"
[ "$KCOMMIT" = "$KERNEL_COMMIT" ] || {
  echo "ERROR: kernel artifact commit $KCOMMIT != pinned $KERNEL_COMMIT" >&2; exit 1; }
case "$KREL" in *"$KERNEL_LOCALVERSION"|*"$KERNEL_LOCALVERSION"+) ;; *)
  echo "ERROR: kernel release $KREL lacks $KERNEL_LOCALVERSION" >&2; exit 1 ;; esac
echo "kernel release: $KREL (commit $KCOMMIT)"
BUILD_ID="${KCOMMIT:0:12}-$(date -u +%Y%m%d%H%M%S)"
echo "build id: $BUILD_ID"

# --- 0. host tool preflight (fail in seconds, not after mmdebstrap) ---
# Ubuntu noble's mkbootimg package is broken (missing gki module,
# Launchpad 2058228), so use the vendored scripts/mkbootimg.py
# (LineageOS lineage-20.0 @40a19c4, gki import optional; no GKI signing).
MKBOOTIMG_SHA256="b412ccb433dc9a027c43a888cf2db196e0cc4eb93952a2be55cf59c96e0f843b"
echo "$MKBOOTIMG_SHA256  scripts/mkbootimg.py" | sha256sum -c - >/dev/null || {
  echo "ERROR: vendored mkbootimg.py sha256 mismatch" >&2; exit 1; }
python3 scripts/mkbootimg.py --help >/dev/null || {
  echo "ERROR: vendored mkbootimg.py does not run" >&2; exit 1; }
for tool in mmdebstrap mke2fs debugfs e2fsck zstd split curl sha256sum python3; do
  command -v "$tool" >/dev/null || {
    echo "ERROR: host tool $tool missing" >&2; exit 1; }
done
echo "host tool preflight OK"

# --- 1. mmdebstrap base system (build-time official ports, all pockets) ---
rm -rf "$ROOTFS"
# NOTE: --variant=minbase installs only Priority:required packages;
# apt is Priority:important and is NOT pulled in by the packages below,
# so it must be named explicitly or the chroot apt-get step fails (127).
# systemd-oomd is likewise a separate package (not part of systemd);
# without it "systemctl enable systemd-oomd" fails "unit does not exist".
# Enable-list audit (unit -> package): ssh->openssh-server,
# NetworkManager->network-manager, docker->docker.io (chroot install),
# tailscaled->tailscale (chroot install), systemd-timesyncd/resolved/
# oomd->same-name packages, fake-hwclock-*->fake-hwclock,
# systemd-time-wait-sync->systemd, fstrim.timer->util-linux (required,
# in minbase), nftables->nftables.
PKGS="apt,apt-utils,systemd,systemd-sysv,systemd-resolved,systemd-timesyncd,systemd-oomd,systemd-zram-generator,udev,dbus,openssh-server,network-manager,avahi-daemon,libnss-mdns,wpasupplicant,wireless-regdb,iw,iproute2,iputils-ping,curl,ca-certificates,gnupg,sudo,locales,tzdata,kmod,initramfs-tools,busybox-static,e2fsprogs,nftables,iptables,apparmor,fake-hwclock,unattended-upgrades,logrotate,python3,mtools,zstd,linux-firmware-qualcomm-wireless,linux-firmware-qualcomm-graphics,libgl1-mesa-dri,libegl-mesa0,libegl1,libgles2,libgbm1,mesa-utils,ffmpeg,v4l-utils,gstreamer1.0-tools,gstreamer1.0-plugins-good,qrtr-tools,libqrtr1,rmtfs,tqftpserv,protection-domain-mapper,pciutils,usbutils"
mmdebstrap \
  --architectures=arm64 \
  --variant=minbase \
  --components=main,restricted,universe,multiverse \
  --include="$PKGS" \
  "$UBUNTU_SUITE" "$ROOTFS" \
  "deb $UBUNTU_BUILD_MIRROR $UBUNTU_SUITE main restricted universe multiverse" \
  "deb $UBUNTU_BUILD_MIRROR $UBUNTU_SUITE-updates main restricted universe multiverse" \
  "deb $UBUNTU_BUILD_MIRROR $UBUNTU_SUITE-security main restricted universe multiverse" \
  "deb $UBUNTU_BUILD_MIRROR $UBUNTU_SUITE-backports main restricted universe multiverse"

# --- 2. chroot: docker + tailscale, user, services ---
mount -t proc proc "$ROOTFS/proc"
mount -t sysfs sys "$ROOTFS/sys"
mount --bind /dev "$ROOTFS/dev"
cleanup() { umount "$ROOTFS/dev" "$ROOTFS/sys" "$ROOTFS/proc" 2>/dev/null || true; }
trap cleanup EXIT
# mmdebstrap leaves /etc/resolv.conf as a dangling symlink to the
# systemd-resolved stub; remove it before copying host DNS for chroot.
# Final image symlink is restored in section 5.
rm -f "$ROOTFS/etc/resolv.conf"
cp /etc/resolv.conf "$ROOTFS/etc/resolv.conf"

install -d -m 0755 "$ROOTFS/usr/share/keyrings"
curl -fsSL https://pkgs.tailscale.com/stable/ubuntu/noble.noarmor.gpg \
  -o "$ROOTFS/usr/share/keyrings/tailscale-archive-keyring.gpg"
curl -fsSL https://pkgs.tailscale.com/stable/ubuntu/noble.tailscale-keyring.list \
  -o "$ROOTFS/etc/apt/sources.list.d/tailscale.list"

chroot "$ROOTFS" /bin/bash -euo pipefail <<'CHROOT'
export DEBIAN_FRONTEND=noninteractive
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
command -v apt-get >/dev/null || { echo "ERROR: apt-get missing in rootfs" >&2; ls /usr/bin/apt* >&2 || true; exit 1; }
apt-get update
apt-get install -y --no-install-recommends docker.io docker-compose-v2 tailscale
apt-get clean
rm -rf /var/lib/apt/lists/*
id ubuntu >/dev/null 2>&1 || useradd -m -s /bin/bash -G sudo,docker ubuntu
usermod -p "$SSH_PASSWORD_HASH" ubuntu
passwd -l root
echo op3t > /etc/hostname
grep -q op3t /etc/hosts 2>/dev/null || echo "127.0.1.1 op3t" >> /etc/hosts
# fake-hwclock on Ubuntu noble has NO fake-hwclock.service unit: the
# package vendor-masks that name (/usr/lib/systemd/system/
# fake-hwclock.service -> /dev/null, to suppress the SysV generator for
# /etc/init.d/fake-hwclock) and ships the real units
# fake-hwclock-load.service / fake-hwclock-save.service /
# fake-hwclock-save.timer. "systemctl unmask" cannot help: it only
# removes mask symlinks under /etc/systemd/system, never vendor units
# under /usr/lib. Enabling the bare name "fake-hwclock" therefore
# always fails with "unit ... is masked". Enable the real unit names.
# Unmask-before-enable is kept for any /etc-masked unit in the list,
# and is-enabled asserts each enable actually landed.
for u in ssh NetworkManager avahi-daemon docker tailscaled systemd-timesyncd \
  systemd-resolved fake-hwclock-load.service fake-hwclock-save.service \
  fake-hwclock-save.timer systemd-time-wait-sync fstrim.timer \
  nftables systemd-oomd apparmor logrotate.timer apt-daily.timer \
  apt-daily-upgrade.timer; do
  systemctl unmask "$u" 2>/dev/null || true
  systemctl enable "$u"
  systemctl is-enabled "$u" >/dev/null || {
    echo "ERROR: $u not enabled after systemctl enable" >&2; exit 1; }
done
# Baseband experiment packages: installed but masked (default disabled).
for u in rmtfs.service tqftpserv.service pd-mapper.service qrtr-ns.service; do
  systemctl mask "$u" 2>/dev/null || true
done
CHROOT

# --- 3. overlay FIRST, then inject key (overlay must not clobber it) ---
cp -a overlay/. "$ROOTFS/"
# Mask sleep targets in the image (symlinks cannot live in the repo
# snapshot): headless server must never suspend and drop WiFi.
for u in sleep.target suspend.target hibernate.target hybrid-sleep.target; do
  ln -sf /dev/null "$ROOTFS/etc/systemd/system/$u"
done
chmod +x "$ROOTFS"/usr/local/sbin/* "$ROOTFS"/usr/local/libexec/* 2>/dev/null || true
chmod +x "$ROOTFS"/etc/initramfs-tools/hooks/* \
  "$ROOTFS"/etc/initramfs-tools/scripts/init-premount/* 2>/dev/null || true
if [ -n "${SSH_PUBLIC_KEY:-}" ]; then
  install -d -m 0700 -o 1000 -g 1000 "$ROOTFS/home/$USERNAME_DEFAULT/.ssh"
  printf '%s\n' "$SSH_PUBLIC_KEY" > "$ROOTFS/home/$USERNAME_DEFAULT/.ssh/authorized_keys"
  chmod 0600 "$ROOTFS/home/$USERNAME_DEFAULT/.ssh/authorized_keys"
  chown 1000:1000 "$ROOTFS/home/$USERNAME_DEFAULT/.ssh/authorized_keys"
  [ -s "$ROOTFS/home/$USERNAME_DEFAULT/.ssh/authorized_keys" ] || {
    echo "ERROR: authorized_keys injection failed" >&2; exit 1; }
fi
grep -q '^PasswordAuthentication yes' "$ROOTFS/etc/ssh/sshd_config.d/10-op3t.conf" || {
  echo "ERROR: password authentication not enabled in overlay" >&2; exit 1; }
grep -q '^ubuntu:\$6\$' "$ROOTFS/etc/shadow" || {
  echo "ERROR: ubuntu password hash not set in shadow" >&2; exit 1; }
# First-boot WiFi auto-connect: NM keyfile for the preferred SSID.
# PSK arrives only via WIFI_PSK secret env; never printed, never in repo.
# Written by python from env so the value never appears in argv or logs.
install -d -m 0700 "$ROOTFS/etc/NetworkManager/system-connections"
WIFI_KEYFILE="$ROOTFS/etc/NetworkManager/system-connections/op3t-wifi.nmconnection"
ROOTFS="$ROOTFS" WIFI_SSID="$WIFI_SSID" \
  WIFI_AUTOCONNECT_PRIORITY="$WIFI_AUTOCONNECT_PRIORITY" python3 - <<'PYEOF'
import os, pathlib, uuid
ssid = os.environ["WIFI_SSID"]
psk = os.environ["WIFI_PSK"]
prio = os.environ["WIFI_AUTOCONNECT_PRIORITY"]
uid = uuid.uuid5(uuid.NAMESPACE_URL, "op3t-wifi:" + ssid)
path = pathlib.Path(os.environ["ROOTFS"]) / \
    "etc/NetworkManager/system-connections/op3t-wifi.nmconnection"
content = f"""[connection]
id=op3t-wifi
uuid={uid}
type=wifi
autoconnect=true
autoconnect-priority={prio}
autoconnect-retries=0

[wifi]
mode=infrastructure
ssid={ssid}

[wifi-security]
key-mgmt=wpa-psk
psk={psk}

[ipv4]
method=auto
dhcp-send-hostname=true
dhcp-hostname=op3t

[ipv6]
method=auto
addr-gen-mode=default
"""
fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, "w") as f:
    f.write(content)
os.chmod(path, 0o600)
PYEOF
[ -f "$WIFI_KEYFILE" ] || { echo "ERROR: WiFi keyfile not generated" >&2; exit 1; }
[ "$(stat -c%a "$WIFI_KEYFILE")" = "600" ] || {
  echo "ERROR: WiFi keyfile permissions not 600" >&2; exit 1; }
grep -q "^ssid=$WIFI_SSID\$" "$WIFI_KEYFILE" || {
  echo "ERROR: WiFi keyfile SSID mismatch" >&2; exit 1; }
grep -q '^autoconnect=true' "$WIFI_KEYFILE" || {
  echo "ERROR: WiFi keyfile autoconnect not true" >&2; exit 1; }
grep -q "^autoconnect-priority=$WIFI_AUTOCONNECT_PRIORITY\$" "$WIFI_KEYFILE" || {
  echo "ERROR: WiFi keyfile priority mismatch" >&2; exit 1; }
grep -q '^autoconnect-retries=0' "$WIFI_KEYFILE" || {
  echo "ERROR: WiFi keyfile autoconnect-retries not 0 (infinite)" >&2; exit 1; }
grep -q '^dhcp-hostname=op3t' "$WIFI_KEYFILE" || {
  echo "ERROR: WiFi keyfile DHCP hostname not op3t" >&2; exit 1; }
grep -q '^psk=.' "$WIFI_KEYFILE" || {
  echo "ERROR: WiFi keyfile PSK missing" >&2; exit 1; }
echo "WiFi keyfile generated for SSID $WIFI_SSID (autoconnect, priority $WIFI_AUTOCONNECT_PRIORITY)"

# --- 4. kernel modules + standard firmware ---
tar --zstd -xf "$KDIR/modules.tar.zst" -C "$ROOTFS"
[ -d "$ROOTFS/lib/modules/$KREL" ] || { echo "modules dir mismatch for $KREL" >&2; exit 1; }
bash scripts/fetch-firmware.sh "$ROOTFS"

# --- 5. enable op3t services, identity hygiene ---
for u in op3t-usb-gadget.service op3t-battery-guard.service \
  op3t-firstboot-resize.service op3t-firmware-extract.service \
  op3t-healthcheck.timer op3t-metrics.timer op3t-maint.timer \
  op3t-wifi-rescan.service \
  serial-getty@ttyGS0.service; do
  chroot "$ROOTFS" systemctl unmask "$u" 2>/dev/null || true
  chroot "$ROOTFS" systemctl enable "$u"
  chroot "$ROOTFS" systemctl is-enabled "$u" >/dev/null || {
    echo "ERROR: $u not enabled after systemctl enable" >&2; exit 1; }
done
# No baked identity: host keys + machine-id generated on first boot.
rm -f "$ROOTFS"/etc/ssh/ssh_host_*
: > "$ROOTFS/etc/machine-id"
ln -sf /etc/machine-id "$ROOTFS/var/lib/dbus/machine-id"
ln -sf /run/systemd/resolve/stub-resolv.conf "$ROOTFS/etc/resolv.conf"
echo "$BUILD_ID" > "$ROOTFS/etc/op3t-build-id"
# Assertions: no host key, empty machine-id, runtime sources = TUNA ports.
if ls "$ROOTFS"/etc/ssh/ssh_host_* >/dev/null 2>&1; then
  echo "ERROR: SSH host key baked into image" >&2; exit 1; fi
[ ! -s "$ROOTFS/etc/machine-id" ] || { echo "ERROR: machine-id baked" >&2; exit 1; }
grep -q "mirrors.tuna.tsinghua.edu.cn/ubuntu-ports" \
  "$ROOTFS/etc/apt/sources.list.d/ubuntu.sources" \
  || { echo "ERROR: runtime apt source is not TUNA ubuntu-ports" >&2; exit 1; }
for pocket in noble noble-updates noble-security noble-backports; do
  grep -qw "$pocket" "$ROOTFS/etc/apt/sources.list.d/ubuntu.sources" \
    || { echo "ERROR: apt pocket $pocket missing" >&2; exit 1; }
done
if chroot "$ROOTFS" dpkg -l snapd cloud-init 2>/dev/null | grep -q '^ii'; then
  echo "ERROR: snapd/cloud-init present" >&2; exit 1; fi
# SSH must be built-in and auto-start on first boot (no computer handy):
# service enabled, host-key generation drop-in present, password auth on,
# only ubuntu allowed, and sshd config syntax valid. Host keys are
# generated temporarily for sshd -t, then removed (never baked).
chroot "$ROOTFS" systemctl is-enabled ssh >/dev/null || {
  echo "ERROR: ssh service not enabled" >&2; exit 1; }
[ -f "$ROOTFS/etc/systemd/system/ssh.service.d/hostkeys.conf" ] || {
  echo "ERROR: ssh hostkeys drop-in missing" >&2; exit 1; }
grep -q 'ssh-keygen -A' "$ROOTFS/etc/systemd/system/ssh.service.d/hostkeys.conf" || {
  echo "ERROR: ssh hostkeys drop-in lacks ssh-keygen -A" >&2; exit 1; }
grep -q '^AllowUsers ubuntu' "$ROOTFS/etc/ssh/sshd_config.d/10-op3t.conf" || {
  echo "ERROR: AllowUsers ubuntu missing" >&2; exit 1; }
chroot "$ROOTFS" ssh-keygen -A >/dev/null
install -d -m 0755 "$ROOTFS/run/sshd"
chroot "$ROOTFS" /usr/sbin/sshd -t || {
  echo "ERROR: sshd -t config test failed" >&2; exit 1; }
rm -f "$ROOTFS"/etc/ssh/ssh_host_*
if ls "$ROOTFS"/etc/ssh/ssh_host_* >/dev/null 2>&1; then
  echo "ERROR: temporary SSH host key not cleaned" >&2; exit 1; fi
echo "SSH auto-start assertions OK (enabled, hostkeys drop-in, sshd -t)"
# Discovery chain: user controls solely via same-WiFi SSH, must not guess
# IP. hostname op3t + DHCP hostname + avahi mDNS (op3t.local).
[ "$(cat "$ROOTFS/etc/hostname")" = "op3t" ] || {
  echo "ERROR: hostname is not op3t" >&2; exit 1; }
chroot "$ROOTFS" systemctl is-enabled avahi-daemon >/dev/null || {
  echo "ERROR: avahi-daemon not enabled (op3t.local discovery)" >&2; exit 1; }
# Ubuntu ships default-wifi-powersave-on.conf (powersave=3); NM reads
# conf.d in order, later wins, and "default-..." sorts after "20-...",
# so it silently re-enabled powersave. Remove it and keep our file at
# 99- so nothing packaged later can override powersave=2.
rm -f "$ROOTFS/etc/NetworkManager/conf.d/default-wifi-powersave-on.conf"
[ ! -e "$ROOTFS/etc/NetworkManager/conf.d/default-wifi-powersave-on.conf" ] || {
  echo "ERROR: default-wifi-powersave-on.conf still present" >&2; exit 1; }
grep -q '^wifi.powersave=2' "$ROOTFS/etc/NetworkManager/conf.d/99-op3t-wifi.conf" || {
  echo "ERROR: WiFi powersave not disabled (99-op3t-wifi.conf)" >&2; exit 1; }
echo "Discovery assertions OK (hostname op3t, avahi op3t.local, powersave off)"
chroot "$ROOTFS" dpkg -l > "$OUT/dpkg-list.txt" || true

# --- 6. initramfs (slim: MODULES=list) ---
cat > "$ROOTFS/etc/initramfs-tools/initramfs.conf" <<'EOF'
MODULES=list
BUSYBOX=auto
COMPRESS=zstd
EOF
cat > "$ROOTFS/etc/initramfs-tools/modules" <<'EOF'
ext4
ufs_qcom
phy_qcom_qmp_ufs
dwc3
dwc3_qcom
phy_qcom_qusb2
extcon_usbc_fusb301
usb_f_ecm
usb_f_rndis
usb_f_ncm
usb_f_acm
libcomposite
configfs
ath10k_pci
ath10k_core
cfg80211
mac80211
EOF
chroot "$ROOTFS" update-initramfs -c -k "$KREL"
INITRD="$ROOTFS/boot/initrd.img-$KREL"
[ -f "$INITRD" ] || { echo "initramfs not generated" >&2; exit 1; }
chroot "$ROOTFS" lsinitramfs "/boot/initrd.img-$KREL" \
  > "$OUT/initramfs-contents.txt"
# USB rescue must be usable: premount script + busybox inside initramfs,
# gadget drivers either built-in (=y in kernel config, no .ko exists for
# manual_add_modules/lsinitramfs to see) or present as modules.
for needle in "scripts/init-premount/op3t-usb-rescue" "bin/busybox"; do
  grep -q "$needle" "$OUT/initramfs-contents.txt" \
    || { echo "ERROR: initramfs missing $needle (USB rescue)" >&2; exit 1; }
done
for pair in "usb_f_rndis:CONFIG_USB_F_RNDIS" "usb_f_ncm:CONFIG_USB_F_NCM" \
            "usb_f_acm:CONFIG_USB_F_ACM" "libcomposite:CONFIG_USB_LIBCOMPOSITE" \
            "configfs:CONFIG_CONFIGFS_FS"; do
  mod="${pair%%:*}"; sym="${pair##*:}"
  if grep -qx "$sym=y" "$KDIR/config" 2>/dev/null; then
    echo "USB rescue driver $mod built-in ($sym=y)"
  elif grep -q "$mod" "$OUT/initramfs-contents.txt"; then
    echo "USB rescue driver $mod present as initramfs module"
  else
    echo "ERROR: USB rescue driver $mod neither built-in ($sym=y) nor in initramfs" >&2
    exit 1
  fi
done
INITRD_SIZE="$(stat -c%s "$INITRD")"
echo "initramfs: $INITRD_SIZE bytes (gate $GATE_INITRAMFS_MAX)"
[ "$INITRD_SIZE" -le "$GATE_INITRAMFS_MAX" ] || {
  echo "ERROR: initramfs exceeds 16MiB gate" >&2; exit 1; }

cleanup; trap - EXIT

# --- 7. boot.img per DTB variant + combined lk2nd image ---
shopt -s nullglob
dtbs=("$KDIR"/*oneplus3t*.dtb)
[ "${#dtbs[@]}" -gt 0 ] || { echo "no DTB in $KDIR" >&2; exit 1; }
curl -fsSL "$LK2ND_URL" -o "$WORK/lk2nd-msm8996.img"
if [ -n "$LK2ND_SHA256" ]; then
  echo "$LK2ND_SHA256  $WORK/lk2nd-msm8996.img" | sha256sum -c - \
    || { echo "ERROR: lk2nd sha256 mismatch" >&2; exit 1; }
else
  echo "WARN: LK2ND_SHA256 not pinned; actual: $(sha256sum "$WORK/lk2nd-msm8996.img" | cut -d' ' -f1)" >&2
fi
# cmdline must keep PCIe WiFi params and must NOT re-add the cpuidle
# depth parameter (2026-12-18 device reboot loop with original line).
case "$KERNEL_CMDLINE" in
  *"pcie_aspm=off pci=nomsi"*) ;;
  *) echo "ERROR: cmdline missing pcie_aspm=off pci=nomsi" >&2; exit 1 ;;
esac
case "$KERNEL_CMDLINE" in
  *cpuidle_msm8996*) echo "ERROR: cpuidle cmdline param re-added" >&2; exit 1 ;;
esac
KERNEL_SIZE="$(stat -c%s "$KDIR/Image.gz")"
for dtb in "${dtbs[@]}"; do
  name="$(basename "$dtb" .dtb)"
  cat "$KDIR/Image.gz" "$dtb" > "$WORK/Image.gz-dtb"
  DECOMP=$((KERNEL_SIZE + INITRD_SIZE + $(stat -c%s "$dtb")))
  [ "$DECOMP" -le "$GATE_DECOMPRESSED_MAX" ] || {
    echo "ERROR: decompressed sum $DECOMP exceeds 50MiB gate for $name" >&2; exit 1; }
  # A/B offset variants: primary uses offsets proven in shipped
  # LOS/Droidian/pmOS artifacts; -alt-offset keeps the LOS 22.2
  # BoardConfig text values as fallback. Flash primary first.
  for variant in "primary:$BOOT_RAMDISK_OFFSET:$BOOT_TAGS_OFFSET:" \
                 "alt:$BOOT_RAMDISK_OFFSET_ALT:$BOOT_TAGS_OFFSET_ALT:-alt-offset"; do
    IFS=: read -r vname vramdisk vtags vsuffix <<<"$variant"
    python3 scripts/mkbootimg.py \
      --kernel "$WORK/Image.gz-dtb" \
      --ramdisk "$INITRD" \
      --base "$BOOT_BASE" \
      --pagesize "$BOOT_PAGESIZE" \
      --kernel_offset "$BOOT_KERNEL_OFFSET" \
      --ramdisk_offset "$vramdisk" \
      --tags_offset "$vtags" \
      --header_version "$BOOT_HEADER_VERSION" \
      --cmdline "$KERNEL_CMDLINE" \
      --output "$OUT/boot-$name$vsuffix.img"
    dd if="$WORK/lk2nd-msm8996.img" of="$OUT/combined-boot-$name$vsuffix.img" \
       bs="${LK2ND_OFFSET_KIB}k" conv=sync status=none
    cat "$OUT/boot-$name$vsuffix.img" >> "$OUT/combined-boot-$name$vsuffix.img"
    magic="$(dd if="$OUT/combined-boot-$name$vsuffix.img" bs=1 skip=$((LK2ND_OFFSET_KIB*1024)) count=8 status=none)"
    [ "$magic" = "ANDROID!" ] || { echo "combined image magic check failed for $name$vsuffix" >&2; exit 1; }
    # Header readback: ramdisk_addr/tags_addr must equal base+offset.
    python3 - "$OUT/boot-$name$vsuffix.img" "$BOOT_BASE" "$vramdisk" "$vtags" <<'PYEOF'
import struct, sys
path, base, ramdisk_off, tags_off = sys.argv[1], int(sys.argv[2], 0), int(sys.argv[3], 0), int(sys.argv[4], 0)
with open(path, 'rb') as f:
    hdr = f.read(64)
assert hdr[:8] == b'ANDROID!', 'bad boot magic'
ramdisk_addr, tags_addr = struct.unpack('<I', hdr[20:24])[0], struct.unpack('<I', hdr[32:36])[0]
assert ramdisk_addr == base + ramdisk_off, f'ramdisk_addr {ramdisk_addr:#x} != {base + ramdisk_off:#x}'
assert tags_addr == base + tags_off, f'tags_addr {tags_addr:#x} != {base + tags_off:#x}'
PYEOF
    COMBINED_SIZE="$(stat -c%s "$OUT/combined-boot-$name$vsuffix.img")"
    echo "combined-boot-$name$vsuffix.img ($vname offsets): $COMBINED_SIZE bytes (gate $GATE_COMBINED_MAX)"
    [ "$COMBINED_SIZE" -le "$GATE_COMBINED_MAX" ] || {
      echo "ERROR: combined boot exceeds 60MiB gate for $name$vsuffix" >&2; exit 1; }
  done
done

# --- 8. ext4 rootfs image (single fs on userdata, block 4096) ---
IMG="$WORK/rootfs.ext4"
ROOTFS_BYTES="$(du -sb "$ROOTFS" | cut -f1)"
echo "rootfs content: $ROOTFS_BYTES bytes (image ${ROOTFS_SIZE_MIB}MiB)"
[ "$ROOTFS_BYTES" -lt $((ROOTFS_SIZE_MIB * 1024 * 1024 * 9 / 10)) ] || {
  echo "ERROR: rootfs content too large for ${ROOTFS_SIZE_MIB}MiB image" >&2; exit 1; }
rm -f "$IMG"
truncate -s "${ROOTFS_SIZE_MIB}M" "$IMG"
mke2fs -t ext4 -b "$ROOTFS_BLOCK_SIZE" -L ubuntu-rootfs -d "$ROOTFS" -F "$IMG"
debugfs -R "ls /" "$IMG" 2>/dev/null | grep -q etc || {
  echo "ERROR: rootfs image looks empty" >&2; exit 1; }
e2fsck -fn "$IMG" >/dev/null || { echo "ERROR: e2fsck failed on rootfs image" >&2; exit 1; }

zstd -T0 -19 --rm -o "$OUT/rootfs.ext4.zst" "$IMG"

python3 - "$OUT" "$KERNEL_COMMIT" "$KREL" "$BUILD_ID" <<'PYEOF'
import hashlib, json, pathlib, sys
out = pathlib.Path(sys.argv[1])
files = {p.name: hashlib.sha256(p.read_bytes()).hexdigest()
         for p in sorted(out.iterdir())
         if p.is_file() and p.name not in ("build-manifest.json", "sha256sums")}
(out / "build-manifest.json").write_text(json.dumps(
    {"kernel_commit": sys.argv[2], "kernel_release": sys.argv[3],
     "build_id": sys.argv[4], "files": files}, indent=2) + "\n")
PYEOF
(cd "$OUT" && sha256sum ./* > sha256sums)
ls -lh "$OUT"
