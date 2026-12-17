爸爸，搜到的是内核 cpuidle 通用机制，不是那台机的一手实测；DNS 三次失败不再重试。草稿本地不存在（/root、/workspace 等均无），评审只能基于你贴的文本 —— 凡"未核实"我按未核实写，不编数。下面按 §6 全量输出。

═══════════════════════════════
总体判断
═══════════════════════════════
方向正确、口径克制（GPU/Venus 启用但禁显示、基带默认禁用、公开仓零 blob），但草稿离"可刷、可收日志、可回滚"还差三道硬闸，按重要度：

1. 首启提取流水线是纸面概念，没有落地到文件/脚本/事件顺序。board-2、zap、venus 三个设备签名 blob 的首启生成与 ath10k 重载是全项目最大单点，目前 0 行代码、0 个验证点。
2. 刷机路径会把授权前提用错地方：`fastboot flash userdata` 在 3T 是假成功，必须 TWRP 内 dd 写 by-name/userdata + sha256 读回；而当前无数据线，刷机前所有备份/白名单校验都不可执行 —— 这是硬阻塞，必须先解决线材。
3. CI 没有"防拿错版本"的闭环：kernel release、modules 目录、initramfs 模块路径、lk2nd/固件哈希、board-2 缺失时的降级门禁，目前全是口头断言，没落到 workflow step。

下面分级列。

═══════════════════════════════
致命问题（不修不能刷）
═══════════════════════════════
F1. 首启 blob 提取没有可执行实现（对应 §5-3、§5-4）
- 现状：`scripts/fetch-firmware.sh` 只 curl linux-firmware 的公开文件；`BOARD2_URL` 为空；zap/venus/board-2 既不在仓也不在镜像，只在 §3 被描述为"首启提取/本地注入"。
- 后果：从分区提取 bdwlan30.bin → ath10k-bdencoder 生成 board-2 → 写 /lib/firmware/... → 重载 ath10k 这条链没有脚本、没有参数、没有失败判定。芯片组是 QCA6174，缺定制 board-2 大概率 `ath10k` 探测失败或固件校验失败，WiFi 直接不通，与"重启自动联网"验收目标冲突。
- 需要立即定：bdwlan30.bin 的确切分区路径（modem 分区?）、ath10k-bdencoder names 写法、挂载方式（是否只读）、提取失败是否接受"只 USB 网卡 + 告警"降级。这三项现在都是 [未验证]，必须真机验证后才能写死。
- 不把 blob 打进仓是对的，继续坚持。

F2. 刷机路径当前不可执行（对应 §5-9）
- 现状：无数据线；`fastboot flash userdata` 在 3T 假成功；解锁清数据；需 TWRP 内 dd。
- 后果：备份、白名单、sha256 读回、首启扩容、救砖回退全部依赖数据线，未解决前没有一项能实测。这是执行顺序上的第一阻塞，不是软件能绕的。
- 必须先做：买线/确认线能传数据（不只是充电），再用 A11 ROM 做硬件健康基线（见 §5-9），再谈解锁。

F3. 内核 release 三处一致未做成 CI 硬断言（对应 §5-10）
- 草稿 `LOCALVERSION=-msm8996`，且已有"漏写导致模块目录不一致、initramfs 缺模块、无网络"的实测翻车记录，但 CI 只"校验部分符号"，没断言三处 release 一致。
- 后果：刷上去 boot 起来了但没网，且日志回收不到（SSH 不通 = 日志拿不到）。这是会让整个验收循环瘫痪的问题。
- 必须补：kernel `uname -r`（从 Image 或 config 推导）、`/lib/modules/<release>/`、initramfs 内 `modules.dep` 路径三者用同一 `KERNEL_RELEASE` 变量生成 + CI diff 断言。

F4. SSH host key / machine-id 烘焙进镜像（对应 §5-6）
- 草稿 overlay 有"authorized_keys 占位可能覆盖注入公钥"和"host key/machine-id 可能烘焙进镜像"两条自认致命差距，但没给修复顺序。
- 后果：所有设备同一 host key（安全+Tailscale 身份冲突）+ 注入公钥被占位覆盖导致首启 SSH 进不去 = 又一轮"起不来、日志收不到"。

