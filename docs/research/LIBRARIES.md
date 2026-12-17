# 一加 3T 无头 Ubuntu Server — 驱动库 / 固件库 / 依赖库 / 环境库 / 编译库全盘点

> 用途：喂 Groq / Gemini / Hermes / Vibe 四方评审的自包含清单。调研日期 2026-12-17。
> 前提（已定）：msm8996/骁龙821，主线内核 arttttt/linux-op3t `op3t/6.12`（6.12.95）+ lk2nd +
> Ubuntu 24.04 (noble) arm64 rootfs + systemd + SSH + Docker + Tailscale；无桌面/相机/通话；
> GitHub Actions `ubuntu-24.04-arm` 原生 arm64 编译，公开仓。
> 本文不重复 RESEARCH.md（方案与决策点）、PITFALLS.md（案例与坑）；REPO-INVENTORY.md 截至本文写作时本地未生成，
> 仓库盘点结论未纳入，涉及处标「待 REPO-INVENTORY」。
> 标注：**已核实**=本次查到一手/包站原文；**转述**=引 RESEARCH/PITFALLS 已核实结论；**未核实**=机理推断或记忆，
> 评审/首跑 CI 须复核。包版本只写查到的；noble 的 updates/security pocket 版本持续漂移，
> 「有包」不等于钉版，钉版方式见 §5.5。

## 0. 结论先行

1. **无头必需的五类库全部有现成来源，不需要自研驱动库。** 内核侧靠主线驱动 + arttttt 分支补丁，
   用户态靠 noble apt 包；唯一没有现成合法来源的是定制 `board-2.bin`（WiFi 校准），
   按 PITFALLS 结论走**首启从本机 modem 分区提取**，公开仓只放提取脚本（§2.2）。
2. **闭源墙放弃清单与无头需求不冲突**：相机 ISP 调校、指纹 TrustZone、modem/IMS/VoLTE、传感器 SSC、
   Dash 快充、GPU zap 签名固件——全部不装/禁用，代价仅是这些功能没有（§1.3）。
3. **依赖库取舍已可定版**：NetworkManager（非 networkd）+ wpasupplicant（非 iwd）+ docker.io（非 docker-ce，
   待评审确认）+ initramfs-tools（非 dracut）+ 不装 snapd/cloud-init/ModemManager/BlueZ（蓝牙可选后加）。
   QRTR 全家桶（qrtr-tools/rmtfs/tqftpserv/pd-mapper）在 noble 都有包，但无头纯 WiFi 场景**默认不装**，
   仅当要起 modem/ADSP/SLPI 远程处理器时才需要（§3.3）。
4. **固件只装 ath10k 标准三件套**（linux-firmware 有再分发许可），且建议改用 noble 已拆分的
   `linux-firmware-qualcomm-wireless` 包替代脚本里未钉版的 curl 直拉（§2.1、§7 差距 3）。
5. **编译库无缺口**：runner 预装 gcc 12/13/14 + clang 16/17/18，apt 补内核文档清单 +
   mmdebstrap/mkbootimg 即可；qemu-user-static 原生 arm64 不需要（§5）。
6. **草稿脚本有 3 个会直接翻车的差距**（§7）：overlay 占位 `authorized_keys` 覆盖注入的 SSH 公钥；
   SSH host key / machine-id 在构建 chroot 里生成并烘焙进镜像（所有刷机者同 key）；
   apt 源只有 noble release pocket、缺 updates/security（装到的 docker.io 等是旧版且无安全更新）。

---

## 1. 驱动库

### 1.1 内核内驱动（主线 / arttttt 分支）

驱动代码本身 GPLv2，随内核仓分发，无再分发问题；「靠固件」列指运行时还要加载 §2 的 blob。

