# 一加 3T Ubuntu Server 软件层调优定稿

> 目标：msm8996、6GB RAM、老 UFS、常开低功耗的无头 Ubuntu 24.04 arm64。
> 优先级不变：WiFi、USB OTG、充电第一；本文只定软件层，不改内核路线。
> 标注：**[已核实]** = 本地调研/官方文档确认；**[建议值]** = 针对本机给的起始值，刷机后按验收数据微调。

## 结论先行

1. **zram 定 2GiB + zstd + 优先级 100，不加 swapfile。** 草稿的 `ram/2`（约 3GiB）偏大，改 `min(ram / 3, 2048)`。`vm.swappiness` 从草稿的 10 改 **100**——swap 是压缩内存时，10 会让内核宁可丢文件缓存也不用 zram，等于白开。
2. **日志三处限量**：journald 128M、Docker 每容器 5m×3、logrotate 按大小轮转。老 UFS 最怕日志写爆和写放大。
3. **防睡死烘焙进镜像**：mask sleep/suspend/hibernate、NM 关 WiFi 省电与随机 MAC、USB autosuspend 关。这三样缺一，息屏断网是实测通病 [已核实，PITFALLS]。
4. **OOM 用 systemd-oomd，不装 earlyoom**；关键服务（sshd、NetworkManager、tailscaled）设 `ManagedOOMPreference=avoid`，Docker 容器靠内存限额先自律。
5. **更新只自动打安全补丁**：unattended-upgrades 仅 security pocket，黑名单封 `linux-` 与 docker 三件套，不自动重启；官方内核包用 apt pin 钉死 -1。
6. **不装**：fail2ban、ufw、irqbalance、chrony、snapd、cloud-init、earlyoom。理由逐项在下文。

---

## 1. 内存

### 1.1 zram [建议值，机制已核实]

目的：6GB RAM 跑 Docker + Tailscale，突发内存峰值靠压缩内存兜底，不落 UFS。

`/etc/systemd/zram-generator.conf`（草稿已有，改大小）：

```ini
[zram0]
zram-size = min(ram / 3, 2048)
compression-algorithm = zstd
swap-priority = 100
options = discard
```

- 大小：2GiB 逻辑容量，zstd 典型压缩比约 2.5–3:1，实际占用约 700–800MB 物理内存。草稿 `ram/2` 约 3GiB，满载时压缩页本身吃掉近半物理内存，反而挤压工作集；CORE-SOC 建议 1–2GB，取上限 2GiB。
- 算法：zstd 压得更小、解压快，代价是压缩时 CPU 占用高于 lz4。本机内存压力是突发式（拉镜像、编译小项目），不是持续换页，zstd 的容量收益大于 CPU 代价；且 fragment 已定 `CRYPTO_ZSTD` 与 overlay 对齐 [已核实，FOUR-PARTY]。若实测换页时温度明显冲高，再切 lz4 对比。
- 优先级 100：只有一个 swap 设备时无所谓，但留出以后加低优先级 swapfile 的余地。
- 前提：内核 `CONFIG_ZRAM=y/m`、`CONFIG_ZSMALLOC`、`CONFIG_CRYPTO_ZSTD`，CI 断言 [已核实要求]。

风险：zram 满 + 物理内存满时仍会 OOM，靠 1.4 的 oomd 与容器限额兜底。

验收：

```bash
zramctl
cat /sys/block/zram0/comp_algorithm
free -h; swapon --show
```

### 1.2 swapfile：不加 [建议值]

UFS 上 swapfile 换页慢、写放大伤闪存，且 userdata 已是单 ext4 全盘，swapfile 与 Docker 数据抢空间。2GiB zram 不够时正确动作是给容器限额或减服务，不是加磁盘 swap。若将来跑大内存批处理，临时在 USB 存储上建 swapfile、优先级设 10，用完删。

### 1.3 sysctl 内存参数 [建议值]

`/etc/sysctl.d/10-op3t.conf`（草稿已有三行，扩充为）：

```ini
net.ipv4.ip_forward=1
net.ipv6.conf.all.forwarding=1
vm.swappiness=100
vm.vfs_cache_pressure=50
vm.dirty_background_ratio=5
vm.dirty_ratio=10
vm.dirty_expire_centisecs=3000
vm.dirty_writeback_centisecs=1500
vm.min_free_kbytes=65536
kernel.panic=10
```