═══════════════════════════════
重要问题
═══════════════════════════════
I1. 内核点版本与 idle 三层未核实（§5-1）：6.12.95 落后约 27 个 point [需验证]；arttttt 分支顶端是否含 ACD 修复、cluster/system idle 默认开关、与文章最终形态是否一致，全靠调研文字，无 git diff 证据。43.3°C/1.32W 是他人实测，不能当本机验收基线。

I2. config 来源与 olddefconfig 静默丢符号（§5-2）：pmaports config URL 未钉版；fragment 缺 schedutil、ARM_PSCI_CPUIDLE、WireGuard、AppArmor、CRYPTO_ZSTD、FW_LOADER_COMPRESS_ZSTD、DRM_MSM、VIDEO_QCOM_VENUS、QRTR 等核心项，若依赖 base config 而 olddefconfig 丢符号，CI 不查就等于没有。

I3. GPU/Venus 启用链未实测（§5-4）：DTS 声明 zap 但缺文件可能 permission violation 甚至 crash；显示全关后 `/dev/dri/renderD128` 是否创建 [未验证]；Venus 本机 ffmpeg/GStreamer 未测。首启提取若与 WiFi blob 共用流水线，失败边界必须分开定义。

I4. 基带实验边界未定（§5-5）：QRTR 预装不启 vs 不装两派冲突未裁；EFS 备份、只读、启动顺序、L1–L5 逐级门禁全无脚本。按无头服务器定位，实验应排首版后。

I5. rootfs 缺项集中爆发（§5-6）：apt 只有 release pocket 缺 updates/security；resolved/timesyncd 未拆包；fake-hwclock、NM 省电/MAC、suspend mask、apt pin、Docker daemon.json、resolv.conf 恢复都只在"已知差距"列表里，没有落到具体 overlay 文件和脚本顺序。

I6. boot/initramfs 门禁口径冲突（§5-7）：initramfs ≤16M（mido）vs kernel 解压后+initramfs+DTB ≤50MiB（lk2nd 文档）；草稿用双门禁 16M/60MiB，但 lk2nd 22.0 是否 legacy、appended DTB、双面板 DTB 都没真机核实。三个门禁数字本身也需要按实际 lk2nd 版本重算。

I7. rootfs 布局未定稿（§5-8）：单 ext4 + PARTLABEL vs 嵌套 GPT/extlinux 二选一没拍；sdf5 是否纳入救援未定；4Kn block 4096、首启 resize2fs、noatime、加密 footer 覆盖都缺断言。

I8. 产物分发与日志回收没有闭环（§5-11）：artifact 分卷还是 Release 为主未定；镜像零 blob 时刷机端完整性校验、版本对应、首启提取日志如何跨网络回收都没设计。SSH 不通时日志拿不到，必须预留 USB gadget 网卡或串口日志路径。

I9. 验收门槛缺可测方法（§5-12）：日均≤50°C/峰≤65°C、SOC 45–55% 漂移≤5%、深睡≥80%、零掉线、Docker 三件套、USB 拔插10次 —— 这些数字本身合理，但"深睡≥80%"怎么从 cpuidle sysfs 取值、"电池≤35°C"从哪个 thermal zone 读、watchdog 无狗时用外部探活还是智能插座，全都没定测量命令。无狗兜底必须选一个，不然"连跑一周不掉线"无法判定。

═══════════════════════════════
逐条回答 §5 十二问
═══════════════════════════════

Q1 内核基线
- 不拍"钉哪个 commit"：本地无仓库、GitHub 直连失败，commit hash 属 [需验证]，不能编。定稿原则是：基线钉 arttttt 分支顶端**一个具体 commit sha**（从 `git rev-parse HEAD` 取，写进 `config/build.env` 的 `KERNEL_COMMIT=`），不用分支名。
- 版本线：先用 6.12.95 实机线（已有同机型先例 + LTS 到 2028-12-31 [需验证]），不先升 6.12 最新 point —— 升 point 会同时引入未知回归，和 ACD/LVS2 回移叠加后无法归因。把升级作为第二个里程碑。
- cpuidle 三层核实：`git diff <base>..<head> -- drivers/cpuidle drivers/soc/qcom` + `git log -p --grep='idle|L2|cluster'` 逐提交看；CI 断言 `CONFIG_ARM_PSCI_CPUIDLE=y`、cluster/system idle 驱动是否 `obj-y` 编入、smp.c IPI 守卫是否存在。文章描述与分支顶端差异逐提交核对，没核对前不写"已含"。
- ACD 修复： cherry-pick 单 commit（上游 2026-11 修复对应那个 commit），不 cherry-pick 全系列，减少冲突面。吞吐验收脚本：固定核频跑 `openssl speed -evp aes-256-gcm` 或 `sysbench cpu --cpu-max-prime=20000 run`，对比标称频率应得吞吐；半频 bug 特征是"报告频率正常但吞吐约一半"，所以断言 should be `实测/理论 ≥ 0.85`，低于则判 ACD 复发。具体阈值需先在一台正常 x86 或已知好内核上标定 [需验证]。