| 子系统 | 内核驱动 / CONFIG（草稿 fragment 已含标 ●） | 状态 | 靠固件 | 无头结论 | 缺失后果 |
|---|---|---|---|---|---|
| UFS 存储 | `SCSI_UFSHCD` ● `SCSI_UFS_QCOM` ● `PHY_QCOM_UFS` ● | 主线，转述先例跑通 | 否 | **必须，内建 =y** | 无 rootfs，致命 |
| USB gadget 网卡 | dwc3 + `USB_CONFIGFS_ECM/RNDIS/NCM` ● `USB_LIBCOMPOSITE` ● | 主线；角色判定靠 FUSB301 extcon（arttttt 补丁，转述） | 否 | **必须**，救援 SSH 通道；DT 强制 peripheral（PITFALLS 3.7） | 首启无网时失联 |
| WiFi QCA6174 | `ATH10K` ● `ATH10K_PCI` ● `CFG80211/MAC80211` ● + PCIe QMP PHY | 主线；须 cmdline `pcie_aspm=off pci=nomsi`（转述） | **是**：firmware-6.bin + 定制 board-2.bin | **必须**，唯一无线网卡 | 无 WiFi，只剩 USB 网卡 |
| 蓝牙 QCA6174 (Rome) | `BT_HCIUART_QCA` / hci_qca（CONFIG 名未核实） | 主线有驱动；3T 上 DTS 节点是否启用未核实 | 是：qca rampatch/nvm（§2.3） | 可选，默认不装 BlueZ | 无蓝牙，无头无影响 |
| 充电 | `CHARGER_QCOM_SMBCHG` ●（arttttt SMBCHG 使能补丁，转述） | 分支内；Dash 快充无主线支持（转述） | 否 | **必须**，限充闭环靠它 | 不能限流浮充，电池风险 |
| 电量计 | `BATTERY_BQ27XXX` ●（bq27541-0 节点已核实，转述 RESEARCH 2.7） | 主线 | 否 | **必须** | 限充闭环无反馈 |
| Thermal | QCOM TSENS + thermal 框架 `THERMAL` ●（具体 CONFIG 名未核实） | 主线；跳变阈值 75°C 偏高（转述） | 否 | **必须** + 用户态提前降载 | 过热降频太晚 |
| cpuidle | PSCI cpuidle + arttttt vendor SMC 深睡补丁（分支顶端提交，转述） | 分支内，待机 65–68°C→约 43°C（转述） | 否 | **必须**，选 op3t/6.12 的核心理由 | 待机发热、老电池加速老化 |
| cpufreq | `CPU_FREQ` ● + OPP/clk 驱动（msm8996 具体驱动名未核实） | 主线；ACD 半频 bug 修复是否在分支内未核实（PITFALLS 2.6） | 否 | **必须**，验收用跑分不用报告值 | 性能/功耗异常 |
| 显示/DRM | `DRM_MSM` + DSI 面板 s6e3fa3/s6e3fa5（转述） | 主线；面板变体本机未确认 | GPU 部分靠 zap（下行） | 保留驱动（开机日志/救砖看屏），不装桌面 | 无显示输出，无头可接受但排障更难 |
| GPU Adreno 530 | DRM_MSM a5xx + freedreno（用户态 §1.2） | 驱动主线；zap 签名固件设备专属（转述） | **是**：a530_zap.mbn 本机提取 | **不装固件**，确认 DRM probe 不阻塞启动 | 无 3D 加速，无头无影响 |
| 触摸 | Synaptics RMI4 类驱动（具体 CONFIG 未核实） | 主线大概率有，3T 实测未核实 | 否 | 可选保留（解锁确认/救砖点按） | 触摸不可用 |
| 音频 | ASoC WCD9335 codec + q6asm/q6afe（ADSP 侧） | codec 主线有；3T 仅耳机输出（转述 PITFALLS 4.1） | 是：ADSP 固件 | **放弃**，禁用 ADSP/音频节点 | 无声，无头无影响 |
| Modem/蜂窝 | QRTR + glink/rpmsg + IPA 数据面 | IPA 缺失致移动数据 Broken（同族转述）；VoLTE 需 IMS blob | 是：modem.mbn 等 | **放弃**；要短信/蜂窝须切回安卓底座（PITFALLS 7.12） | 无蜂窝，纯 WiFi 服务器 |
| 传感器 | SLPI + SSC QMI（hexagonrpc） | AP 无法直达，靠逆向协议（转述） | 是：SLPI 固件+registry | **放弃**，温度走 TSENS/bq27541 | 无加速度计等 |
| 相机 | CAMSS + IMX298 sensor 驱动 | sensor 与小米5同款 Broken（转述）；ISP 调校闭源 | 是：ADSP/ISP blob | **放弃**，禁用 CAMSS 节点省电 | 无相机（需求外） |
| 指纹 | FPC1020，TrustZone 独占 | 主线无可用驱动（转述） | TA 在 TEE 内 | **放弃**，SSH 密钥登录 | 无指纹（需求外） |
| NFC | NXP NCI 类驱动（芯片型号/CONFIG 未核实） | 未核实 | 否 | 不装 | 无 NFC |
| 振动 | QCOM SPMI haptics（CONFIG 未核实） | 未核实 | 否 | 不装 | 无振动 |
| LED | QCOM LPG LED（CONFIG 未核实） | 主线有此类驱动，3T 节点未核实 | 否 | 可选（状态指示灯） | 无指示灯 |
| RTC | PM8994 RTC，`RTC_DRV_PM8XXX` 类（CONFIG 名未核实） | 主线自 4.12（转述 PITFALLS 3.4），靠主电池保持 | 否 | **必须** + fake-hwclock 兜底（§3.5） | 电池耗尽后时钟回退，TLS/apt/Tailscale 死锁 |
| Watchdog | `QCOM_WDT` ● | 驱动在 fragment；3T DTS 节点是否启用未核实（转述） | 否 | 默认不开（systemd RuntimeWatchdogSec=0），查 /dev/watchdog0 后再议 | 无硬件看门狗，靠外部 ping 兜底 |
| Venus 编解码 | V4L2 venus 驱动 | 同族 scorpio 可用，3T 未测（转述） | 是：venus.mbn | 不装（无转码需求） | 无硬件编解码 |
| 硬件 RNG | QCOM RNG（CONFIG 未核实） | 现代内核熵不足基本不成立（转述） | 否 | 保留，不装 haveged | SSH 首启生成 key 可能慢（理论） |

### 1.2 用户态驱动库

| 库 | noble arm64 包 | 作用 | 结论 |
|---|---|---|---|
| Mesa freedreno (OpenGL) | `libgl1-mesa-dri` + `mesa-libgallium`（已核实 noble 有包，release pocket arm64 24.0.5-1ubuntu1，updates 已漂移到 25.x） | Adreno 530 OpenGL | **不装**（无桌面/GPU 固件）；将来要无头 GL 再加 |
| Mesa turnip (Vulkan) | `mesa-vulkan-drivers`（已核实同上） | Adreno Vulkan；骁龙625 无 turnip 的教训见 PITFALLS，a530 支持程度未核实 | **不装** |
| libdrm | `libdrm2`（未逐一核实版本） | DRM 用户态接口，Mesa 依赖 | 随 Mesa，不单独装 |
| ALSA / UCM | `alsa-utils`、`alsa-ucm-conf`（包名已核实存在于 noble 生态，3T 的 UCM 配置是否存在未核实） | 音频混音/UCM 路由 | **不装**（音频放弃） |
| libinput / evdev | `libinput10` 等 | 触摸/按键输入栈 | 不装（无桌面）；`evtest` 可选排障 |
| libcamera | `libcamera0.2` 类（noble 具体 soname 包名未核实） | 相机管线 | **不装** |
| libfprint | `libfprint-2-2` | 指纹 | **不装** |
| sensor 栈 | hexagonrpcd / libssc / iio-sensor-proxy（noble 有无 hexagonrpcd、libssc **未核实**，待 REPO-INVENTORY/评审查） | SLPI 传感器 | **不装** |
| QRTR 用户态 | `libqrtr1`、`qrtr-tools`（§3.3） | 远程处理器 IPC | 默认不装 |

### 1.3 闭源墙定性（汇总，转述 PITFALLS §4）

- **注定没有**（驱动代码不存在，AI 补不出）：指纹 TA 协议、IMS/VoLTE、ISP 调校、SSC 传感器协议、Dash 快充协议。
- **靠提取固件可过**（驱动开源、blob 专有）：WiFi board-2.bin、GPU zap、蓝牙 NVM、modem/ADSP/SLPI/venus 远程处理器固件。
  本项目只取第一项，其余放弃并在 DTS 层禁用节点（而非留节点缺固件反复 probe，PITFALLS 6.6）。
- **需 Halium 借安卓驱动才能全功能**：相机/指纹/通话——本项目不要，且 Halium 在 3T 上 Docker 无保证（转述），不走。

---

## 2. 固件库

总原则（转述 PITFALLS 4.3）：linux-firmware 内的文件有再分发许可，可进公开仓产物；
设备定制 blob（定制 board-2.bin、a530_zap、modem/ADSP/SLPI 的 .mbn）是高通/一加专有、无再分发许可，
**公开仓只放提取脚本，blob 首启从本机分区提取或本地注入，永不打包进 Release/artifact**。
pmOS nonfree 包元数据 License 标 MIT 是打包脚本许可，blob 本身仍专有，不要被误导。

### 2.1 标准固件（linux-firmware，可再分发）