- `swappiness=100`：zram 场景下积极换出匿名页、保留文件缓存。草稿的 10 是磁盘 swap 时代的值，必须改。
- `vfs_cache_pressure=50`：默认 100 对 dentry/inode 缓存回收偏激进，Docker overlay 层文件多，降到 50 减少重复读 UFS。
- dirty 参数：背景回写 5%（约 300MB）起步、硬限 10%，避免一次性大回写卡住 UFS；expire 30s、writeback 15s 比默认更勤快摊平写入。
- `min_free_kbytes=64MB`：给网络/WiFi 驱动留原子分配余量，防突发流量下丢包。
- `kernel.panic=10`：内核 panic 后 10 秒自动重启，配合外部探活；无硬件看门狗时这是软件侧最后兜底。

验收：`sysctl vm.swappiness vm.vfs_cache_pressure vm.dirty_ratio`。

### 1.4 OOM：systemd-oomd [已核实机制，建议值参数]

目的：内存真不够时先杀可牺牲的 cgroup，别让内核 OOM 随机杀 sshd/NM 把机器变砖。

`/etc/systemd/oomd.conf.d/10-op3t.conf`：

```ini
[OOM]
SwapUsedLimit=85%
DefaultMemoryPressureLimit=50%
DefaultMemoryPressureDurationSec=20s
```

关键服务 drop-in（示例 sshd，其余同理）：

```ini
# /etc/systemd/system/ssh.service.d/oomd.conf
[Service]
ManagedOOMPreference=avoid
```

同法给 `NetworkManager.service`、`tailscaled.service`、`op3t-battery-guard.service` 加 avoid。Docker 本体不设 kill——杀 docker.service 等于全容器陪葬，容器级靠 1.5 限额。

earlyoom 不装：与 oomd 功能重叠、双杀手互相干扰，且 oomd 是 systemd 原生、按 cgroup PSI 判断更准。

前提：cgroup v2 unified hierarchy [已核实，CORE-SOC]，Ubuntu 24.04 默认即是。

验收：`systemctl status systemd-oomd; oomctl`。

### 1.5 Docker 容器内存限额 [建议值]

6GB 总量预留：系统+NM+Tailscale 约 800MB，zram 占用峰值约 800MB，容器可用约 4.4GB。模板：

```yaml
services:
  app:
    mem_limit: 1g
    memswap_limit: 1g
    cpus: 2.0
    pids_limit: 256
```

- `memswap_limit = mem_limit`：禁止容器用 swap 拖死整机，超限直接在容器内 OOM 重启。
- 单容器默认上限 1–2GB；数据库类可到 2GB，但所有容器 `mem_limit` 之和不得超过 4.5GB。
- 验收：`docker stats --no-stream`。

---

## 2. 存储与闪存寿命

### 2.1 ext4 挂载 [建议值]

`/etc/fstab` 根分区行（PARTLABEL 以定稿分区方案为准）：

```
PARTLABEL=userdata / ext4 defaults,noatime,commit=30,errors=remount-ro 0 1
tmpfs /tmp tmpfs defaults,noatime,nosuid,nodev,size=512M,mode=1777 0 0
```

- `noatime`：消掉每次读文件的元数据写，老 UFS 必开 [已核实要求，LIBRARIES]。
- `commit=30`：日志提交间隔从默认 5s 拉到 30s，减少小写放大；代价是断电最多丢 30s 内的元数据事务，服务器场景可接受，数据库卷靠自身 WAL。
- 不用 `discard` 挂载选项（实时 TRIM 在老 UFS 上易卡顿），改定时 fstrim（2.3）。
- `/tmp` tmpfs 512M：编译/解压临时文件不落闪存；512M 上限防 tmpfs 吃光内存，大文件任务改用 `/var/tmp`。
- `/var/log` **不**做 tmpfs：journal 要持久化排障，靠 2.2 限量而不是丢日志。

验收：`findmnt / /tmp; tune2fs -l $(findmnt -no SOURCE /) | grep -i 'mount count\|state'`。

### 2.2 journald 限量 [已核实机制，建议值参数]

`/etc/systemd/journald.conf.d/10-op3t.conf`（草稿已有，补三项、收紧总量）：

```ini
[Journal]
Storage=persistent
Compress=yes
SystemMaxUse=128M
SystemMaxFileSize=16M
RuntimeMaxUse=32M
MaxRetentionSec=7day
RateLimitIntervalSec=30s
RateLimitBurst=1000
```

草稿是 200M/14day；无头服务器日志量小，128M/7day 足够排障，少占 UFS。`Compress=yes` 与 `SystemMaxFileSize=16M` 是 LIBRARIES 点名要补的。RateLimit 防某服务刷屏写爆。

验收：`journalctl --disk-usage; systemd-analyze cat-config systemd/journald.conf`。

### 2.3 fstrim 定时 [建议值]

```ini
# /etc/systemd/system/fstrim.timer.d/10-op3t.conf
[Timer]
OnCalendar=Sun 04:30
RandomizedDelaySec=30min
Persistent=true
```

