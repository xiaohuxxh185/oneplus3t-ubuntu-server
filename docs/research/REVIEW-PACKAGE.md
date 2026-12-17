# 一加 3T Ubuntu Server 四方评审包

日期：2026-12-17。用户口径：**要的是 Ubuntu 类原生系统，也就是原生 Linux 系统**。目标路线只有主线内核 + Ubuntu arm64 rootfs；Android 高版本 ROM 只作硬件行为、固件与 boot 参数参考，不作目标路线，也不把 Android + Termux/proot 列为正式 fallback。评审对象是本地草稿与六份调研的合并结论；尚未推送、未触发 CI、未刷机。公开仓已建：`xiaohuxxh185/oneplus3t-ubuntu-server`。本包不含密码、密钥、WiFi 凭据或设备私密校准数据。

## 1. 目标与已定约束

- 设备：一加 3T，msm8996/骁龙 821，6GB RAM，UFS 2.0，屏幕损坏，按无头服务器设计；当前无数据线，刷机阶段再解决。
- 系统：类 Ubuntu 原生系统，不是 Ubuntu Touch、Termux/proot 或 Halium。Ubuntu 24.04 noble arm64、systemd、apt/glibc、SSH、Docker、Tailscale。
- 内核/引导草稿：`arttttt/linux-op3t` 的 `op3t/6.12`（Makefile 6.12.95）+ lk2nd 占 boot 前 512KiB、主线 boot.img 放 512KiB 偏移后。
- GPU 口径已更新：**默认启用 Adreno 530 + Venus 加速，禁用显示通路**；不要桌面、相机、通话。基带默认禁用，控制面只作实验；蜂窝数据不作主链路。
- 编译：GitHub Actions `ubuntu-24.04-arm` 原生 arm64，公开仓。密码、WiFi 密码、Tailscale key、设备签名 blob、定制校准文件不进仓、不烘焙镜像；SSH 公钥可由 workflow 变量注入，首启 USB gadget 网卡 172.16.42.1 登录。
- 验收目标：重启自动联网、SSH/Docker/Tailscale 通、电池约 50% 浮充、待机约 45°C、连跑一周不掉线。

## 2. 草稿现状

- `config/build.env`：内核分支未钉 commit；pmaports config URL 未钉版；lk2nd 暂钉 22.0；cmdline 为 `console=ttyMSM0,115200 earlycon root=PARTLABEL=userdata rootwait rw pcie_aspm=off pci=nomsi`；mkbootimg base `0x80000000`、pagesize 4096、kernel offset `0x8000`、ramdisk offset `0x02200000`、tags offset `0x02000000`、header v0；rootfs 单 ext4、block 4096、4GiB 首启扩容；`BOARD2_URL` 为空。
- `config/kernel-fragment.config`：LOCALVERSION `-msm8996`，含 systemd、Docker/cgroup/BPF/nftables、TUN、zram、USB configfs ECM/RNDIS/NCM、ath10k 模块、UFS/ext4、CPU idle/freq、thermal、watchdog、SMBCHG/BQ27XXX、pstore；未显式含 schedutil、ARM_PSCI_CPUIDLE、WireGuard、AppArmor、CRYPTO_ZSTD、GPU/Venus、QRTR/modem 等核心项，可能依赖 pmaports base config。
- `scripts/build-kernel.sh`：浅克隆分支，拉 pmaports config，olddefconfig 后 merge fragment 并校验部分符号，产 Image.gz、oneplus3t DTB、modules、config、kernel-release。
- `scripts/fetch-firmware.sh`：未钉版 curl linux-firmware ath10k 文件，可选 BOARD2_URL 下载定制 board-2.bin。
- `scripts/build-rootfs.sh`：mmdebstrap noble，chroot 装 systemd/OpenSSH/NetworkManager/docker.io/Tailscale/zram 等，注入模块/固件/overlay，生成精简 initramfs，mkbootimg 组 boot，合并 lk2nd，生成单 ext4 userdata 镜像并 zstd 分卷。
- overlay：USB gadget、电池限充、首启扩容、journal 限量、zram、sshd 仅密钥、authorized_keys 占位。已知三处致命差距：占位 authorized_keys 可能覆盖注入公钥；SSH host key/machine-id 可能烘焙进镜像；apt 只有 noble release pocket，缺 updates/security。另缺 suspend mask、NM WiFi 省电/MAC 固定、fake-hwclock、apt 内核包 pin、Docker 日志限量、resolv.conf 恢复等。

## 3. 核心证据

### 内核、CPU、功耗