| 文件 | 路径（rootfs 内） | 来源 | 结论 | 缺失影响 |
|---|---|---|---|---|
| ath10k 主固件 | `/usr/lib/firmware/ath10k/QCA6174/hw3.0/firmware-6.bin`（及 firmware-4.bin 备选） | linux-firmware；许可 LICENCE.atheros_firmware（已核实文件清单含 board.bin/board-2.bin/firmware-4/6.bin） | **装** | WiFi 起不来 |
| ath10k 通用 board 文件 | 同目录 `board.bin`、`board-2.bin`（通用版） | linux-firmware，同上 | 装作兜底，首启提取的定制版覆盖 board-2.bin | 无定制版时大概率固件超时（转述） |
| 蓝牙 rampatch/NVM | `/usr/lib/firmware/qca/rampatch_*.bin`、`nvm_*.bin`（Rome UART 版确切文件名未核实，USB 版为 rampatch_usb_00000302.bin/nvm_usb_00000302.bin，已核实；以首启 dmesg 请求名为准） | linux-firmware，LICENSE.qcom | 可选（装蓝牙才需要） | 蓝牙起不来 |
| Adreno a5xx 通用固件 | `/usr/lib/firmware/qcom/a530_*.fw` 类（确切文件名未核实） | linux-firmware | 不装（GPU 放弃） | 无 3D |

**打包方式二选一（待评审拍板，本文推荐前者）：**
- **noble 拆分包**：`linux-firmware-qualcomm-wireless`（已核实：noble-updates 已有
  20240318.git3b128b60-0ubuntu3.1，2026-09 从单体 linux-firmware 拆出，含 ath10k+qca；
  另有 `linux-firmware-qualcomm-graphics`、`linux-firmware-qualcomm-misc`、`linux-firmware-minimal` 元包）。
  apt 装包自带版本管理与安全更新；注意官方声明「删减固件子包尚不受支持」（转述 Ubuntu Discourse），
  本项目是自建 rootfs 只装 wireless 一个子包，属实验用法，须实测 ath10k 文件齐全（含 .zst 压缩后缀时
  内核 CONFIG_FW_LOADER_COMPRESS_ZSTD 是否开启——**未核实，差距清单 §7**）。
- **脚本直拉**（草稿现状）：fetch-firmware.sh 从 git.kernel.org linux-firmware plain 路径 curl 三个文件，
  未钉 commit、未校验哈希。保留则必须钉 commit + sha256 断言。

### 2.2 定制 board-2.bin（命门，首启本机提取）

- **是什么**：3T 专属 WiFi 校准/法规域数据，由 modem 固件 NON-HLOS.bin 里的 `bdwlan30.bin` 生成，未上游化（转述 RESEARCH 2.6）。
- **公开仓能否打包**：不能（§2 总原则）。草稿 `BOARD2_URL` 下载注入应降级为本地备选，默认关闭。
- **首启提取方案**（学 Mobian droid-juicer，PITFALLS 2.1/4.3）：
  1. 刷机前全分区备份（modem/persist/EFS 必备，转述）；modem 分区在刷机后保留不覆盖，首启可读。
  2. 首启服务挂载 modem 分区（FAT，NON-HLOS）取 `image/bdwlan30.bin`（确切路径未核实，以备份实物为准）。
  3. 用 `ath10k-bdencoder`（qca/qca-swiss-army-knife 的 Python 脚本，已核实存在：
     `-c board.json -o board-2.bin` 生成 board API v2 容器；JSON 里 names 须含本机 bus/board-id 匹配串，
     确切 names 写法对 QCA6174 PCIe 未核实，须参考 pmOS firmware-oneplus-oneplus3t 的生成方式/待 REPO-INVENTORY）。
     工具以脚本形式 vendor 进仓（脚本本身开源）或首启时从钉版 commit 拉取；rootfs 需 `python3`（minbase 默认有，未核实）。
  4. 生成物写 `/usr/lib/firmware/ath10k/QCA6174/hw3.0/board-2.bin`，重载 ath10k_pci 或重启后生效；
     写标记文件防重复提取；提取失败降级为只 USB 网卡 + 日志告警（PITFALLS 7.3）。
  5. 法规域注意：board 数据带法规域可能丢 2.4GHz 信道 12/13（转述一加6案例），验收查自家 AP 信道。
- **缺失影响**：WiFi 大概率起不来 → 无头机只剩 USB 网卡，项目降级为有线救援机。**这是全项目最大单点风险。**

### 2.3 设备专属 blob（默认不装，列清以备将来）

| blob | 典型路径（未核实，以 DTS firmware-name 为准） | 来源 | 公开仓再分发 | 本项目 |
|---|---|---|---|---|
| a530_zap.mbn | `qcom/msm8996/<device>/a530_zap.mbn` 类 | 本机 vendor/modem 分区提取；同 SoC 不同机型不互换、820/821 不兼容（转述） | 否 | 不装 |
| modem.mbn + 分段 | `qcom/msm8996/modem.mbn` 类 | NON-HLOS 分段 pil-squasher 合并 | 否 | 不装（modem 节点禁用） |
| adsp.mbn | 同上 adsp | 同上 | 否 | 不装（音频/传感器放弃） |
| slpi.mbn | 同上 slpi | 同上 | 否 | 不装 |
| venus.mbn | `qcom/venus-*/venus.mbn` 类 | 同上 | 否 | 不装 |
| 蓝牙 NVM 定制版 | qca/nvm_*.bin 定制 | vendor 分区 | 否 | 先用 linux-firmware 通用版试（若装蓝牙） |
| 传感器 registry | `/usr/share/qcom/...`（hexagonrpcd 用） | vendor/persist | 否 | 不装 |
| WiFi MAC/校准 persist 数据 | persist 分区 | 本机 | 否（设备私密） | 不动 persist 分区 |

### 2.4 固件包来源对照（只作参考，不直接打包）

| 来源 | 内容 | 用法 |
|---|---|---|
| pmOS/Nura `firmware-oneplus-oneplus3t` | 定制 board-2.bin 覆盖到 ath10k 路径（转述） | 参考其生成方式与 names 写法；**不下载 .apk 提取再打包**（再分发不合规） |
| pmOS `soc-qcom-msm8996-nonfree-firmware` | a530_zap、modem、ADSP/SLPI 等（转述） | 参考文件清单核对 DTS firmware-name |
| pmOS `linux-firmware-ath10k` / `linux-firmware-qca` | 标准固件（Alpine 拆分） | 与 Ubuntu 拆分包对照文件清单 |
| LOS TheMuppets proprietary_vendor_oneplus（oneplus3 分支） | 安卓 vendor blob 全集 | 待 REPO-INVENTORY 盘点；只作提取路径参考，不进仓 |
| OnePlusOSS / 原厂分区 | 官方开源边界待 REPO-INVENTORY；原厂 modem/persist 分区是 blob 唯一可信来源 | 首启提取 + 刷机前备份 |
| ath10k-firmware 仓（kvalo / CodeLinaro） | ath10k 标准固件上游 | linux-firmware 已含，不单独拉 |

---

## 3. 依赖库（rootfs 运行时）

版本口径：只写已核实的；其余「noble 有包」指包名在 noble 存在（标准包，未逐一查版本），
实际版本由构建时 pocket 决定，CI 应输出 `dpkg -l` 清单存档（§5.5）。