util-linux 自带 fstrim.timer，overlay 只改时间到周日凌晨低负载时段。构建时 `systemctl enable fstrim.timer`。

验收：`systemctl list-timers fstrim.timer; sudo fstrim -v /`（首跑手动验证 UFS 支持 discard）。

### 2.4 logrotate 与 apt 缓存 [建议值]

`/etc/logrotate.d/op3t`：

```
/var/log/*.log {
    weekly
    rotate 4
    maxsize 10M
    compress
    delaycompress
    missingok
    notifempty
    copytruncate
}
```

apt 缓存清理 `/etc/apt/apt.conf.d/99op3t-clean`：

```
APT::Keep-Downloaded-Packages "false";
```

加上周定时 `apt-get clean`（并入 7.2 维护 timer）。Docker 日志轮转在 6.1 daemon.json 定死，不靠 logrotate。

### 2.5 写放大控制总账

- 日志：journald 128M + Docker 5m×3/容器 + logrotate maxsize，三处封顶。
- 缓存：apt 包不留存、Docker 镜像定期 prune（7.2），overlay 层只增不改。
- 临时文件：/tmp tmpfs。
- 数据库类容器：数据卷放 ext4 正常路径，靠 commit=30 + 自身 WAL；不要把数据库放 tmpfs。
- 验收：`df -h /; du -sh /var/log /var/lib/docker /var/cache/apt`。

---

## 3. CPU / 功耗软件侧

### 3.1 governor：schedutil [已核实建议，CORE-SOC]

内核 fragment 断言 `CONFIG_CPU_FREQ_GOV_SCHEDUTIL=y` 且默认 governor 为 schedutil。无头常开 + 突发负载，schedutil 按调度器负载升频、空闲快速降频，配合 cpuidle 三层修复。保留 powersave/performance 供钉频测试，不烘焙钉频。

可选微调（实测温度高再加，首版不烘焙）：

```bash
echo 500 | sudo tee /sys/devices/system/cpu/cpufreq/policy0/schedutil/rate_limit_us
```

验收：`cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor` 应为 `schedutil`；`cpupower frequency-info`（装 linux-tools-common 时）。

### 3.2 irqbalance：不装 [建议值]

4 核小机器，中断量低，irqbalance 守护进程的唤醒与迁移收益小于它破坏 cpuidle 深睡的代价。WiFi/USB 中断默认亲和足够；若实测单核中断打满再评估。

### 3.3 systemd 资源限额 [建议值]

给 Docker 整体留顶，防容器吃满 4 核饿死 sshd/NM：

```ini
# /etc/systemd/system/docker.service.d/limits.conf
[Service]
CPUQuota=350%
MemoryHigh=4.5G
MemoryMax=5G
```

350% 即留半核给系统。批处理类自建服务用 `CPUQuota=200%`、`Nice=10`、`IOSchedulingClass=idle` 模板。

验收：`systemctl show docker -p CPUQuotaPerSecUSec -p MemoryHigh -p MemoryMax`。

### 3.4 禁睡死三件套 [已核实要求]

构建时执行（overlay 以符号链接形式落盘亦可）：

```bash
systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target
```

`/etc/systemd/logind.conf.d/10-op3t.conf`：

```ini
[Login]
HandleLidSwitch=ignore
HandleSuspendKey=ignore
HandlePowerKey=ignore
IdleAction=ignore
```

验收：`systemctl status sleep.target suspend.target` 应为 masked；`systemd-inhibit --list` 无异常锁。

### 3.5 WiFi 省电与随机 MAC 关闭 [已核实，LIBRARIES/FOUR-PARTY]

`/etc/NetworkManager/conf.d/20-op3t-wifi.conf`：

```ini
[connection]
wifi.powersave=2

[device]
wifi.scan-rand-mac-address=no
wifi.cloned-mac-address=permanent
```

连接级再钉一层（首启注入 WiFi 时执行）：

```bash
nmcli connection modify <连接名> \
  802-11-wireless.powersave 2 \
  802-11-wireless.cloned-mac-address permanent \
  connection.autoconnect-retries 0
```

`powersave=2` 即 disable [已核实，NM 文档]。`autoconnect-retries=0` 表示无限重试，路由器重启后能自己回来。

验收：`iw dev wlan0 get power_save` 应为 off；`nmcli -f GENERAL.HWADDR device show wlan0` 与永久 MAC 一致。

### 3.6 USB autosuspend 关闭 [建议值]

`/etc/udev/rules.d/99-op3t-usb-no-autosuspend.rules`：

```
ACTION=="add", SUBSYSTEM=="usb", TEST=="power/control", ATTR{power/control}="on"
```