Q2 config 来源
- 选 arm64 defconfig + fragment，不依赖 pmaports config：理由是可复现、可审计，pmaports 现行 config 逐项与 olddefconfig 丢符号风险未清。代价是要自己补全 SoC 项，但补全项明确（下面）。若坚持 pmaports，必须 `git clone --depth 1` 后 `git rev-parse HEAD` 钉 commit 并存档到 artifact。
- fragment 必补符号（按 §3 需核实项）：
  ```
  CONFIG_CPU_FREQ_GOV_SCHEDUTIL=y
  CONFIG_ARM_PSCI_CPUIDLE=y
  CONFIG_WIREGUARD=y
  CONFIG_SECURITY_APPARMOR=y
  CONFIG_CRYPTO_ZSTD=y
  CONFIG_FW_LOADER_COMPRESS_ZSTD=y
  CONFIG_DRM_MSM=y
  CONFIG_VIDEO_QCOM_VENUS=y
  CONFIG_QRTR=y
  ```
  另核对 Docker/cgroup/BPF/nftables/TUN/zram/UFS/ext4/thermal/watchdog/SMBCHG/BQ27XXX/pstore 已在 fragment。GPU 相关 `CONFIG_DRM_MSM`、`CONFIG_QCOM_A530` 类符号名需 `make menuconfig` 实际确认 [需验证]。
- CI 防丢符号：build-kernel.sh 在 `make olddefconfig` 后、`merge_config.sh` 后各跑一次断言：
  ```
  while read -r sym; do
    grep -q "^${sym}=y$" .config || { echo "MISSING $sym"; exit 1; }
  done < config/required-symbols.txt
  ```
  把上面清单写进 `config/required-symbols.txt`，每次 CI 必跑。

Q3 board-2 首启提取
- 三件事都不知道精确值，按 [需验证] 处理，不写死：bdwlan30.bin 路径、ath10k-bdencoder names、modem 分区挂载点。
- 落地方案（需真机确认参数后填 [REPLACE:路径]）：
  1. 首启 systemd oneshot：`/usr/local/libexec/extract-blobs.sh`，读 `/dev/disk/by-partlabel/modem` 或 [REPLACE:分区]，只读挂载。
  2. 定位 bdwlan30.bin：[REPLACE:确切路径]，复制到临时目录。
  3. `ath10k-bdencoder -i bdwlan30.bin -o board-2.bin -n [REPLACE:names]`，names 格式需查 ath10k-bdencoder 帮助 [需验证]。
  4. 写 `/lib/firmware/ath10k/QCA6174/hw3.0/board-2.bin`（路径需验证，不同 hw 版本不同）。
  5. `modprobe -r ath10k_pci && modprobe ath10k_pci`（若已内置则无法卸载，需设计成首次启动前注入，即 initramfs 阶段）。
  6. 验收：`iw dev` 看到 wlan0、`iw phy | grep -A5 Band` 看法规域、`iw dev wlan0 scan` 看信道；法规域信道验收用 `iw reg get` 与扫描结果对照目标国家码。
- 失败降级：接受"只 USB 网卡 + 告警"，但必须写日志到 `/var/log/firstboot-blobs.log` 并 `logger -p daemon.err`；USB gadget 网卡 172.16.42.1 保持可用作为唯一管理面。这是 F1 的最小可接受降级，不是默认成功路径。