### 3.1 基础系统

| 包 | 作用 | noble arm64 | 结论 | 缺失/冲突后果 |
|---|---|---|---|---|
| `systemd` | init/服务管理 | 已核实 255.4-1ubuntu8.x（updates/security 持续更新） | **装** | 无 init |
| `systemd-sysv` | /sbin/init 软链 | 有包（草稿已含） | 装 | 内核找不到 init（cmdline 未指定 init= 时） |
| `udev` | 设备节点/固件加载/PARTLABEL 软链 | 有包，与 systemd 同源 255.4 | **装** | root=PARTLABEL 解析、模块自动加载、固件请求全受影响 |
| `dbus` | 系统总线（NM/BlueZ 依赖） | 有包 | **装**（NM 需要） | NM 起不来 |
| `systemd-resolved` | DNS stub 解析 | noble 是否独立拆包**未核实**（Debian 已拆）；草稿未显式装 | 装（或确认 systemd 包内含） | resolv.conf 软链悬空，DNS 挂 |
| `systemd-timesyncd` | NTP 校时 | 同上未核实独立拆包；草稿只 enable 未显式装 | **装**（§3.5） | 时钟漂移/回退后 TLS 死锁 |
| `kmod` | modprobe/depmod | 有包（草稿已含） | **装** | 模块加载不了（ath10k/usb gadget） |
| `e2fsprogs` | resize2fs/e2fsck | 有包（草稿已含） | **装** | 首启扩容做不了 |
| `util-linux` | findmnt/lsblk/zramctl 等 | minbase 基本含（未核实完整性） | 装（显式列入） | 首启脚本 findmnt 缺失 |
| `iproute2` | ip 命令（gadget 脚本用） | 有包（草稿已含） | **装** | USB 网卡配不了 IP |
| `openssh-server` | SSH | 有包（草稿已含） | **装**，仅密钥登录 | 无远程入口 |
| `sudo` | 提权 | 有包（草稿已含） | 装 | ubuntu 用户无法管理 |
| `ca-certificates` | TLS 根证书 | 有包（草稿已含） | **装** | apt https/Tailscale TLS 失败 |
| `gnupg` | apt 验签 | 有包（草稿已含） | 装 | 第三方仓（Tailscale）加不了 |
| `locales` + `tzdata` | locale/时区 | 有包（草稿已含） | 装，默认 C.UTF-8 + Asia/Shanghai（§4） | 日志时间错位 |
| `curl` | 下载/排障 | 有包（草稿已含） | 装 | 排障不便 |
| `iputils-ping` | ping | 有包（草稿已含） | 装 | 看门狗脚本无 ping |
| `fake-hwclock` | 无 RTC 时的时钟兜底 | universe 有包（未核实版本） | **装**（PITFALLS 3.4 三层兜底） | 电池耗尽后开机时间在过去 |
| `wireless-regdb` | cfg80211 法规域数据库 | 有包（未核实版本）；草稿未装 | **装** | 法规域默认 world，信道/功率受限 |
| `iw` | WiFi 诊断（power_save 验收） | 有包 | 装（小） | 验收无工具 |
| `python3` | ath10k-bdencoder 首启提取用 | minbase 默认含（未核实） | 显式装 | board-2 提取脚本跑不了 |

### 3.2 网络管理（二选一已定）

| 方案 | 包 | 取舍 |
|---|---|---|
| **NetworkManager（选）** | `network-manager` + `wpasupplicant`（草稿已含） | WiFi 连接/自动重连/省电开关一站式；先例 pmOS 亦用 NM。必须烘焙：`wifi.powersave=2`（关省电）、`wifi.cloned-mac-address=permanent`、`wifi.scan-rand-mac-address=no`、`autoconnect-retries=0`、USB gadget 接口 unmanaged（草稿已有 unmanaged，余未做，§7） |
| systemd-networkd（弃） | systemd 内含 | 无 WiFi 凭据管理（仍要 wpa_supplicant 手工 unit），与 NM 同开必冲突（PITFALLS 3.5）；**disable/mask，不装 netplan** |
| iwd（弃） | `iwd` noble 有包 | NM 可切 iwd 后端，但 ath10k+iwd 组合无先例背书，wpasupplicant 是默认稳妥路 |
| BlueZ（可选） | `bluez` noble 有包 | 默认不装；将来要蓝牙再加 + §2.1 qca 固件 + 内核 BT 节点核实 |

### 3.3 高通远程处理器用户态（默认全不装）

noble 都有现成包（已核实），但它们服务于 modem/ADSP/SLPI 远程处理器，本项目已禁用这些节点，
装了只会多 failed unit（Ubuntu 曾因 pd-mapper 在非高通机上常驻 failed 而从 seed 移除，已核实）。

| 包 | noble 版本（已核实） | 作用 | 结论 |
|---|---|---|---|
| `qrtr-tools` | 1.0-2ubuntu3（main） | QRTR 命名服务 qrtr-ns 等工具 | 不装；起远程处理器时再装 |
| `libqrtr1` | 随 qrtr 源 | QRTR 共享库 | 随上 |
| `protection-domain-mapper` | 1.0-4ubuntu4（arm64 已核实） | pd-mapper，远程处理器 PD 映射 | 不装 |
| `rmtfs` | 1.0-3（universe，arm64 已核实） | modem 远程文件系统（EFS 访问） | 不装；注意红米7A 案例 rmtfs 误删 WiFi 起不来（转述）——那是 WCNSS 集成 WiFi，3T 是 PCIe QCA6174 不经 rmtfs，**此推断未核实，首启 dmesg 验证** |
| `tqftpserv` | 1.0-5（universe，arm64 已核实） | QRTR TFTP，远程处理器拉固件/配置 | 不装 |
| `modemmanager` + `libqmi-utils`/`libqmi-glib5` | noble 有包（版本未核实） | QMI modem 管理 | **不装**（无 modem；且 NM 会试图管它） |
| hexagonrpcd / libssc | noble 有无未核实 | SLPI 传感器 | 不装 |

### 3.4 Docker / Tailscale / 防火墙