- 同机型先例：arttttt 以 pmOS 主线 6.12.10 + lk2nd 跑无头服务器，Docker/Tailscale 可用；6.3.1 WiFi 不通，6.19.5 曾在 initramfs 前挂起。6.19.5 挂起与 LVS2 电压约束有关，删约束后有人实测可启动，但 WiFi/功耗未长期验证；6.19 已 EOL。
- 6.12 是 LTS，支持到 2028-12-31；调研称同线最新约 6.12.122，6.12.95 落后约 27 个 point。arttttt 分支顶端含 cpuidle 功耗修复；文章形态为三层：打开 ARM_PSCI_CPUIDLE、vendor SMC 深睡、私有 cluster/system idle 驱动（含 smp.c IPI 守卫）。待机日均由 65.2–68.1°C 降至 43.3°C，拔电约 2.3W 降至 per-core 阶段约 1.32W。分支顶端 diff 与文章最终形态、cluster/system 默认开关仍未逐提交核实。
- ACD 半频 bug：600MHz 以上升频可能锁半速且报告频率正常；上游修复 2026-11 合入，6.12.95 原版不含，arttttt 分支是否回移未核实。验收必须测实际吞吐。
- CPU 为 Kryo 2+2，speedbin 决定上限；主线 power 簇上限可能高于下游名义值。建议 schedutil、定 bin 后压上限起步。主线不调 CPU 电压，功耗收益主要靠 idle。thermal trip 约 75/90/110°C，无 LMH 硬件限流，长期满载靠软件降频与用户态提前降载。
- LOCALVERSION 漏 `-msm8996` 已有实测翻车：内核 release 与模块目录不一致，initramfs 缺模块、无网络。CI 必须断言三处 release 一致。

### WiFi、固件与闭源墙

- QCA6174 是 PCIe WiFi，必须 `pcie_aspm=off pci=nomsi`。标准 firmware-6.bin 可由 linux-firmware 提供；3T 还需由 NON-HLOS 内 `bdwlan30.bin` 生成的定制 board-2.bin，通用版大概率起不来。bdwlan 确切路径、ath10k-bdencoder JSON names 写法未核实，这是最大单点风险。
- 公开仓再分发：定制 board-2、a530_zap、venus、modem/ADSP/SLPI 等设备签名 blob 无明确再分发许可。稳妥路线是仓内只放提取脚本/哈希/声明，首启从本机分区提取或本地注入，镜像零定制 blob；下载 pmOS 包提取再打包不合规。
- 官方 OnePlusOSS 确有 OP3/3T 内核与 manifest/vendor 骨架，最终 OOS 9.0.6 内核在 `QC8996_P_9.0`；OxygenOS 本体、专有 device tree、相机算法、固件/HAL 源码闭源。原厂 DTS/defconfig 只作参数对照，GPLv2 引用须保留头与来源。
- 24 子系统矩阵：可用 9、降级 12、放弃 2、未核实 1。无头必需 WiFi、UFS、USB gadget、充电、电量计、cpufreq/cpuidle、RTC 在可用列；指纹/相机放弃。Halium 能借 Android HAL，但锁老底包/3.18 内核，Docker 无保证，不走。

### GPU 与 Venus

- Adreno 530 主线 msm DRM + Mesa freedreno 可做 GLES 3.2/GL 4.5 离屏与 GLES compute；无 Vulkan/Turnip，noble 包下 OpenCL 按不可用规划。Venus 是独立 V4L2 M2M 编解码块，可做 H.264/H.265/VP8/VP9 硬编硬解候选，本机未实测。
- 固件：`qcom/a530_pm4.fw`、`a530_pfp.fw`、`a530v3_gpmu.fw2` 在 linux-firmware；`qcom/msm8996/oneplus3t/a530_zap.mbn` 与 `venus.mbn` 是设备签名 blob，首启提取/本地注入。DTS 已声明 zap 时缺文件首次 open 可能 permission violation 甚至 crash，不能裸启用。
- 建议 DTS：gpu/venus okay；mdp/mdss/dsi/phy disabled。未核实显示禁用后 `/dev/dri/renderD128` 是否仍创建；回退是保留 mdp/mdss、只关 DSI/PHY。空闲 runtime PM 门控预计增量小，但无 mW 实测；持续负载与 CPU 抢热预算，建议限频验证。
- 包建议：`libgl1-mesa-dri libegl-mesa0 libegl1 libgles2 libgbm1 mesa-utils mesa-utils-extra kmscube linux-firmware ffmpeg v4l-utils gstreamer1.0-tools gstreamer1.0-plugins-good`；不装 mesa-vulkan-drivers。