OTG 扩展的网卡/存储/串口设备不进 autosuspend，防热插拔后假死。代价是 USB 设备空闲功耗略高，服务器场景可接受。gadget 侧不受此规则影响。

验收：插上 USB 设备后 `cat /sys/bus/usb/devices/*/power/control` 为 `on`。

### 3.7 runtime PM 策略

GPU/Venus 走 runtime PM 自动门控 [已核实，CORE-SOC]，软件侧不额外干预；批处理避免高频小 job 反复唤醒 CPU/GPU，合并成批跑。PCIe WiFi 的 ASPM 已由 cmdline 关（`pcie_aspm=off`），不要在 sysfs 里再开。

---

## 4. 网络软件

### 4.1 NetworkManager 重连 [已核实要求]

- 连接 `autoconnect=yes`、`autoconnect-retries=0`（无限重试）、`autoconnect-priority` WiFi 高于 USB 网卡。
- USB gadget 接口 unmanaged（草稿已有 `10-usb-gadget.conf`，保留）。
- NM 自身 `Restart=on-failure`（Ubuntu 包默认），另加健康检查兜底（5.6）。

验收：重启路由器后观察 `nmcli device status` 自动恢复；`journalctl -u NetworkManager --since -1h`。

### 4.2 DNS：systemd-resolved [已核实取舍，LIBRARIES]

- 装 `systemd-resolved`（显式列包，不靠传递依赖），NM `dns=systemd-resolved`（Ubuntu 默认）。
- `/etc/resolv.conf` 为 resolved stub 软链，构建机 resolv.conf 不得烘焙 [已核实差距]。
- Tailscale `--accept-dns=false`，防 MagicDNS 死锁 [已核实，PITFALLS]。

验收：`resolvectl status; getent hosts ports.ubuntu.com`。

### 4.3 IPv6：保留开启 [建议值]

不关 IPv6：Tailscale、Docker、apt 都能用，关掉反而多一类故障。连接级关临时地址保地址稳定：

```bash
nmcli connection modify <连接名> ipv6.ip6-privacy 0
```

Docker 侧 `ip6tables=false`（6.1），容器默认 IPv4，宿主 IPv6 不受影响。

### 4.4 Tailscale [已核实要求]

```bash
sudo tailscale up --accept-dns=false --accept-routes=false --ssh=false
```

- 内核 WireGuard（fragment `CONFIG_WIREGUARD`），不用 userspace netstack [已核实，CORE-SOC]。
- MTU 不手动改，先用默认；若出现大包丢弃再试 `tailscale set --mtu=1280` 并记录。
- tailscaled 排序：drop-in `After=time-sync.target` + `Wants=time-sync.target`，并启用 `systemd-time-wait-sync.service` [已核实，LIBRARIES]。
- auth key 首启人工注入，不进镜像。

验收：`tailscale status; tailscale netcheck; lsmod | grep wireguard`。

### 4.5 SSH [已核实草稿，补保活]

`/etc/ssh/sshd_config.d/10-op3t.conf`（草稿已有两行，扩充）：

```
PasswordAuthentication no
PermitRootLogin no
PubkeyAuthentication yes
MaxAuthTries 3
ClientAliveInterval 60
ClientAliveCountMax 3
AllowUsers ubuntu
```

`authorized_keys` 占位覆盖问题按 FOUR-PARTY 修：构建注入公钥，overlay 不放占位文件。

验收：`sshd -T | grep -E 'passwordauthentication|permitrootlogin|clientalive'`。

### 4.6 fail2ban：不装 [建议值]

仅密钥登录 + Tailscale/USB 救援面，密码爆破面不存在；fail2ban 多一个常驻进程读日志、防的是已经关掉的门。若将来把 SSH 暴露公网，再装并只封 ssh jail。

### 4.7 防火墙：nftables，不用 ufw [已核实取舍，LIBRARIES]

ufw 与 Docker 的 iptables 链互相踩 [已核实]，不用。用独立 nftables 表管宿主入站，不碰 Docker/Tailscale 的链：

`/etc/nftables.d/op3t.nft`（由 nftables.service 加载，构建时确认 include 方式）：

```
table inet op3t_filter {
    chain input {
        type filter hook input priority 0; policy drop;
        iif "lo" accept
        ct state established,related accept
        iifname "tailscale0" tcp dport 22 accept
        iifname "usb0" tcp dport 22 accept
        iifname "wlan0" tcp dport 22 accept
        ip protocol icmp accept
        ip6 nexthdr icmpv6 accept
    }
}
```

注意：首版若怕把自己锁在外面，先 `policy accept` 只计数，确认三条 SSH 路径都通再切 drop。Docker 发布端口走 FORWARD，不受此 input 链影响；容器端口默认对局域网可见，敏感服务绑 `127.0.0.1` 或 tailscale IP。