Q4 GPU/Venus 启用链
- 合并流水线：可以共用一个 `extract-blobs.sh`，但三个 blob 的成功/失败必须独立记状态（board-2 / a530_zap / venus 三个独立 exit code），一个失败不阻断另外两个的尝试。
- 包清单照 §3，不装 mesa-vulkan-drivers。
- mdp/mdss 先禁用（按 §3 DTS 建议），但 render node 是否生成 [未验证]：首启脚本检查 `/dev/dri/renderD128`，不存在则回退——保留 mdp/mdss、只关 DSI/PHY，重新生成 DTB 刷 boot。这个回退要能远程触发（SSH 进不去时由 USB 网卡进）。
- 验收命令：
  ```
  glxinfo -B              # 需 DISPLAY 或 EGL_PLATFORM=surfaceless
  eglinfo -B -p surfaceless
  ffmpeg -h encoder=h264_venus   # 存在即 Venus 编码器注册
  ffmpeg -f lavfi -i testsrc -c:v h264_venus -t 5 /tmp/venus.mp4
  v4l2-ctl --list-formats-out   # Venus M2M 格式
  ```
- 失败降级阈值：GLES 离屏跑不出 → 记录但不停机（非无头必需）；Venus 编解码失败 → 记录，软件编码兜底；两者都不影响 SSH/Docker/Tailscale 验收。唯一硬要求是 GPU blob 缺失不能让内核 crash —— 若 DTS 声明 zap 但文件缺失会 permission violation/crash，则首版 DTS 先不声明 zap，等提取链稳定再开。

Q5 基带实验边界
- QRTR 一组：预装不启（装包但 systemctl disable 所有相关 service），理由是不装的话实验时要改镜像、重装、重刷，代价大；预装不启只是多占几十 MB 镜像空间，存储不是约束。注意 §3 有 REPO-INVENTORY 与 LIBRARIES 冲突，按"预装不启"裁决并记录理由。
- 实验排首版后，不进首版。
- 门禁与回滚脚本骨架：
  ```
  EFS_BACKUP=/root/backup/efs-$(date +%F).img
  dd if=/dev/disk/by-partlabel/modemst1 of=$EFS_BACKUP bs=4096
  mount -o ro /dev/disk/by-partlabel/modem /mnt/modem  # EFS 只读
  echo 1 > /sys/class/remoteproc/remoteproc0/state     # L1 启动
  # L2 QRTR: qrtr-ns -d; L3 QMI; L4 SIM; L5 注网
  ```
  每级门禁通过后写 `/var/lib/modem-level` 标记，失败则 `echo 0 > .../state` 并回滚到上一级。短信目标不建议做：复位/功耗风险不对等，无头服务器不需要。蜂窝数据因 IPA v2.5 未进主线，6.12 基本不通，不列入目标。

Q6 rootfs 定稿
三处致命差距修到具体文件/顺序：
1. authorized_keys 覆盖：`scripts/build-rootfs.sh` 注入公钥必须在 overlay 复制**之后**执行，且 overlay 里不放占位 authorized_keys（改成 `README` 说明或空文件由注入覆盖）。顺序：`cp -a overlay/ $ROOTFS/` → `install -m 700 -d /root/.ssh` → 从 workflow 变量写 `authorized_keys`。
2. host key/machine-id：在首启 oneshot 里生成，不烘焙：
   - `scripts/firstboot.sh` 首行判断 `/etc/firstboot-done` 不存在才执行。
   - `rm -f /etc/ssh/ssh_host_* /etc/machine-id`；`ssh-keygen -A`；`systemd-machine-id-setup`。
   - `touch /etc/firstboot-done`。
   - 注意：`systemd-machine-id-setup` 若 /etc/machine-id 是空文件会复用空值，必须先删。
3. apt pockets：在 overlay `etc/apt/sources.list.d/ubuntu.sources` 写全 noble / noble-updates / noble-security 三个 pocket（Ubuntu 24.04 用 deb822 格式）。
其余落点：
- resolved/timesyncd 拆包：overlay `etc/systemd/timesyncd.conf` + `systemctl enable systemd-timesyncd`；tailscaled unit 加 `After=time-sync.target`。
- fake-hwclock：apt 装 `fake-hwclock`，`systemctl enable fake-hwclock`。
- NM 省电/MAC：overlay `etc/NetworkManager/conf.d/99-headless.conf`：
  ```
  [connection]
  wifi.powersave=2
  wifi.scan-rand-mac-address=no
  ethernet.cloned-mac-address=preserve
  wifi.cloned-mac-address=preserve
  ```
  每连接 `802-11-wireless.mac-address=` 设 permanent; `autoconnect-retries=0`（通过 nmcli 或 conf.d）。