| 包 | 来源 | 结论与注意 |
|---|---|---|
| `docker.io` | noble universe；已核实 release pocket arm64 24.0.7-0ubuntu4，updates/security 已漂移至 29.x（amd64 实测 29.1.3，arm64 同步程度未核实） | **装**（草稿路线）；与 docker-ce 二选一待评审。依赖 `containerd`、`runc`（main，有包）自动拉入 |
| `docker-compose-v2` | noble universe（草稿已含） | 装 |
| `containerd` / `runc` | noble main | 随 docker.io；注意 pmOS 先例 containerd unit 路径坑是 pmOS 特有，Ubuntu 包无此问题（转述，仍须实测） |
| Tailscale | 不在 Ubuntu 仓；pkgs.tailscale.com noble 仓（keyring+list，转述 RESEARCH 2.8） | **装**；依赖 TUN（fragment 已含）+ iptables/nft；烘焙 `--accept-dns=false` 防 DNS 死锁（PITFALLS 3.4）；auth key 首启人工 `tailscale up`，不进镜像 |
| `nftables` + `iptables` | noble main（草稿已含两者） | 装；统一 iptables-nft 后端；**不装** iptables-persistent/ufw（快照动态规则致丢包，转述）；Docker/Tailscale FORWARD 链顺序须实测三件套（PITFALLS 3.3） |
| `apparmor` | noble main | 可选装：开 CONFIG_SECURITY_APPARMOR 让 Docker docker-default profile 生效（加分项，转述）；不装 snapd 则无强制需求。fragment 现无 APPARMOR，§7 |
| `snapd` / `cloud-init` | noble main | **明确不装**：mmdebstrap minbase 默认不带，保持；snap 在自编内核上降级运行且占资源 |

### 3.5 时间 / 内存 / initramfs

| 项 | 包/方案 | 结论 |
|---|---|---|
| 校时 | `systemd-timesyncd`（选）vs `chrony`（noble 有包） | timesyncd 够用（NTP 不依赖 TLS 是破局点）；chrony 更准但多一个守护进程，无头不需要。tailscaled 加 After=time-sync.target + 启用 systemd-time-wait-sync（PITFALLS 3.4，草稿未做） |
| zram | `systemd-zram-generator`（universe，已核实 noble 有包；草稿已含 + overlay 配置 ram/2 zstd） | **装**；内核 CONFIG_ZRAM/ZSMALLOC/CRYPTO_ZSTD 须核对（fragment 有 LZO/LZ4，zstd 压缩算法对应 CONFIG 未列，§7） |
| initramfs | `initramfs-tools`（选，草稿已含）vs `dracut`（noble 有包，包名 dracut 未核实细节） | initramfs-tools：MODULES=list 精简清单 + COMPRESS=zstd；注意 BUSYBOX=auto 需 rootfs 内有 busybox（`busybox-static`/`busybox-initramfs` 是否被拉入未核实，§7）；dracut 在 Ubuntu 非默认、与 apt 内核钩子生态不合，不选 |
| 日志限量 | journald drop-in（overlay 已有 SystemMaxUse=200M） | 保留；另加 Docker daemon.json log-opts max-size=10m max-file=3（草稿未做，PITFALLS 3.8） |
| 电源管理 | mask sleep/suspend/hibernate targets + logind HandlePowerKey=ignore 等 | **必须烘焙**（PITFALLS 2.9），草稿 overlay 未做，§7 |

---

## 4. 环境库（rootfs 底座与系统环境）

| 项 | 方案与结论 | 烘焙/首启 |
|---|---|---|
| rootfs 来源 | **mmdebstrap noble arm64 原生构建（草稿路线，选）**。备选：ubuntu-base tarball（cdimage.ubuntu.com，未核实当前路径）解压后 apt 装包——版本快照旧、仍要 apt 全量更新，不如 mmdebstrap；debootstrap 功能子集、慢；cloud image rootfs 带 cloud-init/官方内核包污染风险，不选 | 构建时 |
| glibc | noble glibc 2.39（未逐一核实，noble 标准）；arm64 全 glibc，与 pmOS musl 兼容问题无关（一加6弃 pmOS 教训，转述） | 烘焙 |
| usrmerge / merged-/usr | noble 默认 merged-/usr（/bin→usr/bin、/lib→usr/lib）；模块路径 /usr/lib/modules 与 INSTALL_MOD_PATH 语义注意（PITFALLS 3.10 mido 笔误教训：INSTALL_MOD_PATH=<rootfs>/usr，草稿 tar 解到 rootfs 根、包内 lib/modules 靠 merged-/usr 软链落点，须 CI 断言落点） | 烘焙 |
| cgroup v2 | systemd 255 默认 unified hierarchy；内核 fragment 已含 CGROUPS/CGROUP_BPF/MEMCG 等；Docker 29.x 对 cgroup v2 支持成熟 | 烘焙 |
| systemd 内核 CONFIG 要求 | DEVTMPFS/CGROUPS/NAMESPACES/SECCOMP/TMPFS/INOTIFY/SIGNALFD/TIMERFD/EPOLL/FHANDLE/AUTOFS——fragment 已全含（已核对草稿）；另建议 FHANDLE 已含、CONFIG_AUTOFS_FS 已含 | 构建时校验 |
| apt 源 | ports.ubuntu.com/ubuntu-ports（arm64 官方源，转述）；**必须含 noble + noble-updates + noble-security**（+可选 noble-backports），components main+universe；草稿只有 noble release pocket 是差距（§7）。注意 archive.ubuntu.com 不含 arm64 | 烘焙 sources.list |
| apt 防污染 | pin 封禁 linux-image-*/linux-headers-*/linux-modules-*/linux-generic*（Pin-Priority: -1）+ `APT::Install-Recommends "false"`（PITFALLS 3.6）；内核只走 workflow 重刷 boot | 烘焙 |
| locale/timezone | LANG=C.UTF-8（免 locale-gen 体积）或 en_US.UTF-8；TZ=Asia/Shanghai 写 /etc/localtime 软链 + /etc/timezone | 烘焙 |
| CA 证书 | ca-certificates 包 + 构建后 update-ca-certificates | 烘焙 |
| DNS | systemd-resolved stub（127.0.0.53）+ /etc/resolv.conf 软链；NM dns=systemd-resolved；**构建机 /etc/resolv.conf 不得烘焙**（草稿 cp 进 chroot 后未删，§7）；Tailscale accept-dns=false | 烘焙配置，运行时生成 |
| IPv6 | 内核默认开；fragment 须核 IP6_NF_*（Docker IPv6/iptables6 用，PITFALLS 3.3）；overlay sysctl 已开 v4/v6 forwarding | 烘焙 |
| 熵源 | 内核 CRNG + 高通硬件 RNG；不装 haveged（转述）；真风险是预生成 key（下行） | — |
| 密钥与身份 | **SSH host key、machine-id 首启现场生成**：构建后删除 /etc/ssh/ssh_host_* 并加首启 ssh-keygen -A（或靠 openssh-server 首启自动生成机制，须实测）；/etc/machine-id 清空（truncate -s 0）由 systemd 首启生成；WiFi 密码、Tailscale auth key、用户密码永不进镜像/公开仓，首启经 USB 网卡 SSH 人工注入；SSH 公钥可经 workflow 变量注入（公钥非秘密） | 首启生成 |
| journald | overlay 已限量 200M/14day；补 Compress=yes、SystemMaxFileSize=32M（PITFALLS 3.8） | 烘焙 |
| 首次扩容 | overlay op3t-firstboot-resize（resize2fs 不带数字参数）+ 标记文件；扩容前 e2fsck -fn（PITFALLS 2.3，草稿未做 fsck）；rootfs noatime 挂载（fstab 或 cmdline rootflags，未做） | 首启 |
| 只读/overlay rootfs | **不选**：Docker 需要可写 /var/lib/docker，overlay 只读根会把复杂度转嫁到数据分区划分；单 ext4 可写 + 日志限量 + 定期备份更简单。将来要防写坏再议 | — |
| hostname/用户 | hostname=op3t、用户 ubuntu 锁密码仅密钥（草稿已做）；sudo 免密与否待评审（无头便利 vs 安全） | 烘焙 |