验收：`nft list ruleset; sudo nft -c -f /etc/nftables.d/op3t.nft`。

---

## 5. 系统服务

### 5.1 校时：systemd-timesyncd + fake-hwclock [已核实取舍，LIBRARIES]

chrony 不装：精度过剩、多一个守护进程。timesyncd + fake-hwclock 三层兜底（RTC 靠电池、fake-hwclock 存关机时间、NTP 校准）：

```bash
systemctl enable systemd-timesyncd fake-hwclock systemd-time-wait-sync
```

`/etc/systemd/timesyncd.conf.d/10-op3t.conf`：

```ini
[Time]
FallbackNTP=ntp.ubuntu.com time.cloudflare.com pool.ntp.org
```

验收：`timedatectl; timedatectl timesync-status`。

### 5.2 unattended-upgrades [建议值，机制已核实]

只自动打安全补丁，docker 与内核手动：

`/etc/apt/apt.conf.d/20auto-upgrades`：

```
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
```

`/etc/apt/apt.conf.d/52unattended-upgrades-local`：

```
Unattended-Upgrade::Allowed-Origins {
    "${distro_id}:${distro_codename}-security";
};
Unattended-Upgrade::Package-Blacklist {
    "linux-";
    "docker.io";
    "containerd";
    "runc";
};
Unattended-Upgrade::Automatic-Reboot "false";
Unattended-Upgrade::Remove-Unused-Dependencies "true";
```

不自动重启：重启时机人工定（内核自编、重启要确认 WiFi/充电状态）。`linux-` 黑名单是第二道闸，第一道是 5.3 的 pin。

验收：`sudo unattended-upgrade --dry-run --debug 2>&1 | tail -20`。

### 5.3 apt 源与 pin [已核实要求]

源必须含 noble + noble-updates + noble-security（arm64 走 ports.ubuntu.com），草稿缺 updates/security 是致命差距 [已核实]。

`/etc/apt/preferences.d/99-op3t-kernel-pin`：

```
Package: linux-image-* linux-headers-* linux-modules-* linux-generic* linux-virtual*
Pin: release *
Pin-Priority: -1
```

官方内核包永不进系统，自编内核只走 boot 分区手动刷。

验收：`apt-cache policy linux-image-generic docker.io`（前者候选应被 pin 压制）。

### 5.4 snapd / cloud-init：明确不装 [已核实，LIBRARIES]

mmdebstrap minbase 默认不带，保持。构建断言：

```bash
! dpkg -l snapd cloud-init 2>/dev/null | grep -q '^ii'
```

若某依赖硬拉入，`systemctl mask snapd.service snapd.socket cloud-init.service` 并记录原因，不许静默带入。

### 5.5 AppArmor [已核实共识，FOUR-PARTY]

装 `apparmor` 包，内核 fragment 断言 `CONFIG_SECURITY_APPARMOR=y`，cmdline `apparmor=1 security=apparmor`，让 Docker docker-default profile 生效。

验收：`aa-status; docker info | grep -i apparmor`。

### 5.6 watchdog 与健康检查 [已核实按无狗设计，CORE-SOC/FOUR-PARTY]

硬件 watchdog 节点未核实，按无狗设计，分三层：

1. 内核层：`kernel.panic=10`（1.3）。
2. 服务层：关键服务 `Restart=on-failure` + `RestartSec`；健康检查 timer 每 5 分钟探 WiFi/Tailscale/SSH，连续失败先重启 NM、再重启 tailscaled，不直接整机重启。
3. 外部层：外部探活判定 + 智能插座断电重启 [已核实共识]，插座只执行、判定在外部。

健康检查脚本骨架 `/usr/local/sbin/op3t-healthcheck`（定稿时补全计数逻辑）：

```sh
#!/bin/sh
# 探活：默认路由、DNS、tailscaled；失败计数落 /run，达阈值重启对应服务
set -u
fail=0
ip route show default | grep -q . || fail=1
getent hosts ports.ubuntu.com >/dev/null || fail=1
systemctl is-active --quiet tailscaled || fail=1
[ "$fail" -eq 0 ] && { rm -f /run/op3t-health-fails; exit 0; }
n=$(cat /run/op3t-health-fails 2>/dev/null || echo 0); n=$((n+1))
echo "$n" > /run/op3t-health-fails
[ "$n" -ge 3 ] && systemctl restart NetworkManager tailscaled
```

timer：`OnBootSec=5min`、`OnUnitActiveSec=5min`。