- suspend mask：`systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target` 在 chroot 内执行；logind.conf 设 `HandlePowerKey=ignore HandleSuspendKey=ignore HandleLidSwitch=ignore`。
- apt pin：`/etc/apt/preferences.d/kernel`：
  ```
  Package: linux-image-* linux-headers-* linux-modules-*
  Pin: release a=noble
  Pin-Priority: -1
  ```
- Docker daemon.json：`/etc/docker/daemon.json` 设 `"log-driver":"json-file"`, `"log-opts":{"max-size":"10m","max-file":"3"}`，限日志。
- resolv.conf：不用 systemd-resolved 的 stub 127.0.0.53（Docker/Tailscale MagicDNS 冲突），直接让 NetworkManager 管理 `/etc/resolv.conf` 或首启写死 nameserver；Tailscale 用 `--accept-dns=false` 避免接管。
- docker.io vs docker-ce：用 docker.io（Ubuntu noble 仓库版），理由是与系统 cgroup/systemd 集成更稳、apt 可管理；compose v2 用 `docker-compose-plugin`。代价是版本略旧，无头服务器够用。
- AppArmor：装（内核 fragment 已含 `CONFIG_SECURITY_APPARMOR=y`，装 `apparmor` 包），Docker 默认 profile 能用，加固成本近零。

Q7 boot/initramfs
- lk2nd 版本：钉 22.0 但必须验 legacy 与 sha256 —— 下载时记录 sha256 到 `config/firmware.sha256`，CI 断言；legacy 身份 [需验证]，验证方法：刷入后看 lk2nd 启动日志（串口）是否报告 legacy image 或查 lk2nd 源码 tag 说明。不能把"22.0 是 legacy"当事实写死。
- initramfs 模块清单：从实际需要的驱动生成，不全打包：
  ```
  ufs, ext4, xhci, configfs, usb_f_ecm/rndis/ncm (按 gadget 选择),
  ath10k_pci, ath10k_core, bq27xxx_battery, smbchg (按实际驱动名)
  ```
  驱动名需从 `make modules` 产物反查 [需验证]。busybox 来源：initramfs-tools 默认生成，或 `apt install busybox-static` 后手工塞 `/usr/lib/initramfs-tools/bin/busybox`。
- 三个门禁写进 `scripts/build-rootfs.sh` 末尾：
  ```
  INITRAMFS_MAX=16M      # mido 口径
  BOOT_TOTAL_MAX=60MiB   # 草稿口径
  LK2ND_KERNEL_DTB_MAX=50MiB  # lk2nd 文档口径: 解压kernel+initramfs+DTB
  stat -c%s initrd.img | awk '$1>16*1024*1024{exit 1}'
  stat -c%s boot.img | awk '$1>60*1024*1024{exit 1}'
  ```
  50MiB 门禁需把 kernel 解压后大小算进去：`gzip -dc Image.gz | wc -c` + initramfs + DTB ≤ 50MiB。三个门禁并存取最严。
- appended DTB 与双面板 DTB：草稿用 mkbootimg，DTB 单独 appended 到 kernel 末尾（`cat Image.gz dtb > Image.gz+dtb` 或 mkbootimg `--dtb`），识别未实测 [需验证]。双面板：s6e3fa3/s6e3fa5 各生成一份 DTB，放 `/boot/fdtdir/`，若走 lk2nd extlinux 则让 lk2nd 按 compatible 选 [需验证]；若走 appended，则默认选一份，另一份做救援 boot.img 备用。首版只做一份（按常见变体），第二份作为 artifact 备用不默认刷。

Q8 rootfs 布局
- 定稿：单 ext4 + PARTLABEL=userdata，不用嵌套 GPT/extlinux。理由：少一层引导复杂度，4Kn UFS 上嵌套 GPT 有分区对齐坑；代价是分区扩容只能首启 resize2fs，不能动态加分区，无头服务器够用。
- sdf5：不纳入首版救援（storage broken 个例 + 未核实），作为可选 artifact 暂存区，等真机验证后再定。
- 断言：
  ```
  tune2fs -l /dev/disk/by-partlabel/userdata | grep 'Block size: 4096'
  e2fsck -fy /dev/disk/by-partlabel/userdata
  resize2fs /dev/disk/by-partlabel/userdata   # 不带数字
  mount -o noatime /dev/disk/by-partlabel/userdata /mnt
  ```
  加密 footer 覆盖：`fastboot erase userdata` 不做（会破坏 footer 语义）；刷机脚本第一步 `dd if=/dev/zero of=by-name/userdata bs=4096 count=1` 覆盖 footer 前 4096 字节，再写镜像。需验证 3T 的 footer 大小 [需验证]。