### 基带

- modem 控制面分级：remoteproc 启动、QRTR 枚举高概率；QMI/SIM/注网中等；短信中低；蜂窝数据因 IPA v2.5 未进主线，6.12 基本不通；VoLTE/IMS 放弃。OP3T 主线 L1–L5 无公开实测。
- 默认禁用天然成立：不启 rmtfs/tqftpserv/pd-mapper/ModemManager、不写 remoteproc state，modem 不启动；WiFi 是 PCIe，不依赖 modem。实验才装 qrtr-tools/libqrtr1/rmtfs/tqftpserv/protection-domain-mapper/libqmi-utils/modemmanager，并先备份 EFS，rmtfs 先只读。
- 第三方 ROM 高版本：非官方 LOS 22.2/Android 15 靠 4.4.302 下游内核 + Android RIL/blob，热点坏、单构建；证明 modem 硬件可工作，不证明主线数据面。无主线内核 Android ROM；A11 ROM 多停维护。mkbootimg 参数已由 LOS 22.2 BoardConfig 核实，与草稿一致；boot/recovery 均 64MiB。sdf5 未用分区可改名复用，但有 storage broken 个例。

### rootfs、网络、Docker

- 依赖取舍：NetworkManager + wpa_supplicant，mask systemd-networkd，不装 netplan/iwd；initramfs-tools + MODULES=list + zstd；docker.io + compose v2 待与 docker-ce 比较；Tailscale 用官方 noble 仓，`--accept-dns=false`，auth key 首启人工注入。
- 必须烘焙：mask sleep/suspend/hibernate targets，logind ignore 电源/挂起键，NM `wifi.powersave=2`、MAC permanent、scan-rand-mac no、autoconnect-retries=0；fake-hwclock + timesyncd + time-sync 门控 tailscaled；journal/Docker 日志限量；apt pin 封官方内核包；host key/machine-id 首启生成。
- Docker 坑：缺 BPF/cgroup config、bridge 转发、容器 DNS 继承 MagicDNS、Docker/Tailscale FORWARD 链顺序。CI 应跑 moby check-config 或等价断言，真机测容器出网、端口映射、Tailscale 同时通且重启后仍通。
- QRTR 包是否预装有冲突：REPO-INVENTORY 建议装而不启，LIBRARIES 建议默认不装。GPU 包旧结论已被 CORE-SOC 更正为装 Mesa 最小集。

### 引导、分区、刷机

- boot 64MiB，lk2nd 占 512KiB，可用约 63.5MiB。initramfs 上限口径冲突：mido 称 ≤16M，lk2nd 文档称 kernel 解压后 + initramfs + DTB 总和 ≤50MiB。草稿拟 initramfs ≤16M、combined-boot ≤60MiB 双门禁，lk2nd 22.0 是否 legacy 仍须核实。
- userdata 是 4Kn UFS。单 ext4 占 userdata 可绕嵌套 GPT，但须 block 4096、大小对齐、首启 e2fsck 后 resize2fs 不带数字扩容。`root=PARTLABEL=userdata` 是否被 bootloader cmdline 覆盖未实测；两个 root= 时内核取最后一个。
- `fastboot flash userdata` 在 3T 是 no-op/假成功，必须 TWRP 内 dd 写 by-name/userdata 并 sha256 读回校验；boot 可 fastboot 刷。`fastboot boot` 绕过 lk2nd fixup，不能测主线内核。
- 解锁清数据。刷前全分区备份并校验，至少 modemst1/modemst2/fsc/fsg/persist/modem/boot/recovery；备份两份。只允许写 boot/userdata，脚本硬编码白名单并打印分区大小。面板 s6e3fa3/s6e3fa5 本机变体未确认；无头可双 DTB 各出一份或 extlinux fdtdir 让 lk2nd 选，appended DTB 识别未实测。
- 电池：2016 老电池先查鼓包，不能拆电池。闭环读 bq27541 capacity/current_now，调 qcom-smbchg-usb input_current_limit 维持约 50%；input_current_limit 回读不可靠，充电驱动不可热卸载，温度超限降流。充电/限流是刷机后第一验收项。

## 4. 已知冲突与未核实