若刷机后确认 `/dev/watchdog0` 存在且超时复位实测通过，再加 `/etc/systemd/system.conf.d/10-watchdog.conf` 的 `RuntimeWatchdogSec=60s`，首版不烘焙。

验收：`systemctl list-timers op3t-healthcheck.timer; ls /dev/watchdog* 2>/dev/null`。

---

## 6. Docker 软件层

### 6.1 daemon.json [已核实共识，参数建议值]

`/etc/docker/daemon.json`（草稿缺失，新增）：

```json
{
  "storage-driver": "overlay2",
  "exec-opts": ["native.cgroupdriver=systemd"],
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "5m",
    "max-file": "3",
    "compress": "true"
  },
  "live-restore": true,
  "iptables": true,
  "ip6tables": false,
  "default-address-pools": [
    { "base": "172.30.0.0/16", "size": 24 }
  ],
  "max-concurrent-downloads": 2
}
```

- 日志 5m×3 压缩：每容器封顶约 15MB，老 UFS 友好；草稿无 daemon.json 是点名差距 [已核实]。
- `live-restore`：dockerd 重启/升级时容器不陪葬。
- 地址池避开常见局域网与 USB gadget 的 172.16.42.0/24。
- 并发下载 2：WiFi + UFS 写入别打满。
- 改 daemon.json 后须重启 docker，且只对新建容器生效 [已核实，Docker 文档]。

验收：`dockerd --validate --config-file /etc/docker/daemon.json; docker info | grep -E 'Storage Driver|Cgroup Driver|Logging Driver'`。

### 6.2 容器模板 [建议值]

```yaml
services:
  app:
    image: example/app:latest  # 必须有 linux/arm64 镜像
    restart: unless-stopped
    mem_limit: 1g
    memswap_limit: 1g
    cpus: 2.0
    pids_limit: 256
    logging:
      driver: json-file
      options:
        max-size: "5m"
        max-file: "3"
    security_opt:
      - no-new-privileges:true
```

- `restart: unless-stopped`：断电恢复后自动拉起，手动停的保持停。
- arm64 注意：拉镜像前 `docker manifest inspect <镜像> | grep architecture` 确认含 arm64；只有 amd64 的镜像不要用 qemu 模拟硬跑，性能与功耗都不值。
- 数据卷命名卷或 bind 到 `/srv/<服务>`，备份策略见 7.3；不要把数据库数据放 overlay 可写层。

验收：`docker ps; docker stats --no-stream; docker system df`。

---

## 7. 监控与维护

### 7.1 状态采集 [建议值]

每 5 分钟采一轮落 journal（不另建数据库）：温度、SOC、充电电流、内存、磁盘、WiFi 信号。脚本 `/usr/local/sbin/op3t-metrics` 骨架：

```sh
#!/bin/sh
soc=$(cat /sys/class/power_supply/bq27541-0/capacity 2>/dev/null)
cur=$(cat /sys/class/power_supply/bq27541-0/current_now 2>/dev/null)
temp=$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null)
mem=$(free -m | awk '/^Mem:/{print $3"/"$2"MB"}')
disk=$(df -h / | awk 'NR==2{print $5}')
logger -t op3t-metrics "soc=${soc}% cur=${cur}uA temp=${temp} mem=${mem} disk=${disk}"
```

thermal zone 编号刷机后核实再定稿 [未核实项]。告警阈值（先记日志、外部探活读）：

| 指标 | 警告 | 危险 |
|---|---|---|
| CPU 温度日均 | >50°C | 峰值 >65°C |
| 电池温度 | >35°C | >40°C |
| SOC | 偏离 45–55% | <30% 或 >70% |
| 磁盘使用 | >75% | >85% |
| 内存 available | <800MB 持续 | oomd 触发杀进程 |
| WiFi | 24h 掉线 ≥1 | 重连失败 |

温度/SOC 门槛与 FOUR-PARTY 验收共识一致 [已核实]。

### 7.2 定期维护 timer [建议值]

周日凌晨串行：`fstrim`（2.3）→ `apt-get clean` → `docker image prune -f`（只清悬空镜像，不 `-a` 不清卷）→ journal vacuum 到 128M。全部 `Nice=10`、`IOSchedulingClass=idle`，不与业务抢 UFS。

验收：`systemctl list-timers --all | grep -E 'fstrim|op3t-maint'`。

### 7.3 备份 [建议值]

- 配置：`/etc` 中自改文件清单 + compose 文件 + `/srv` 服务配置，每周 tar 增量到 USB 存储或局域网 NAS，保留 4 份。
- Docker 卷：停容器或用应用自身导出后备份；数据库用 dump，不直接拷数据目录。
- 系统级：boot 镜像与 userdata 备份在刷机流程里两份 sha256 [已核实，FOUR-PARTY]，软件层不重复。
- 密钥：SSH 私钥、Tailscale 状态不进备份包明文；备份包加密或只存可信介质。