- root=PARTLABEL 覆盖：`console=... root=PARTLABEL=userdata ...` 保留，但需在真机验证 bootloader 是否追加第二个 root=，若是则内核取最后一个 —— 串口日志 `cat /proc/cmdline` 确认只有一个 root=。

Q9 刷机与备份
精确顺序（无数据线前全部不可执行，标阻塞）：
1. [阻塞] 解决数据线（能传数据）。
2. A11 ROM 健康基线：先用仍维护的 A11 ROM 启动、跑 WiFi/充电/USB/存储基本测试，确认硬件没坏，再解锁。理由：屏幕坏但无头可测，避免刷了一堆发现是硬件问题。
3. 解锁：`fastboot oem unlock`（OOS 会清数据，已接受）。
4. 全分区备份（两份，不同介质），至少：modemst1, modemst2, fsc, fsg, persist, modem, boot, recovery：
   ```
   for p in modemst1 modemst2 fsc fsg persist modem boot recovery; do
     fastboot oem backup 2>/dev/null || true   # 若无此命令
     dd if=/dev/block/bootdevice/by-name/$p of=backup/$p.img bs=4096
     sha256sum backup/$p.img | tee backup/SHA256SUMS
   done
   ```
   注意：若只能进 TWRP，用 `adb shell dd`，不是 fastboot。
5. GPT/serial/加密 footer 校验：`sgdisk -v /dev/block/bootdevice`，记录 `fastboot getvar serialno`，footer 前 4096 字节 hexdump 存档。
6. TWRP 版本 [需验证]，确认支持 3T 和 by-name 路径。
7. dd 白名单硬编码：脚本只允许写 `boot` 和 `userdata` 两个 by-name 节点，打印每个分区大小：
   ```
   case "$part" in boot|userdata) ;; *) echo "REFUSED $part"; exit 1;; esac
   blockdev --getsize64 /dev/block/bootdevice/by-name/$part
   ```
8. boot 用 fastboot 刷：`fastboot flash boot boot.img`（可刷）。
9. userdata 用 TWRP 内 dd：
   ```
   adb shell "dd if=/sdcard/userdata.img of=/dev/block/bootdevice/by-name/userdata bs=4096"
   adb shell "dd if=/dev/block/bootdevice/by-name/userdata bs=4096 | sha256sum"
   sha256sum userdata.img
   ```
   读回 sha256 必须一致，否则重刷。
10. 救砖回退：备份的 boot/recovery/modem 等原样 dd 回去，再刷回 A11 ROM。回退脚本与刷机脚本同一白名单机制。

Q10 CI 断言
- 放 `scripts/ci-verify.sh`，在 workflow 里分两个 job（kernel job / rootfs job），artifact 衔接用同一 `BUILD_ID`：
  - kernel job 末尾断言：release 三处一致、`required-symbols.txt` 全过、DTB `dtc -I dtb -O dts` 能反编译、boot.img ≤60MiB、kernel 解压+initramfs+DTB ≤50MiB。
  - rootfs job 依赖 kernel job 的 artifact，用 `BUILD_ID` 命名（`kernel-$BUILD_ID.tar.zst`、`rootfs-$BUILD_ID.tar.zst`），下载时断言文件名含同一 BUILD_ID，防拿错版本。
  - 存档：`dpkg-query -W` 输出所有包版本到 artifact；工具链版本 `gcc --version | head -1`、`mmdebstrap --version`、mkbootimg 版本记录。
  - lk2nd/firmware 哈希：`sha256sum -c config/firmware.sha256`。
  - actions 钉版：`uses: actions/checkout@v4` 等用完整 commit sha 而非 tag [需验证具体 sha]。
- kernel release 断言具体命令：
  ```
  REL=$(grep '^CONFIG_LOCALVERSION' .config | cut -d'"' -f2)
  test -d "rootfs/lib/modules/6.12.95${REL}"
  grep -q "6.12.95${REL}" rootfs/lib/modules/6.12.95${REL}/modules.dep
  ```