---

## 5. 编译库（GitHub Actions ubuntu-24.04-arm）

runner 预装（已核实 runner-images Arm64 Readme 快照）：Ubuntu 24.04.5、gcc/g++ 12.4/13.3/14.2 三版、
clang 16/17/18、Docker 28.0.4、gh CLI。镜像版本持续滚动，预装不等于钉版（§5.5）。

### 5.1 内核编译

| 工具/库 | apt 包 | 为什么 | 预装/钉版 |
|---|---|---|---|
| gcc（选） | `gcc`（noble 默认 13.2）/ `build-essential` | 内核主编译器；arttttt 分支以 gcc 构建为先例（推断，未核实作者工具链） | 预装多版；CI 显式 `gcc-13` 钉大版本防默认漂移 |
| clang+lld（弃） | `clang-18` `lld-18` | LLVM 内核构建可选；无先例背书、与 ccache 组合多一层变量 | 预装 clang；不用 |
| make | `make`（build-essential 含） | kbuild | 预装 |
| bc / flex / bison | `bc` `flex` `bison` | 内核官方构建依赖清单（已核实 docs.kernel.org） | apt 装（草稿 workflow 已含） |
| libssl-dev / openssl | `libssl-dev` `openssl` | 模块签名/证书工具（官方清单） | apt 装（草稿已含 libssl-dev） |
| libelf-dev | `libelf-dev` | objtool/BTF（官方清单） | apt 装（草稿已含） |
| pahole / dwarves | `dwarves`（含 pahole） | 仅 CONFIG_DEBUG_INFO_BTF=y 时必需（已核实官方说明）；fragment 未开 BTF，pmOS base config 是否开未核实 | apt 装着无害（草稿已含）；若 base config 开 BTF 则必需，CI 断言二选一 |
| device-tree-compiler | `device-tree-compiler` | 内核自带 scripts/dtc 编 DTB，此包只为 fdtdump/fdtget 排障与校验面板 DTB | 可选装 |
| kmod | `kmod` | depmod 生成 modules.dep | apt 装（modules_install 依赖，草稿 workflow 未显式装，靠预装未核实） |
| cpio | `cpio` | initramfs 打包（rootfs job 内由 initramfs-tools 用） | rootfs 内装 |
| lz4 / zstd / xz | `liblz4-tool`/`lz4`、`zstd`、`xz-utils` | 内核压缩格式（Image.gz 用 gzip；initramfs/产物用 zstd） | zstd 草稿已装；lz4 视 config |
| ccache | `ccache` | 内核增量编译加速（草稿已用 actions/cache 存 ~/.cache/ccache） | apt 装；cache key 含 config 哈希（草稿已做） |
| python3 / perl | `python3` `perl-base` | kbuild 脚本、merge_config | 预装 |
| git / curl | `git` `curl` | 拉内核/config/固件 | 预装 |

### 5.2 boot 镜像组装

| 工具 | 来源 | 结论 |
|---|---|---|
| mkbootimg | noble universe 包 `mkbootimg`，已核实 noble 版 34.0.4-1build3（all 架构，源 android-platform-tools） | apt 装（草稿 workflow 已含）；钉版靠 noble pocket + CI 记录版本；参数（base/pagesize/offsets）仍未核实，见 RESEARCH 决策点 5 |
| DTB 合并 | `cat Image.gz dtb`（appended DTB，草稿做法） | 无额外工具；lk2nd 是否正确识别待实测（RESEARCH 决策点 6）；备选 extlinux+fdtdir（PITFALLS 6.4） |
| lk2nd | 预编译 release `lk2nd-msm8996.img`（草稿钉 22.0，TODO 核实 legacy 版） | **用预编译不自编**；自编需 arm-none-eabi 工具链 + python 等（确切依赖未核实），无收益。下载后 sha256 钉版断言（草稿未做） |
| 校验 | `sha256sum`（coreutils 预装）、boot magic 检查（草稿已做 ANDROID!） | CI 硬门禁：combined-boot.img ≤60MiB、initramfs ≤16M 精简目标（PITFALLS 2.5） |

### 5.3 rootfs 构建

| 工具 | apt 包 | 结论 |
|---|---|---|
| mmdebstrap | `mmdebstrap` | **选**（草稿已用）；原生 arm64 无需模拟 |
| debootstrap | `debootstrap` | 备选，不装 |
| qemu-user-static | `qemu-user-static` + binfmt | **不需要**（原生 arm64 runner）；仅当将来在 x86 本地复现构建才装 |
| systemd-nspawn | `systemd-container` | 可选替代手工 chroot+mount（草稿手工 mount proc/sys/dev）；nspawn 在 runner 上的权限/嵌套未核实，保持草稿 chroot 路线 |
| mke2fs/debugfs | `e2fsprogs` | 装（草稿已含）；`mke2fs -d` 免 loop 填充、-b 4096 对 4Kn |
| fakeroot | `fakeroot` | 不需要（runner sudo root 构建，文件属主直接正确） |
| rsync / tar | `rsync` `tar`（tar --zstd） | tar 预装；overlay 拷贝 cp -a 够用，rsync 可选 |
| zstd / split / sha256sum | `zstd`、coreutils | 装/预装（草稿已用分卷 400M） |
| parted / gdisk | `parted` `gdisk` | **不需要**（单 ext4 无嵌套 GPT）；若改回 pmOS 嵌套 GPT 路线才需要 + sector-size 4096 |
| ath10k-bdencoder | qca/qca-swiss-army-knife 脚本（vendor 或钉 commit 拉取） | 首启提取用（§2.2），放 rootfs /usr/local/libexec + python3 |

### 5.4 CI 组件

| 组件 | 草稿现状 | 建议 |
|---|---|---|
| actions/checkout@v4 | 已用 | 钉 major 可接受；要可复现钉 commit SHA |
| actions/cache@v4 | ccache 已用 | key 含 config+内核 commit；注意 cache 10GB/仓上限（未核实当前额度） |
| actions/upload-artifact@v4 / gh run download | kernel→rootfs 衔接已用 | artifact 免费存储 500MB（转述 RESEARCH）；rootfs 分卷 400M 贴边，Release 为主、artifact 为辅 |
| softprops/action-gh-release@v2 | tag 时已用 | 保留；或 gh release create 免第三方 action |
| 磁盘清理 | 未做 | 标准 runner 磁盘约 14GB（转述）；内核源码+构建+rootfs+镜像同 job 时可能贴边，rootfs job 构建前可删 runner 预装大件（/usr/share/dotnet 等）或先 df 断言。是否真贴边首跑实测 |
| 超时 | kernel 120min / rootfs 90min | 合理（单 job 上限 6h，转述） |