### 7.4 内核升级与回滚（软件侧步骤）

1. CI 出新 boot 镜像 + sha256 + release 字符串，本地核对与 modules 目录一致。
2. 机器上先备份当前 boot 分区镜像与 `/lib/modules/$(uname -r)` 清单，确认 USB gadget 救援 SSH 可用。
3. 刷新 boot，重启后按验收清单查：WiFi、充电、cpuidle 计数、Docker、Tailscale、GPU/Venus 记录。
4. 24h soak 不达标（温度/掉线/深睡占比）即刷回旧 boot，不在坏内核上叠修复。
5. apt 永不参与内核升级（5.3 pin），`uname -r` 变化只来自手动刷 boot。

---

## 8. overlay 文件清单总表

| 路径 | 内容摘要 | 草稿已有 | 定稿动作 |
|---|---|---|---|
| `etc/systemd/zram-generator.conf` | zram 2GiB zstd prio100 | 是（ram/2） | 改大小为 `min(ram/3,2048)`，加 discard |
| `etc/sysctl.d/10-op3t.conf` | 转发 + 内存/dirty/panic 参数 | 是（3 行） | 扩充，swappiness 10→100 |
| `etc/systemd/journald.conf.d/10-op3t.conf` | journal 128M/7day/压缩/限速 | 是（200M/14day） | 收紧 + 补 Compress 等 |
| `etc/NetworkManager/conf.d/10-usb-gadget.conf` | usb0 unmanaged | 是 | 保留 |
| `etc/NetworkManager/conf.d/20-op3t-wifi.conf` | powersave=2、关随机 MAC | 否 | 新增 |
| `etc/ssh/sshd_config.d/10-op3t.conf` | 仅密钥 + 保活 + AllowUsers | 是（2 行） | 扩充 |
| `etc/fstab` | noatime,commit=30 + /tmp tmpfs | 否 | 新增 |
| `etc/docker/daemon.json` | overlay2、日志 5m×3、live-restore | 否 | 新增 |
| `etc/systemd/oomd.conf.d/10-op3t.conf` | oomd 阈值 | 否 | 新增 |
| `etc/systemd/system/{ssh,NetworkManager,tailscaled}.service.d/oomd.conf` | ManagedOOMPreference=avoid | 否 | 新增 |
| `etc/systemd/system/docker.service.d/limits.conf` | CPUQuota 350%、MemoryHigh/Max | 否 | 新增 |
| `etc/systemd/logind.conf.d/10-op3t.conf` | 忽略电源键/合盖/空闲动作 | 否 | 新增 |
| sleep/suspend/hibernate/hybrid-sleep mask | 符号链接或构建命令 | 否 | 新增 |
| `etc/udev/rules.d/99-op3t-usb-no-autosuspend.rules` | USB power/control=on | 否 | 新增 |
| `etc/nftables.d/op3t.nft` | 宿主入站过滤 | 否 | 新增（先 accept 计数） |
| `etc/apt/apt.conf.d/20auto-upgrades` | 每日安全更新开关 | 否 | 新增 |
| `etc/apt/apt.conf.d/52unattended-upgrades-local` | security only + 黑名单 + 不自动重启 | 否 | 新增 |
| `etc/apt/apt.conf.d/99op3t-clean` | 不留存下载包 | 否 | 新增 |
| `etc/apt/preferences.d/99-op3t-kernel-pin` | 官方内核包 pin -1 | 否 | 新增 |
| `etc/systemd/timesyncd.conf.d/10-op3t.conf` | FallbackNTP | 否 | 新增 |
| `etc/systemd/system/fstrim.timer.d/10-op3t.conf` | 周日 04:30 | 否 | 新增 |
| `etc/logrotate.d/op3t` | maxsize 10M 轮转 | 否 | 新增 |
| `usr/local/sbin/op3t-healthcheck` + service/timer | 5 分钟探活自愈 | 否 | 新增 |
| `usr/local/sbin/op3t-metrics` + service/timer | 温度/SOC/内存/磁盘采集 | 否 | 新增 |
| `etc/default/op3t-battery-guard` + service + 脚本 | 电池浮充 50% | 是 | 保留（充电优先线） |
| `etc/systemd/system/op3t-usb-gadget.service` + 脚本 | USB 网卡救援 | 是 | 保留 |
| `etc/systemd/system/op3t-firstboot-resize.service` + 脚本 | 首启扩容 | 是 | 保留，补 e2fsck（见差距） |
| `home/ubuntu/.ssh/authorized_keys` | 占位文件 | 是 | **删除**，改构建注入 |