- DTB 反编译：`dtc -I dtb -O dts -o /dev/null oneplus3t.dtb`。
- boot 大小门禁见 Q7。

Q11 产物分发
- 选 Release 为主、artifact 为辅：GitHub Actions artifact 有 90 天过期和大小限制，Release 适合长期分发。镜像 zstd 分卷放 Release，配 `SHA256SUMS` + 版本对应表（BUILD_ID → kernel commit → config commit → rootfs 包清单哈希）。
- 零 blob 完整性校验：刷机端下载后 `sha256sum -c SHA256SUMS`，确认 BUILD_ID 对应；首启提取日志回收：
  - 有网络时 `journalctl -u firstboot-blobs.service > /var/log/firstboot-blobs.log`，SSH 拉回。
  - 无网络时 USB gadget 网卡 172.16.42.1 起来后 `scp root@172.16.42.1:/var/log/firstboot-blobs.log .`。
  - 串口（若有）作为最后兜底。
- 版本对应：镜像内写 `/etc/op3t-build-id`（BUILD_ID），首启日志开头打印它，回收后核对 Release 表。

Q12 验收标准
采用建议门槛，但补测量命令；无狗兜底选外部探活（智能插座 watch = TCP 端口探活 + 定时断电重启），理由：智能插座只能断电不能判断"掉线但还活着"，外部探活能检测 SSH/Tailscale 端口不通并触发插座断电。
- 24h/7天量化门槛（采纳，补测量）：
  ```
  # 温度：日均 ≤50°C，峰 ≤65°C
  cat /sys/class/thermal/thermal_zone*/temp        # 单位毫摄氏度，取 CPU 对应 zone [需验证 zone 编号]
  # SOC 45–55%，漂移 ≤5%
  cat /sys/class/power_supply/bq27541-0/capacity   # 路径需验证
  # 电池 ≤35°C
  cat /sys/class/power_supply/bq27541-0/temp
  # 深睡 ≥80%
  cat /sys/devices/system/cpu/cpuidle/state*/usage  # deep state 命名需验证
  深睡占比 = deep_usage / sum(all_state_usage) ≥ 0.80
  # 零掉线：外部探活脚本每 60s nc -z host 22 和 tailscale ping
  ```
- Docker 三件套：容器出网（`docker run --rm alpine ping -c1 1.1.1.1`）、端口映射（`docker run -d -p 8080:80 nginx` + curl）、Tailscale 同时通（`tailscale ping <peer>`），重启后仍通。
- GPU/Venus：见 Q4 命令，记录通过/失败但不作为硬闸。
- reboot 干净：`reboot -f` 后 5 分钟内 SSH/Tailscale 恢复、日志无 `Call trace`/`Oops`。
- USB 拔插 10 次：gadget 网卡每次重新枚举后 172.16.42.1 可 ping、SSH 可连。
- 断电自启：外部探活检测到离线 → 智能插座断电 10s → 上电 → 5 分钟内恢复，计为一次成功自愈；7 天内 ≥1 次实测。
- 注：所有 [需验证] 项（thermal zone、bq27541 路径、deep state 名）需在真机首启后先跑一次采点脚本确认，不能拿本评审当事实。

═══════════════════════════════
建议定稿改动（文件/参数/命令/workflow step）
═══════════════════════════════
按依赖顺序，一条任务一次验证：