### 5.5 钉版与可复现

- 内核：钉 commit（草稿 KERNEL_COMMIT 空，待评审）；config 钉 pmaports commit；lk2nd 钉版本+sha256；
linux-firmware 用 apt 包版本或钉 commit+sha256；Tailscale 仓版本随上游，CI 记录实际版本。
- apt 包不逐个钉版本（安全更新优先），但 CI 必须存档：`dpkg -l`、工具链 `--version`、镜像 ImageVersion，
产物 sha256sums（草稿已有）+ 构建参数快照（config/build.env 副本）随 Release 发布。
- 可复现构建（SOURCE_DATE_EPOCH、KBUILD_BUILD_TIMESTAMP/USER/HOST 固定）可选加分，非首跑门槛；
apt 侧可用 snapshot.ubuntu.com 时间戳源实现 rootfs 可复现（未核实 ports 快照覆盖），列为二期。

---

## 6. 总表：最小可启动 / 推荐 / 可选 / 明确不装

| 集合 | 内容 |
|---|---|
| **最小可启动**（能开机+USB 网卡 SSH） | 内核（UFS/USB gadget/ext4 内建）+ lk2nd + 精简 initramfs + systemd/udev/dbus + openssh-server + iproute2 + kmod + e2fsprogs/util-linux + ca-certificates；root=PARTLABEL=userdata 单 ext4 |
| **推荐**（项目目标全集） | 最小集 + NetworkManager/wpasupplicant/wireless-regdb/iw + ath10k 标准固件（linux-firmware-qualcomm-wireless）+ 首启 board-2 提取（python3+ath10k-bdencoder）+ docker.io/docker-compose-v2/containerd/runc + Tailscale + nftables/iptables + systemd-timesyncd/fake-hwclock + systemd-zram-generator + 电池限充/USB gadget/首启扩容/suspend mask/NM 省电与 MAC 固定/journald 与 Docker 日志限量/apt pin 内核包 |
| **可选**（按需后加） | BlueZ+qca 蓝牙固件、apparmor（+内核 CONFIG）、chrony 替代 timesyncd、evtest/usbutils/pciutils 排障包、LED 指示、Mesa+本机提取 zap（无头 GL）、qrtr 全家桶（起远程处理器时）、device-tree-compiler 排障 |
| **明确不装** | snapd、cloud-init、ModemManager/libqmi、hexagonrpcd/libssc、libcamera、libfprint、ALSA/UCM、Mesa（默认）、GPU/modem/ADSP/SLPI/venus blob、netplan、systemd-networkd（mask）、iwd、iptables-persistent/ufw、haveged、官方 linux-image-* 内核包、桌面全家桶 |

---

## 7. 与现有 scripts/config/overlay 的差距清单（只列不改）

按翻车概率排序：

1. **overlay 覆盖 SSH 公钥**：build-rootfs.sh 先注入 SSH_PUBLIC_KEY 到
`$ROOTFS/home/ubuntu/.ssh/authorized_keys`，随后 `cp -a overlay/. "$ROOTFS/"` 用 overlay 里的占位文件覆盖之
→ 首启无任何可用 key，且密码已锁、root 锁，USB 网卡连上也登不进去。修法：overlay 不放 authorized_keys，
或注入步骤移到 overlay 拷贝之后并断言文件含公钥。
2. **host key / machine-id 烘焙**：openssh-server 在 chroot 安装时生成的 host key、mmdebstrap 生成的
machine-id 直接进镜像，所有刷机者同 key。修法：构建末尾删 ssh_host_*、truncate machine-id，首启生成（§4）。
3. **apt 源只有 noble release pocket**：mmdebstrap 只给 noble 一行源，chroot apt-get update 后
docker.io 只装到 24.0.7 旧版、无安全更新；rootfs 内 sources.list 同样缺 updates/security。
修法：mmdebstrap 传多行源（noble/noble-updates/noble-security）并确保落盘 sources.list 完整。
4. **board-2.bin 仍是 BOARD2_URL 下载路线**：与 PITFALLS 合规结论冲突。修法：删默认下载，
加首启提取服务（modem 分区挂载 + ath10k-bdencoder + python3 + 失败降级），BOARD2_URL 降为本地注入备选。
5. **suspend 未 mask、NM 省电/MAC 未设**：overlay 只有 NM unmanaged usb0。
修法：烘焙 mask sleep/suspend/hibernate targets、logind ignore、NM wifi.powersave=2 +
cloned-mac permanent + scan-rand-mac no + autoconnect-retries=0（PITFALLS 2.9/2.1）。
6. **systemd-resolved/timesyncd 未显式装**：脚本 enable systemd-timesyncd 但 include 清单无此包名，
noble 若独立拆包则 enable 失败或 DNS 无 stub。修法：include 显式加两包（先 apt-cache 核实拆包情况），
tailscaled 加 After=time-sync.target。
7. **fetch-firmware.sh 未钉版**：curl linux-firmware master plain 文件无 commit 无哈希，
且只拉 ath10k 三件套。修法：改装 linux-firmware-qualcomm-wireless 包，或钉 commit+sha256；
同时核内核 CONFIG_FW_LOADER_COMPRESS_ZSTD（包内固件.zst 后缀时必需，fragment 未列）。
8. **initramfs 模块清单可能不全**：modules 清单有 ext4/ufs/dwc3/usb_f_*/ath10k，
缺 cfg80211/mac80211/PCIe PHY（phy-qcom-qmp-pcie 类，确切模块名未核实）等依赖；
initramfs-tools 一般自动带依赖，但 MODULES=list 下须实测。另 BUSYBOX=auto 需 busybox 在 rootfs，
include 清单未显式含。修法：CI 打印 initramfs 内容清单 + 大小断言（≤16M 目标）。
9. **zram 压缩算法与内核 config 对齐**：overlay 用 zstd，fragment 只列 CRYPTO_LZO/LZ4，
缺 CRYPTO_ZSTD（pmOS base config 可能已有，未核实）。修法：fragment 补 CONFIG_CRYPTO_ZSTD=y 并加入校验清单。
10. **Docker 日志与 daemon 配置缺失**：无 daemon.json（log-opts 限量、iptables 模式确认）。
修法：overlay 加 /etc/docker/daemon.json。
11. **apt pin 内核包缺失**：无 preferences 封 linux-image-*，将来 apt install 误拉官方内核占数百 MB。
修法：overlay 加 apt preferences + Install-Recommends false。
12. **构建机 resolv.conf 烘焙**：cp /etc/resolv.conf 进 chroot 后未恢复为 resolved stub 软链。
修法：构建末尾重建软链。
13. **fake-hwclock / wireless-regdb / iw / python3 未显式装**（§3.1）。修法：补 include 清单。
14. **kernel fragment 缺项候选**：CONFIG_SECURITY_APPARMOR（若装 apparmor）、IP6_NF_* 全家
（Docker IPv6）、CONFIG_FUSE_FS（部分容器场景）；build-kernel.sh 校验清单可加 moby check-config 断言。
15. **workflow 钉版与存档**：actions 未钉 SHA、lk2nd 下载无 sha256 断言、CI 未存 dpkg -l/工具链版本；
kmod 未显式装（靠预装）。修法见 §5.4/5.5。
16. **overlay 细节**：usb-gadget 脚本 VID/PID 用 Google 0x18d1 占位（TODO 已标）、只开 ECM
（Windows 主机需 RNDIS，救援主机系统待确认）；firstboot-resize 无 e2fsck 前置；
journald 缺 Compress/SystemMaxFileSize；rootfs 挂载 noatime 未设。