## 9. 与现有 overlay 草稿的差距清单

1. **zram 偏大**：`ram/2` 约 3GiB → `min(ram/3, 2048)`。
2. **swappiness 错误方向**：10 → 100；sysctl 缺 vfs_cache_pressure、dirty、min_free、panic。
3. **journald 未收紧**：200M/14day → 128M/7day，缺 Compress、SystemMaxFileSize、RateLimit。
4. **NM 只做了 usb0 unmanaged**：缺 powersave=2、关扫描/连接随机 MAC、autoconnect-retries=0。
5. **sshd 缺保活与 AllowUsers**；authorized_keys 占位文件必须删（FOUR-PARTY 致命差距）。
6. **无 fstab**：noatime/commit=30、/tmp tmpfs 未落。
7. **无 daemon.json**：Docker 日志无限增长风险未封（LIBRARIES 点名）。
8. **无 oomd 配置与关键服务 avoid**；无 docker.service 资源限额。
9. **无防睡死**：sleep/suspend mask 与 logind ignore 未落（LIBRARIES 点名）。
10. **无 USB autosuspend 规则**；无 nftables 宿主过滤。
11. **无更新策略**：unattended-upgrades、apt 内核 pin、apt clean 全缺；apt 源缺 updates/security 在构建脚本侧修。
12. **无校时 drop-in**：timesyncd/fake-hwclock/time-wait-sync 的 enable 与 FallbackNTP 未落。
13. **无 fstrim 时间调整、无 logrotate、无健康检查/指标采集**。
14. **首启扩容缺 e2fsck 前置**（LIBRARIES 点名），在脚本侧补。

## 10. 验收命令清单

```bash
# 内存 / zram
zramctl; free -h; swapon --show
cat /sys/block/zram0/comp_algorithm
sysctl vm.swappiness vm.vfs_cache_pressure vm.dirty_ratio kernel.panic
systemctl status systemd-oomd --no-pager; oomctl

# 存储 / 日志
findmnt / /tmp; df -h /
journalctl --disk-usage
du -sh /var/log /var/lib/docker /var/cache/apt
systemctl list-timers fstrim.timer --no-pager

# CPU / 防睡死 / WiFi / USB
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor
systemctl status sleep.target suspend.target --no-pager
iw dev wlan0 get power_save
nmcli device status
cat /sys/bus/usb/devices/*/power/control 2>/dev/null

# 网络 / SSH / 防火墙
resolvectl status; getent hosts ports.ubuntu.com
tailscale status; tailscale netcheck
sshd -T | grep -E 'passwordauthentication|permitrootlogin|clientaliveinterval'
nft list ruleset

# 服务 / 更新 / 安全
timedatectl; timedatectl timesync-status
apt-cache policy linux-image-generic docker.io
sudo unattended-upgrade --dry-run --debug 2>&1 | tail -20
aa-status
dpkg -l snapd cloud-init 2>/dev/null | grep '^ii' || echo "snapd/cloud-init absent"

# Docker
dockerd --validate --config-file /etc/docker/daemon.json
docker info | grep -E 'Storage Driver|Cgroup Driver|Logging Driver'
docker ps; docker stats --no-stream; docker system df
```

## 11. 来源

本地调研：`LIBRARIES.md`（包取舍、NM/journald/Docker 要求）、`CORE-SOC.md`（schedutil、zram 1–2GB、watchdog 按无狗、验收门槛）、`FOUR-PARTY.md`（共识与定稿改动）、`PITFALLS.md`（息屏断网、DNS 死锁、日志写爆）。

官方文档：

- 内核 zram：https://docs.kernel.org/admin-guide/blockdev/zram.html
- zram-generator.conf 手册：http://manpages.ubuntu.com/manpages/resolute/man5/zram-generator.conf.5.html
- oomd.conf 手册：https://www.man7.org/linux/man-pages/man5/oomd.conf.5.html
- journald.conf 手册：https://www.freedesktop.org/software/systemd/man/256/journald.conf.html
- NetworkManager.conf 手册：https://networkmanager.dev/docs/api/1.52.0/NetworkManager.conf.html
- NM 802-11-wireless 设置：https://networkmanager.dev/docs/api/1.52.0/settings-802-11-wireless.html
- Docker json-file 日志驱动：https://docs.docker.com/engine/logging/drivers/json-file
- Docker live-restore：https://docs.docker.com/engine/daemon/live-restore
- Docker dockerd 参考：https://docs.docker.com/reference/cli/dockerd
- unattended-upgrades Ubuntu 默认配置：https://github.com/mvo5/unattended-upgrades/blob/main/data/50unattended-upgrades.Ubuntu