1. 内核点版本：留在 6.12.95 实机线，还是先升 6.12 最新 point 再回移 ACD/LVS2 并重跑 soak；cluster-idle 分支差异未核实。
2. board-2/zap/venus 首启提取路径与工具参数未核实；提取失败降级边界未定。
3. GPU 显示节点全关后 render node 未核实；Venus 本机 ffmpeg/GStreamer 未实测。
4. QRTR 包预装不启还是不装；基带实验是否进首版后里程碑。
5. lk2nd 22.0 legacy 身份、initramfs 上限、appended DTB、双面板镜像、root=PARTLABEL 均未真机核实。
6. pmaports deviceinfo 原文未取得，但 mkbootimg 参数已由 LOS BoardConfig 旁证；pmaports config 现行逐项与 olddefconfig 丢符号风险未清。
7. watchdog DTS 节点未核实，按无狗设计；thermal cooling map 与本机 trip 未实测。
8. docker.io 与 docker-ce、AppArmor、蓝牙、sdf5 复用、Android 15 fallback 均未定。

## 5. 待决问题（请逐条回答）

1. **内核基线**：钉 arttttt 哪个 commit？先用 6.12.95 还是升 6.12 最新 point？cpuidle 三层与 cluster/system 默认开关如何用 git diff/CI 断言核实？ACD 修复 cherry-pick 全系列还是单 commit，吞吐验收脚本怎么写？
2. **config 来源**：pmaports config 钉哪个 commit，还是 arm64 defconfig + fragment？fragment 必须补哪些符号（schedutil、ARM_PSCI_CPUIDLE、WireGuard、AppArmor、CRYPTO_ZSTD、FW_LOADER_COMPRESS_ZSTD、DRM_MSM、VIDEO_QCOM_VENUS、QRTR 等），CI 如何防 olddefconfig 静默丢符号？
3. **board-2 首启提取**：bdwlan30.bin 确切路径、ath10k-bdencoder names、modem 分区挂载与重载 ath10k 流程怎么落地？失败时是否接受只 USB 网卡 + 告警，WiFi 法规域信道怎么验收？
4. **GPU/Venus 启用链**：zap/venus 与 board-2 能否合并首启提取流水线？Mesa/ffmpeg/GStreamer 包清单是否照 §3？mdp/mdss 先禁用还是先保留验证 renderD128？egl/Venus 验收命令与失败降级阈值是什么？
5. **基带实验边界**：QRTR 一组预装不启还是不装？实验是否排首版后，EFS 只读、启动顺序、L1–L5 逐级门禁与回滚怎么写？短信目标是否值得复位/功耗风险？
6. **rootfs 定稿**：三处致命差距如何改到具体文件/脚本顺序？apt pockets、resolved/timesyncd 拆包、fake-hwclock、NM 省电/MAC、suspend mask、apt pin、Docker daemon.json、host key/machine-id、resolv.conf 分别落哪？docker.io 还是 docker-ce，AppArmor 装不装？
7. **boot/initramfs**：lk2nd 钉哪版并如何验 legacy 与 sha256？initramfs 模块完整清单、busybox 来源、16M/50MiB/60MiB 三个门禁怎么写？appended DTB 与双面板 DTB 怎么出镜像？
8. **rootfs 布局**：单 ext4 + PARTLABEL 是否定稿，还是嵌套 GPT/extlinux？sdf5 是否纳入救援/固件暂存？首启扩容、noatime、加密 footer 覆盖如何断言？
9. **刷机与备份**：解锁、TWRP 版本、全分区备份清单、dd 白名单、sha256 读回、GPT/serial/加密 footer 校验、救砖回退的精确顺序是什么？是否先用仍维护的 A11 ROM 做硬件健康基线？
10. **CI 断言**：kernel release/模块/initramfs 路径、CONFIG、DTB 反编译、boot 大小、rootfs 包清单、dpkg/工具链存档、lk2nd/固件哈希、actions 钉版分别放哪个 workflow/step？kernel 与 rootfs artifact 衔接如何防拿错版本？
11. **产物分发**：artifact 分卷还是 Release 为主？镜像零定制 blob 时刷机端如何校验完整性与版本对应，首启提取日志如何回收？
12. **验收标准**：24h 与 7 天量化门槛是否采用日均 ≤50°C/峰 ≤65°C、SOC 45–55% 且漂移 ≤5%、电池 ≤35°C、cpuidle 深睡 ≥80%、WiFi/Tailscale 零掉线、Docker 三件套、GPU/Venus、reboot 干净、USB 拔插 10 次？watchdog 无狗兜底选外部探活还是智能插座，断电自启如何测？

## 6. 输出要求

请用中文，按你的角色输出：总体判断；致命问题；重要问题；逐条回答 §5 的 12 问；建议定稿改动（具体到文件、参数、命令或 workflow step）；验收标准。不要泛泛而谈，不要建议把定制 blob 打进公开仓，不要把未核实项写成事实。若不同意草稿路线，给替代路线及代价。