---

## 8. 给四方评审的决策问题（10 条）

1. board-2.bin 首启提取：bdwlan30.bin 在 modem 分区的确切路径、ath10k-bdencoder JSON 的 names 写法
（QCA6174 PCIe bus/board-id 匹配串）谁能给出实证？提取失败降级策略是否接受「只 USB 网卡+告警」？
2. ath10k 标准固件：装 `linux-firmware-qualcomm-wireless` 拆分包（实验性删减用法）还是钉版 curl 三件套？
内核 CONFIG_FW_LOADER_COMPRESS_ZSTD 是否已开？
3. rmtfs 不装是否真不影响 PCIe QCA6174 WiFi（红米7A 反例是 WCNSS 集成式）？首启 dmesg 验证项怎么列？
4. docker.io（noble，版本随 pocket 漂移）vs docker-ce（官方仓）：哪个与 Tailscale FORWARD 链共存更稳？
daemon.json 是否固定 iptables 模式？
5. systemd-resolved/timesyncd 在 noble 是否独立拆包？DNS 走 resolved stub 还是 NM 直写 resolv.conf？
6. apparmor 装不装（连带 fragment 加 CONFIG_SECURITY_APPARMOR）？对 Docker profile 的实际收益值不值？
7. 蓝牙默认不装是否同意？若装，3T DTS 的 BT 节点与 qca 固件确切文件名谁核实？
8. 远程处理器节点 DTS disabled 清单（modem/ADSP/SLPI/venus/GPU/CAMSS）具体改哪几个节点？
禁用后功耗/温度 A/B 验收方法（PITFALLS 7.4）？
9. initramfs 精简清单完整版（UFS/PCIe PHY/dwc3/configfs/ath10k 依赖链确切模块名）+
busybox 来源，CI 内容断言怎么写？
10. 钉版粒度：内核 commit、pmaports config commit、lk2nd sha256、actions SHA、apt 是否上 snapshot 源？
哪些首跑前必须钉、哪些可后补？

---

## 9. 来源 URL

本地已核实材料（转述出处）：
- RESEARCH.md、PITFALLS.md（同目录）；其中先例/固件/电池节点来源见两文内链。

本次联网核实：
- Ubuntu noble systemd 包（255.4-1ubuntu8.x，arm64）：https://packages.ubuntu.com/noble/systemd
- Ubuntu noble qrtr-tools 1.0-2ubuntu3 / protection-domain-mapper 1.0-4ubuntu4 (arm64)：
https://packages.ubuntu.com/noble/arm64/protection-domain-mapper ；
pd-mapper 常驻 failed 被移出 seed：https://bugs.launchpad.net/ubuntu/+source/ubuntu-meta/+bug/2062667
- Ubuntu noble rmtfs 1.0-3：https://packages.ubuntu.com/en/noble/rmtfs ；
tqftpserv 1.0-5：https://packages.ubuntu.com/en/noble/tqftpserv
- Ubuntu noble docker.io（release arm64 24.0.7，updates 漂移）：https://packages.ubuntu.com/noble/docker.io
- Ubuntu noble mkbootimg 34.0.4-1build3 下载页：https://packages.ubuntu.com/noble/all/mkbootimg/download
- linux-firmware noble 拆分（qualcomm-wireless 等，20240318.git3b128b60-0ubuntu3.1）：
https://discourse.ubuntu.com/t/linux-firmware-split-in-noble-and-resolute/87528 ；
https://lists.ubuntu.com/archives/noble-changes/2026-September/058734.html
- Mesa noble 包（libgl1-mesa-dri/mesa-vulkan-drivers，arm64 24.0.5 起）：
https://packages.ubuntu.com/search?suite=noble&arch=any&searchon=names&keywords=mesa
- ath10k QCA6174 hw3.0 文件清单与许可（board.bin/board-2.bin/firmware-4/6.bin、qca rampatch_usb）：
Buildroot linux-firmware.mk 清单（转引）https://git.esiee.fr/leblona/buildroot-project/-/blob/37bf239c22d9b5228d366326304ad79e7d95aa4c/package/linux-firmware/linux-firmware.mk
- ath10k-bdencoder 工具（qca-swiss-army-knife，-c json -o board-2.bin）：
https://raw.githubusercontent.com/qca/qca-swiss-army-knife/master/tools/scripts/ath10k/ath10k-bdencoder ；
用法例：https://github-wiki-see.page/m/erstrom/linux-ath/wiki/Firmware
- 内核构建依赖官方清单（bc/flex/bison/dwarves/libssl-dev/libelf-dev，pahole 仅 BTF 时必需）：
https://docs.kernel.org/admin-guide/quickly-build-trimmed-linux.html
- GitHub ubuntu-24.04-arm runner 预装（gcc 12/13/14、clang 16/17/18、Docker 28）：
https://github.com/actions/runner-images/blob/main/images/ubuntu/Ubuntu2404-Arm64-Readme.md
- systemd-zram-generator noble universe 有包（转引）：https://blog.authon.dev/how-to-enable-zram-linux-dont-buy-ram

未核实项汇总（评审/首跑须清）：REPO-INVENTORY 未生成（仓库/OnePlusOSS/LOS vendor 盘点）；
蓝牙/触摸/音频/NFC/振动/LED 确切 CONFIG 与 DTS 节点；a530/venus/modem blob 确切路径与 firmware-name；
bdwlan30.bin 路径与 bdencoder names 写法；systemd-resolved/timesyncd noble 拆包情况；
hexagonrpcd/libssc noble 有无；CONFIG_FW_LOADER_COMPRESS_ZSTD 与 CRYPTO_ZSTD 在 base config 的状态；
initramfs 完整模块依赖链；arm64 docker.io updates pocket 当前版本。