T1 `config/build.env`：`KERNEL_COMMIT=<git rev-parse 实取值>`、`KERNEL_VERSION=6.12.95`、`PMAPORTS_COMMIT=<实取值>`、`LK2ND_VERSION=22.0`、`BUILD_ID` 由 CI 生成。验：`source config/build.env && test -n "$KERNEL_COMMIT"`。
T2 `config/required-symbols.txt`：写 Q2 的 9+ 个符号。验：build-kernel.sh 跑完 `while read` 断言全过。
T3 `scripts/build-kernel.sh`：钉 commit clone、`olddefconfig` + merge fragment 后跑 Q2 断言；输出 `kernel-release` 文件。验：release 文件内容 = `6.12.95-msm8996`。
T4 `scripts/fetch-firmware.sh`：公开部分钉 commit（linux-firmware sha256），`BOARD2_URL` 改为 `[REPLACE:本地路径]` 且默认空。验：`sha256sum -c config/firmware.sha256`。
T5 `scripts/build-rootfs.sh`：按 Q6 重排 overlay/注入顺序；首启 oneshot 生成 host key/machine-id；加 apt 三 pocket、fake-hwclock、NM conf、suspend mask、apt pin、daemon.json、resolv.conf；写 `/etc/op3t-build-id`。验：`chroot rootfs systemctl list-unit-files | grep enabled` 逐项对。
T6 `scripts/firstboot-blobs.sh`（新建）：Q3+Q4 流水线，三个 blob 独立 exit code，日志 `/var/log/firstboot-blobs.log`。验：真机上 `journalctl -u firstboot-blobs.service` 三段状态。
T7 `scripts/ci-verify.sh`（新建）：Q10 全部断言。验：本地先在 artifacts 目录跑一遍返回 0。
T8 `.github/workflows/build.yml`：两个 job + BUILD_ID 衔接 + actions sha 钉版。验：`act` 或推 CI 看两个 job artifact 名含同一 BUILD_ID。
T9 `scripts/flash.sh`（新建，TWRP 内跑）：Q9 白名单 + sha256 读回。验：白名单拒绝测试 `flash.sh recovery` 输出 `REFUSED`。
T10 `scripts/soak-metrics.sh`（新建）：Q12 采点脚本，输出到 `/var/log/soak.csv`。验：首启后跑 5 分钟产生非空 csv。

═══════════════════════════════
验收标准
═══════════════════════════════
最终交付必须同时满足（缺一不算完成）：
1. CI 全绿：T3/T7/T8 全过，artifact 名 BUILD_ID 一致，release 三处一致。
2. 刷机可回滚：T9 白名单拒绝测试通过；备份两份 sha256 一致；A11 基线先跑过。
3. 首启可达：SSH（USB 网卡 172.16.42.1）+ Tailscale 至少一条通，host key/machine-id 每次刷机唯一。
4. WiFi：board-2 提取成功且 `iw reg get`/扫描信道符合目标域；若降级只 USB 网卡，日志有明确告警且已回收。
5. GPU/Venus：按 Q4 命令记录通过/失败，不阻塞。
6. 浸泡：24h 与 7 天门槛按 Q12 命令采点，日均≤50°C/峰≤65°C、SOC 45–55% 漂移≤5%、深睡≥80%、零掉线、Docker 三件套通过、reboot 干净、USB 拔插10次通过、断电自愈≥1次。
7. 所有 [需验证] 项在真机首启后转为实测值并更新定稿文档，未转前不得写成事实。

补一段本轮证据留痕，接在"验收标准"之后：

本轮工具执行记录（可复核）：
- `search_files /root` 匹配 `*oneplus*`、`build.env`：total_count=0
- `search_files /workspace` 匹配 `build.env`：total_count=0
- `terminal find /root /workspace /home /opt /tmp -maxdepth 3 -iname '*oneplus*' -o -iname 'build.env' -o -iname 'kernel-fragment.config' -o -iname 'build-kernel.sh'`：四目录均无输出，exit_code=0
- `web_search` 共 6 次：3 次 Tavily DNS 失败（`Temporary failure in name resolution`），1 次只返回 cpuidle 通用机制文档（arthurchiao / docs.kernel.org / cnx-software），未命中那台机的一手实测，1 次命中 googlesource msm 内核 `lpm-levels.c`（下游 L2/SCM idle 机制旁证，非 arttttt 分支证据），1 次重复失败后停止重试
- `tool_call mcp__dsh_bridge__find_dsh_plugin`：被拒（该工具已在模型工具列表中，不需 deferrable 路由），未产生检索结果

结论边界：本评审全部基于你贴的文本，未读取到本地草稿、未取得 GitHub 一手证据。所有 commit sha、lk2nd legacy 身份、bdwlan30 路径、ath10k-bdencoder names、thermal zone 编号、bq27541 sysfs 路径、deep idle state 名、6.12 最新 point 数值、branch 顶端 diff 与 ACD 回移状态，均为 [需验证]/约，不得在定稿文档中写成事实。上一轮回答中引用的 43.3°C、1.32W、65.2–68.1°C、27 个 point、2028-12-31 均来自你提供的包内描述，本轮未独立证实。

[Next: 若要把本评审落成文件，下一步从 T1 config/build.env 的可填占位项开始，需先提供 arttttt 分支 `git rev-parse HEAD` 实取值]
