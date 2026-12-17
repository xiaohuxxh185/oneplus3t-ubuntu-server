# 同 CPU（msm8996 / 骁龙 820·821）项目与 ROM 参考盘点

> 调研日期：2026-12-17。目标机：一加 3T 原生 Ubuntu 24.04 arm64 无头服务器，主线 6.12 + lk2nd，WiFi/USB OTG/充电第一优先级，GPU/Venus 加速。
> 本文件只盘同 SoC 设备的项目与 ROM，提炼可迁移经验；与 `CORE-SOC.md`、`REPO-INVENTORY.md`、`PRIORITY-WIFI-USB-CHARGING.md`、`ROM-HIGH-VERSION.md` 重复处只给结论与指针。
> 证据强度：**实测**=有人真机跑过并记录；**源码**=仓/邮件列表/commit 可查；**转述**=聚合站/wiki 二手；**未核实**=本轮没找到直接证据，不等于不存在。

## 结论先行

1. **长期补丁源只有三处**：① 上游主线 `msm8996.dtsi` + 9 块已合入 DTS；② Nura（原 postmarketOS）共享内核包 `linux-postmarketos-qcom-msm8996` / `msm8996-mainline` staging 树；③ 2026 年新活跃的同 SoC 个人树（小米 5 的 Linux 7.0、Pixel sailfish 的 6.18 ACK、三星 Tab S3 的 7.3.1）。其余 Halium 系（Droidian/Ubuntu Touch/Sailfish）全是下游 3.18 内核 + libhybris，对主线 6.12 只有固件/参数参考价值，无补丁可直接搬。
2. **主线 DTS 只有 9 块板**：`msm8996-mtp`、`oneplus3`、`oneplus3t`、Sony tone `dora/kagura/keyaki`、小米 `gemini`、`natrium`（5s Plus）、`scorpio`（Note 2）。Pixel/XL、LG G5、HTC 10、努比亚 Z11、乐视 LePro3、Moto Z、华硕 ZenFone 3 Deluxe **均无主线 DTS**——它们走原生 Linux 的路基本不存在，只能 Android + Termux。这解释了为什么服务器实录集中在一加和小米。
3. **Android 线没有比 OP3T 更高的可信版本**：官方最高同级 LOS 22.2 / Android 15 / 4.4.302（小米 5、5s Plus、Pixel/XL、LG G5，2026-12 仍有构建）；OP3T 非官方 22.2 与之同级。聚合站宣称的 LOS 23.2/24（LG G5、小米 5/5s）未核到原帖源码，不当已证实。内核版本真正更高的是索尼 SODP 的 **4.9**（tone 平台，Android 10 Treble），4.14 试过不开机被回退。无头 Ubuntu 用主线内核，这些 Android 内核全部低于主线，价值在驱动行为、固件清单、shim 手法，不在内核本身。
4. **cpuidle 三层修复是全 SoC 唯一实现，未上游不是 OP3T 独有问题**：主线只有一个 idle state（PSCI `0x00000004`），pmOS 共享包默认关 `CONFIG_ARM_PSCI_CPUIDLE`（多台设备记开启锁死）。其他 8996 设备无同类 cluster/system 实现、无上游化进展。arttttt 的方案（vendor SMC `0xC4000021` + cluster `0x01000034/44` + system `0x02002344/44`，bit30 恒清）是目前唯一把空载从 2.3W/65–68°C 压到约 1.3W/43.3°C 的实测。**注意冲突**：一份较早的盘点称 cluster/system 多次尝试均复位、未打通；arttttt 后续长文与计数器（cluster 进入 215 万次、system 353 万次）表明已打通，以后者为准，定稿时拉分支逐提交核实。
5. **WiFi board-2.bin 路径已坐实**：OP3 的 `board-2.bin` 由 **`bdwlan30.bin`** 生成，该文件从基带镜像 **`NON-HLOS.bin`** 提取（pmOS MR3266），尚未上游化。8996 的 QCA6174 走 PCIe（`ath10k_pci`，168c:003e），不是 SNOC/SDIO——网上 WCN3990 的 `bus=snoc,qmi-board-id=ff` 写法对 OP3T 无效。bdencoder names 用 PCIe 格式 `bus=pci,vendor=168c,device=003e,subsystem-vendor=XXXX,subsystem-device=YYYY`，首启提取必须同时记录 `lspci -nn` 的 subsystem ID 与 dmesg 里 ath10k 尝试的 board name。小米 gemini/Sony/Pixel 的 board 文件来源未核实（包清单未取到）。
6. **USB host 唯一上游实测参照是小米**（TUSB320L extcon，pmOS wiki 标 OTG 与 USB networking 均 Works）；Sony tone 是 FUSB301+GPIO；OP3T 角色判定路径与两者都不同。SMBCHG 的 `otg-vbus` boost regulator 合入时明确「无 consumer」，须在 DWC3 节点加 `vbus-supply=<&chg_otg>`（label 以本地 DT 为准）才能无外电 host——OP3T host 源码通未实测，先核这一行与 extcon phandle 顺序。
7. **充电驱动共用但 PMIC 代次不同**：`qcom-smbchg.c` 已在主线（compatible `qcom,pmi8994-smbchg`/`pmi8996-smbchg`），小米三机与 Sony tone 为 PMI8996，OP3/3T 为 PMI8994 代，Pixel 另有 SMB1351 并联充电（主线不支持并联/QC3）。**注意冲突**：小米 5 wiki 至今写「无 charger 驱动、须进 recovery 充电」是过期状态，与驱动已合入、OP3T 实测限流可控矛盾，以源码与实测为准。SMBCHG 无可调浮充电压接口，输入限流闭环 hold 50% 是目前唯一已知做法；2026 年 lore 的 float-voltage 补丁是 `qcom_smbx.c`（SMB2），与 SMBCHG 无关，不可移植。
8. **GPU/Venus 无 OP3T 落后的进展；增量在 IPA**：Adreno 530 freedreno + 设备专属 `a530_zap.mbn`（SD820/821 不可混用），Venus 走老 venus 驱动（iris 未覆盖 8996），Tab S3 实测硬编硬解可用。**2026-12-07 IPA v2 十六补丁系列**（Nickolay Goppen）为 IPA v2.0/2.5/2.6L 补齐 BAM 传输、QMI 初始化、WAN filter，binding 新增 `qcom,msm8996-ipa`——8996 的 IPA 首次有主线驱动路径，但只在 sdm660-xiaomi-clover-plus 上测过，系列内只给 sdm630 加了 DTS 节点，**8996 节点与实测均缺**。这更新 `CORE-SOC.md`「IPA v2.5 未进主线、蜂窝数据基本不通」的口径为「补丁已提出、未合入未验证」，定稿前核实合入状态；首版仍默认禁用 modem。
9. **服务器实录只有 3 条长期记录，死因全是电池不是系统**：一加 3 双机 pmOS 小集群约一年双鼓包；一加 3 Android+Termux+AccA 两年多无事；OP3T pmOS 主线服务器带完整遥测。小米 5 Armbian 作者明说 24/7 未建立、WiFi 短传仅约 0.6MB/s。其余设备无家庭服务器/NAS/软路由/编译节点实录。编译节点与软路由在全 SoC 范围内均无实录，唯一经验是反的——构建放 CI，手机只 pull。

## 一、主线 Linux 项目盘点

### 上游 DTS 与共享内核包

| 设备 | 主线 DTS | Nura/pmOS 状态 | 内核 | 关键状态 | 对 OP3T 可迁移 | 不可迁移 | 证据 |
|---|---|---|---|---|---|---|---|
| 小米5 gemini | 有（2021） | **testing，仍维护** | 6.19.5-0 共享包 | WiFi Works 但不稳定信号差；USB 网络/OTG Works；电池 Partial（wiki 称不充电，已过期）；3D Works；通话/短信/数据 Partial 需大量 hack；相机/GPS Broken | 共享包全部 SoC 补丁；ath10k、USB host 供电、SMBCHG 使能 | 面板、电池数据、SLPI 传感器、codec | 转述（wiki） |
| 小米5s capricorn | **无** | testing 但设备包未入仓，pmbootstrap 选不了 | 6.2.0 旧记录 | USB 网络 Partial（不分配 IP）；触摸 Works；显示黑屏重启才好 | 仅证明同 SoC 可跑 | 全部板级 | 转述 |
| 小米5sPlus natrium | 有（8996Pro，board-id 47） | **archived** | 共享包 | 加入时更新 charger 驱动、修 qcom-ngd-ctrl 竞态；逐项矩阵未查到 | DTS 结构、charger/ngd 修复 | 双摄/面板/电池 | 转述 |
| 一加3 oneplus3 | 有（2022-10 系列） | **archived** | 共享包 | QCA6174 WiFi/BT、TFA9890、BQ27541、Synaptics RMI4、UFS、UART 测试点 | 与 3T 共用 `msm8996-oneplus-common.dtsi`，几乎全可迁移 | 电池容量/前摄 | 源码 |
| 一加3T oneplus3t | 有 | **archived**；v25.06 仍有固件包 | 共享包曾停 6.3.1，跳 6.19.5 后挂死；个人 6.12.95 服务器实测可用；2026-10 仍有上游补丁以 v6.19.5 为基在 3T 测试（LVS2 电压约束） | USB 网络 Works（172.16.42.1）；WiFi 需模块目录对齐；充电限流可控；GPU freedreno | 本机 | — | 实测+源码 |
| Sony XZ kagura | 有（tone） | not booting，mainline=no | 名义主线 | 无可用矩阵 | tone DTS/PMIC 参考 | eMMC（OP3T 是 UFS）、面板/相机 | 转述 |
| Sony X Performance dora | 有 | 共享包成员 | 共享包 | 逐项矩阵未查到；cpuidle 锁死类记录 | SoC 级补丁、cpuidle 前车之鉴 | 板级全部 | 转述 |
| Pixel sailfish/marlin | **无** | not booting（编译可、启动 panic） | 下游 3.18；2026-11 个人 ACK 6.18.32 + Android 17 GSI 实验树 | 实验树：ath10k 双频 WiFi 通、LTE 数据/短信通、FD530 GLES、USB ADB/MTP/CDC-ACM；相机/麦克/指纹/KeyMint 不通 | rmtfs+Radio HAL、ath10k、FD530 的 6.18 实现思路；modem 链路最完整参考 | A/B 分区、vendor 依赖、Android HAL | 实测（论坛帖+回复） |
| 乐视 LePro3 zl1 | 无 | archived | 未明 | 仅 a530_zap 提取经验（820/821 zap 不可混用） | zap 提取 | 全部 | 转述 |
| LG G5/HTC10/努比亚Z11/Moto Z/华硕ZS570KL | **均无** | 搜不到 Nura 设备页 | 仅下游 Android | — | 仅下游 DTS 作参数对照 | 全部，无主线补丁源 | 未核实（否定证据） |

注：小米 Note 2 scorpio 不在任务清单内但与 gemini 同状态、是共享包早期主力，查补丁时顺带看。三星 Tab S3（T820/T825，APQ8096）2026-11/12 活跃：7.3.1 + Nura/Arch ARM，WiFi/BT/音频/相机/Venus/充电/USB 网络均报通，LTE 禁用——当前最活跃的同 SoC 补丁源之一，但 DTS 未进主线清单。

### 项目维度

| 项目 | 维护状态 | 内核 | 源码/入口 | 对 OP3T 价值 | 证据 |
|---|---|---|---|---|---|
| msm8996-mainline（GitLab） | staging 树，2026-10 仍作 3T 测试基 | close-to-mainline | `gitlab.com/msm8996-mainline/linux.git` | **第一补丁源**，与 6.12 差集逐个 cherry-pick 固化 | 源码 |
| Nura/pmOS pmaports | 活跃（2026-09 改名，v26.06）；8996 多数 testing/archived | 共享包 6.19.5（gemini） | `linux-postmarketos-qcom-msm8996`、`device-oneplus-oneplus3t`（含 s6e3fa3/s6e3fa5 双面板子包） | config 与固件清单直接抄；archived 包须固化版本号 | 源码 |
| Mobian/Debian | 活跃（Trixie 6.12）但**无任何 8996 设备** | 6.12 LTS | Debian wiki | 无补丁；仅证明安装器自带 9 个 DTB | 源码 |
| Droidian/Halium | OP3 曾官方支持（2023-06-19），现无官方构建需自编 | 下游 3.18 + API28 | XDA 帖内链接 | WiFi/USB-OTG/蜂窝下游参数对照；主线不可直接用。回复实证：双网卡只活一张、移动数据需改 APN+重启 ofono、无 GSI fix 黑屏 | 实测（读回复） |
| Ubuntu Touch/UBports | 项目活跃（24.04 线），OP3/3T 停 xenial 阶段 3/5、kagura 1/5 | 下游 Halium 7.1/9 | UBports OTA-21 名单 | 同 Droidian，仅对照 | 转述 |
| Sailfish OS | 项目活跃（5.1），8996 port 全停 2019 | 下游 hybris | kagura 移植文档 | 无主线价值 | 转述 |
| Arch Linux ARM | 官方无 8996 设备；社区 ALARM rootfs + pmOS 内核 + lk2nd/extlinux（Tab S3 实作） | 借共享包 | Tab S3 仓 | extlinux 启动链参考，非补丁源 | 实测 |
| 个人活跃树 gemini-mainline-linux | 2026-08 文档，单人维护 | Linux 7.0 + Ubuntu 26.04 rootfs | github.com/huabin1010/gemini-mainline-linux | **Ubuntu rootfs + 主线内核现成范式**，与目标形态最接近；内核源码与构建产物不在 git、固件 gitignored，可复现性未独立验证 | 转述（项目自述） |

## 二、Android ROM 高版本盘点

| 设备 | 官方 LOS 最高 | 非官方/其他最高 | 内核 | Treble/GSI | 维护/最后构建 | 源码仓 |
|---|---|---|---|---|---|---|
| 小米5 gemini | **22.2 / A15** | /e/OS A15；聚合站称 LOS24 未核实 | **4.4.302** | vendor 分区化，GSI 可跑 | 活跃，2026-12-09 构建 | LineageOS/android_kernel_xiaomi_msm8996 |
| 小米5s capricorn | 16.0 / A9（停） | PixelExperience A11（2021-12 停）；聚合站 LOS24 未核实 | 3.18，未跟上 4.4 公共线 | 无成熟 Treble | 停更 | 同小米仓 |
| 小米5sPlus natrium | **22.2 / A15** | /e/OS A15 | 4.4（与 gemini 同仓） | 同 gemini | 活跃，2026-12-13 构建 | 同小米仓 |
| Pixel sailfish/marlin | **22.2 / A15**（需 repartition） | iodéOS 6.x/A15 非官方；/e/OS A15 | **4.4 移植** | A/B；重分区后可 GSI | 活跃（2026-12 仍有构建） | LineageOS/android_kernel_google_marlin |
| LG G5 h850/h830/rs988 | **22.2 / A15** | LOS 23.2/A16 非官方线索（未核到原帖）；LunarisAOSP A16 | **4.4 移植** | 非原生 Treble | 官方活跃，2026-12-12 构建 | LineageOS/android_kernel_lge_msm8996 |
| HTC 10 pme | 14.1 / A7.1（停） | LOS 19.1/A12.1 非官方（2023-05 末版） | **3.18** | 无 | 停更 | LineageOS/android_kernel_htc_msm8996 |
| Sony XZ kagura | 无官方 | LOS 15.1/A8.1 非官方（2022-04 EOL）；**SODP AOSP 10** | stock 3.18；**SODP 4.9** | SODP Treble | 停更 | sonyxperiadev/device-sony-tone |
| Sony X Performance dora | 无官方 | LOS 20/A13 非官方（Treble）；/e/OS-T A13；GSI A14 实测可开 | **4.4.302**；SODP 4.9 | Treble 成熟 | 低活跃，2026-10 仍有帖 | rik0612c/android_kernel_sony_msm8996 |
| 努比亚 Z11 NX531J | 无官方 | Havoc-OS A10 Treble（2020）；GSI A11（相机坏） | 3.18 CAF | Trebleizer 改造 | 停更 | lightvortex/android_kernel_nubia_msm8996 |
| 乐视 LePro3 zl1 | 18.1 / A11（停） | 无更高可信非官方 | 3.18 | LOS 15.1 起标 Treble | 停更 | LineageOS/android_kernel_leeco_msm8996 |
| Moto Z griffin | 18.1 / A11（停） | LOS 19.1/A12.1 非官方 beta（2024-02）；GSI A10 | **3.18**（帖回复明说无 BPF 进不了官方） | 非官方 Treble | 停更/低活跃 | LineageOS/android_kernel_motorola_msm8996 |
| 华硕 ZS570KL | 无官方 | LOS 14.1/A7.1 非官方 alpha（2017，回复多不开机） | 3.18 系（推断） | 无 | 死 | shakalaca/android_kernel_asus_zs570kl |
| 一加3/3T（对照） | 18.1 / A11（3.18） | **LOS 22.2/A15 非官方**（2026-11-30）；GSI A13 | **4.4.302** | 非官方 Treble vendor | 非官方活跃 | arvedviehweger/android_kernel_oneplus_msm8996 |

### 4.4 移植血统与 shim 手法

- 共同祖先：CAF msm8996 4.4 标签 + 索尼 Open Devices（SODP/kholk）4.4 bringup。小米线经 ZUK 内核组并入 LOS 官方仓；Pixel rootfan、LG npjohnson 团队、索尼 dora rik0612c、一加 dianlujitao→tangalbert919→arvedviehweger 各自适配板级驱动，一加线 credits 明写借了 LOS 小米 8996 内核。
- LOS 已把 msm8996/8998 做成 SoC 公共 4.4 内核（Changelog 32），shim 库公共化。eBPF 是分水岭：A12 起 iptables 被 eBPF 取代，3.18 无回移植被官方砍（Changelog 26），4.4 靠 BPF 回移植活到 A15。radio HAL 第二道坎：A14 QPR2 砍 radio@1.3 以下，靠 LOS 写 wrapper 恢复。
- **能迁移的**：各设备 vendor 树 `proprietary-files.txt` 是现成 blob 清单（a530_zap、venus、adsp/modem、board-2 校准、acdb），小米/Pixel/LG 的 22.2 vendor 树维护最勤，可对照 OP3T 提取结果查漏；BoardConfig 的 cmdline（earlycon 地址、ramoops/pstore 保留区、UART pinmux 恢复参数）；充电/热控/频率表数值；Pixel repartition 与 OP3T Treble 改造证明 GPT 改分区表在这代 bootloader 可行。
- **借不了的**：HAL/shim/radio wrapper 本身（Ubuntu 不跑 HIDL/AIDL，HAL .so 进不了 glibc）；相机/指纹/IMS blob 栈；4.4/4.9 内核本体（CAF 私有栈与主线子系统不兼容）；各设备专属驱动（LG Quad-DAC、HTC BoomSound、Moto Mods 等）。

## 三、内核补丁跨设备核实

### cpuidle / cluster / system idle

- 主线 `msm8996.dtsi` 只有一个 idle state（`arm,psci-suspend-param=<0x00000004>`，entry 130µs/exit 80µs/min-residency 300µs，缺 `local-timer-stop`），十块板无一覆盖。pmOS 共享包 `CONFIG_CPU_IDLE=y` 但 `# CONFIG_ARM_PSCI_CPUIDLE is not set`，只剩 WFI。证据：源码。
- genpd 分层 PSCI 机制已在主线（2018 系列，示例板 MSM8916），8996 从未有人提交 domain DT 节点；8998 四 state 可作格式参照，参数不可抄。
- arttttt 方案：vendor SMC `0xC4000021` 作 per-core 深态；cluster `0x01000034/44`；system `0x02002344/44`；bit30 恒清；弃 genpd 写 `drivers/cpuidle/cpuidle-msm8996.c`（约 260 行）+ `smp.c` 约 20 行 IPI 补丁（作者自评最难过审）。**min-residency 是关键参数**：PSCI 态 800µs、cluster retention 1000µs、cluster 断电 5000µs，过低（250µs）概率性复位。作者自认 PSCI 态 entry/exit 写反未修。证据：实测（单机计数器+遥测）。
- Sony/小米/Pixel 有无私下同类实现：未核实，搜索无命中；8996Pro 固件是否接受同一组参数未核实，不可假设。

### ACD / cpufreq / thermal

- ACD 半频修复 SoC 级共用：2026-10-19 Baryshkov 十补丁系列 05/10 为正解，2026-11-08 subset 已合入（commit `69ead47d`）。待对照：评审指出旧频 >1190.4MHz 时 SMUX 输出超 `MAX_PLL_MAIN_FREQ` 595.2MHz，下游 `acd_safe_freq()` 有钳位；arttttt 6.12 分支带合入版还是钳位修正版未核实，建议 diff。同系列含 mmcc 保 `mmss_mmagic_maxi_clk` 常开、8996Pro CBF post-divider 与 droop code。证据：源码。
- cpufreq OPP 表在 `msm8996.dtsi` 共用，speedbin efuse 决定上限，8996Pro 在 `msm8996pro.dtsi` 删表重建。无 CPU rail 驱动，VDD APC 静态 nominal，所有设备一致。
- thermal：TSENS 21 传感器与 thermal-zones 全在 `msm8996.dtsi`，CPU/GPU trip 75°C passive、95/110°C critical。LMH 是 sdm845 的，8996 无 DT 节点无启用记录，勿盲开。

### WiFi board-2.bin

- 见结论 5。固件落点 `/lib/firmware/ath10k/QCA6174/hw3.0/{board-2.bin,firmware-6.bin}`。PCIe 设备通常无 DT wifi 节点，`qcom,calibration-variant` 这条 DT 路径对 OP3T 大概率用不上（推断，未核实），靠 subsystem ID 匹配。
- gemini 的 firmware 包是否含自制 board-2 还是吃上游通用条目未核实；Sony tone、Pixel 来源同样未核实。
- arttttt 实测 OP3T 需 `pcie_aspm=off pci=nomsi`；gemini 7.0 树是否需要同样参数未核实。

### USB / VBUS / 充电

- DWC3 glue `dwc3-qcom.c` SoC 节点共用；2025 年 extcon 已迁 role-switch/Type-C 框架，旧 DT 走 `dwc3-qcom-legacy.c`，6.12 分支 cherry-pick 新补丁须注意。
- 小米 TUSB320L extcon 是上游唯一 DWC3+extcon 非 GPIO 平台，flatten 时需改 `usb-c-connector`+role-switch；Sony tone FUSB301+`usb3_id` GPIO，有「USB 唤醒 6 分钟」修复（限 HS）。
- VBUS 与充电见结论 6/7。电池参数走 `monitored-battery`（`constant-charge-current-max-microamp` 等，OP3 电池节点 3A/4.35V，3T 3400mAh）。

### GPU / Venus / modem / IPA

- 见结论 8。GPU zap 固件路径 `qcom/msm8996/oneplus3/a530_zap.*`，freedreno FD530 GLES 3.1；2026 年 gemini 7.0、Pixel 6.18、Tab S3、Axon 7 均实测可用。Pixel 移植提到 BIMC DDR 带宽投票，OP3T 是否缺失未核实。
- Venus `qcom,msm8996-venus`，固件 `qcom/venus-4.2/venus.mbn`，板级 DT 覆盖 `firmware-name`，频率表含 4K60 解码档 520MHz。2026-08 Venus 低 IOVA 保留区补丁涉及 `msm8996.dtsi`，6.12 基线需确认是否已含。
- Modem/QRTR：`mss_pil` 加载 mba+modem，QRTR ns 自 5.9 在内核内，用户态需 rmtfs/tqftpserv/pd-mapper。gemini 通话/短信/数据 Partial；Pixel 实验树 LTE 数据+短信通、通话音频不通。
- IPA v2 系列见结论 8。另 2026-09 PCIe phy/GPIO 移到 root port 节点的 DT 清理（8996），6.12 分支大概率没有，影响 WiFi DT 写法对照。

## 四、服务器/常开实录

| 设备 | 系统 | 用途 | 功耗/温度 | 稳定性与翻车点 | 证据 | 可迁移点 |
|---|---|---|---|---|---|---|
| 一加3 ×2 | pmOS 主线 | 小集群 | 无数据 | **约一年两台电池先后鼓包**，服务迁回 NAS，等直供电模块 | 实测（LINUX DO 本人回复） | 反面教材：系统能跑一年，死因电池。无充电上限=一年量级鼓包 |
| 一加3 | Android root+Docker 内核+Termux | 旧手机服务器 | 无数据 | AccA 充电控制，**两年多无问题** | 实测（V2EX 回复） | 充电控制是分水岭 |
| 一加3T | pmOS 主线 6.3.1→6.12.95，lk2nd，Docker | Telegram bot+Portainer，Tailscale | 修复前 2.3W/65–68°C；修复后约 1.32W/43.3°C | 6.19.5 挂死；fastboot flash userdata 假成功；4Kn 需 sector-size 4096 | 实测（长文+遥测+源码仓） | 几乎全部可借，见 `PITFALLS.md`/`CORE-SOC.md` |
| 小米5 | 社区 Armbian（Debian 12） | WiFi-first 小服务器，Docker | 无功耗数据；WiFi 短传约 0.6MB/s | **作者明说 24/7 未建立**，24 小时验收门被取消 | 实测（仓 README 自述） | WiFi 吞吐做不了 NAS/下载/软路由；USB NCM 管理口可借 |
| 小米5 | pmOS v26.06+Phosh，6.19.5 | 桌面适配实验 | 掉电快 | 跑 3 天刷回 LOS；WiFi PCIe 链路迟到靠 120 秒 rescan 服务自愈（76–86 秒联网，5 次重启 2 次复现）；USB PHY PLL 锁定失败靠 60 秒后重探测 `6a00000.usb` | 实测（适配日志） | **WiFi/USB 开机竞态是 8996 主线通病**，无头常开须预置自愈服务 |
| 小米5s/5sPlus | pmOS | 移植测试/无实录 | — | 5s 显示黑屏、USB 不分配 IP | 转述 | 无 |
| Pixel/XL、Sony XZ/XP | pmOS not booting/共享包 | 无服务器实录 | — | 主线路线不通或无记录 | 转述 | 仅 cpuidle 默认关问题共享 |
| LG G5/HTC10/努比亚/乐视/Moto Z/华硕 | 无主线 DTS | **未搜到任何常开实录** | — | G5 可拆电池、HTC10/G5/Moto Z 有 microSD，硬件适合常开但没人做/没人发 | 未核实（阴性结果） | 无，只能 Android+Termux 通用路线 |

通用经验（跨机型共识，非 8996 专属）：电池头号死因，对策优先级浮充 40–60% > 智能插座定时 > 直供电模块；构建与重活不上机（CI 构建手机 pull，不编译不转码）；遥测先行（5 分钟一条温度/电流/电量 CSV）；刷机留后路（全分区备份、读回哈希、initramfs telnet 探活 172.16.42.1:23）。

## 五、设备 × 项目总表

| 设备 | 主线 DTS | Nura/pmOS | Mobian | Droidian/Halium | Ubuntu Touch | Sailfish | Arch ARM | 官方 LOS 最高 | 非官方最高 | 服务器实录 |
|---|---|---|---|---|---|---|---|---|---|---|
| 小米5 gemini | 有 | testing 维护 | 无 | 未查到 | 未查到 | 未查到 | 社区借内核 | 22.2/A15 | /e/OS A15 | Armbian（24/7 未建立） |
| 小米5s capricorn | 无 | 包未入仓 | 无 | 未查到 | 未查到 | 未查到 | 无 | 16.0/A9 | PE A11 | 无 |
| 小米5sPlus natrium | 有 | archived | 无 | 未查到 | 未查到 | 未查到 | 无 | 22.2/A15 | /e/OS A15 | 无 |
| Pixel sailfish/marlin | 无 | not booting | 无 | 未查到 | 未查到（3a 起） | 未查到 | 无 | 22.2/A15 | iodéOS A15 | 无 |
| LG G5 | 无 | 无页 | 无 | 未查到 | 未查到 | 未查到 | 无 | 22.2/A15 | 23.2 线索未核实 | 无 |
| HTC 10 pme | 无 | 无页 | 无 | Halium 文档有页 | 未查到 | 未查到 | 无 | 14.1/A7.1 | 19.1/A12.1 | 无 |
| Sony XZ kagura | 有 | not booting | 无 | 未查到 | xenial 1/5 | 3.0.1.11 停 2019 | 无 | 无 | SODP A10/4.9 | 无 |
| Sony XP dora | 有 | 共享包 | 无 | 未查到 | 有支持记录 | 未查到 | 无 | 无 | LOS20/A13 | 无 |
| 努比亚 Z11 | 无 | 无页 | 无 | 未查到 | 未查到 | 未查到 | 无 | 无 | Havoc A10/GSI A11 | 无 |
| 乐视 LePro3 zl1 | 无 | archived | 无 | 未查到 | 未查到 | 未查到 | 无 | 18.1/A11 | 同级 | 无 |
| Moto Z griffin | 无 | 无页 | 无 | 未查到 | 未查到 | 未查到 | 无 | 18.1/A11 | 19.1/A12.1 beta | 无 |
| 华硕 ZS570KL | 无 | 无页 | 无 | 未查到 | 未查到 | 未查到 | 无 | 无 | 14.1/A7.1 alpha | 无 |
| 一加3 oneplus3 | 有 | archived | 无 | 曾官方支持 | xenial 3/5 | Sailfish3 停 2019 | 社区借内核 | 18.1/A11 | 22.2/A15 | 双机集群一年鼓包 |
| 一加3T（目标机） | 有 | archived | 无 | 同 OP3 | xenial 3/5 | 同 OP3 | 社区借内核 | 18.1/A11 | 22.2/A15 | pmOS 服务器实测 |

## 六、可迁移清单（按子系统分组）

### WiFi

| 条目 | 来源项目 | 落法 |
|---|---|---|
| board-2 由 `bdwlan30.bin` 生成、源在 `NON-HLOS.bin` | pmOS MR3266（OP3） | 首启从本机 modem 分区递归探测 `bdwlan*.bin`，bdencoder 生成 board-2，公开仓不存 blob |
| bdencoder names 用 PCIe 格式，禁 SNOC 写法 | 内核无线文档/ath10k | names 写 `bus=pci,vendor=168c,device=003e,subsystem-vendor=XXXX,subsystem-device=YYYY`，XXXX/YYYY 首启从 `lspci -nn` 与 dmesg 动态生成 |
| `pcie_aspm=off pci=nomsi` | arttttt 实测 | 烘焙进 boot image cmdline（pmbootstrap 会忽略 profile cmdline，写 header 固定偏移） |
| 链路迟到 rescan 自愈 | 小米5 pmOS 适配日志 | 预置服务：开机等链路、超时 rescan，76–86 秒联网量级要有耐心窗口 |
| vendor 树 blob 清单查漏 | LOS 22.2 小米/Pixel/LG vendor 树 | 对照 `proprietary-files.txt` 核提取清单 |

### USB

| 条目 | 来源项目 | 落法 |
|---|---|---|
| host 供电须 `vbus-supply` 接 SMBCHG otg-vbus | SMBCHG 合入记录 | 定稿核 DWC3 节点 `vbus-supply=<&chg_otg>` 与 extcon phandle 顺序，host 实测枚举外设 |
| TUSB320L/FUSB301 角色判定差异 | 小米/Sony 主线 DTS | OP3T 路径不同，不照抄；保持 otg 靠 extcon 切换，不强制 peripheral |
| USB PHY PLL 锁定失败重探测 | 小米5 pmOS 日志 | 预置开机 60 秒后重探测 `6a00000.usb` 的自愈服务 |
| gadget 网 172.16.42.1 救援口 | OP3T/gemini 实测 | RNDIS+NCM 双 configuration+ACM+固定 MAC（见 `PRIORITY-WIFI-USB-CHARGING.md`） |
| extlinux 启动链 | Tab S3 Arch ARM 实作 | lk2nd+extlinux 作备选引导参考 |

### 充电

| 条目 | 来源项目 | 落法 |
|---|---|---|
| 输入限流闭环 hold 50% | arttttt 实测 | 20s 周期读 bq27541、调 `input_current_limit`，补 online 门控/温度降流/SOC 漂移告警 |
| 无浮充电压接口、SMB2 补丁不可移植 | SMBCHG 源码 | 不找 float-voltage 参数，闭环是唯一路 |
| 无充电上限一年鼓包 | 一加3 双机实录 | 上线前目检鼓包，浮充服务第一验收项，遥测 CSV 常驻 |
| 电池不可拆、假电池需稳压源 | arttttt 实测 | 电池定位尖峰缓冲+短时掉电，不当 UPS；直供电模块作后备选项 |
| `monitored-battery` 参数 | 主线 DTS | 核 3T 电池节点 3A/4.35V/3400mAh 与原厂对照 |

### CPU

| 条目 | 来源项目 | 落法 |
|---|---|---|
| cpuidle 三层参数与 min-residency | arttttt 实测 | 钉分支 commit 逐提交核 cpuidle 组；验收看计数器与温度，不看「能开机」 |
| ACD 修复合入版 vs 钳位修正版 | 上游 2026-11 合入 | diff `clk-cpu-8996.c` 的 `acd_safe_freq()`，缺钳位则回移 |
| speedbin 压 power 簇起步 | 主线 OPP 表 | bin0 2188.8/2342.4、bin2 1593.6/1900.8，先压 1593.6 跑分验收再放开 |
| LMH 不开 | sdm845 驱动记录 | 8996 无节点，thermal 靠 TSENS+实测兜底 |
| 构建不上机 | arttttt/全 SoC 无编译实录 | CI 构建手机 pull，定位轻量常驻服务 |

### GPU / Venus

| 条目 | 来源项目 | 落法 |
|---|---|---|
| zap 设备专属、820/821 不可混 | 乐视论坛回复/pmOS 固件包 | 首启本机提取 `a530_zap`，不借其他设备 blob |
| Venus 老驱动+520MHz 4K60 档 | 主线 venus 驱动 | `CONFIG_VIDEO_QCOM_VENUS`，固件首启提取，显示节点默认关备回退 boot |
| Venus 低 IOVA 保留区补丁 | 2026-08 lore | 核 6.12 基线是否已含，缺则 cherry-pick |
| BIMC DDR 带宽投票 | Pixel 6.18 移植 | 核 OP3T DTS 是否缺失，缺则对照补 |
| Mesa 最小离屏集 | gemini 7.0/Pixel 6.18 实测 | GLES 3.1/3.2 离屏+compute，OpenCL/Vulkan 不规划 |

### 基带

| 条目 | 来源项目 | 落法 |
|---|---|---|
| IPA v2 十六补丁系列 | 2026-12-07 lore | 定稿核合入状态；首版默认禁用，实验里程碑再补 8996 DTS 节点实测 |
| rmtfs/tqftpserv/pd-mapper 用户态 | Pixel 实验树/gemini wiki | QRTR 包预装不启（四方裁决），试蜂窝才 enable |
| modem Partial 是常态 | gemini wiki | 不作 4G 备份上行承诺，WiFi/USB 网作唯一主链路 |
| EFS 先备份只读 | ROM 线通用 | 实验启用 modem 前备份 EFS/modem/persist，L1–L6 设门验收 |

## 七、活跃度与固化清单

**仍活跃（2026-12 有构建/提交，可作长期补丁源）**：上游主线 msm8996、msm8996-mainline staging、Nura gemini testing 线、LOS 22.2 官方线（小米5/5sPlus/Pixel/LG G5）、OP3T 非官方 LOS 22.2、个人树（gemini 7.0、Pixel 6.18、Tab S3 7.3.1，单人维护作参考不作依赖）。按项目计 6 条线活跃，其中能给主线 6.12 供补丁的只有前三条。

**已归档/停更（参数趁现在固化）**：OP3/3T/natrium/zl1 的 pmaports 包版本与 deviceinfo（含 `--sector-size 4096`、双面板子包）、6.3.1/6.12.95 已验证 config 全文、固件包文件清单及哈希、SMBCHG+extcon+vbus-supply 补丁集、cpuidle 参数（`0x00000004`+hyp-psci SMC，latency 40/120/400µs 量级以分支源码为准）、Droidian/Ubuntu Touch/Sailfish 的 8996 port 记录、HTC/努比亚/乐视/Moto/华硕全部 ROM 线。

## 八、定稿决策问题（6 条）

1. IPA v2 系列定稿时合入状态如何？若已合入，首版是否仍默认禁用 modem、只把 8996 DTS 节点列实验里程碑？
2. arttttt 6.12 分支的 ACD 是合入版还是带 `acd_safe_freq()` 钳位修正版？diff 结果决定是否回移。
3. cpuidle cluster/system 在所钉 commit 上默认开还是关？以分支源码与计数器验收为准，不采信二手盘点的冲突说法。
4. board-2 首启提取的 names 动态生成逻辑：subsystem ID 与 dmesg board name 两路都采，提取失败降级 USB gadget 网络，是否接受？
5. USB host 的 `vbus-supply` 核查与实测排在刷机后第几验收位？host 常开与充电物理互斥，形态 A/B 拓扑是否定版？
6. 个人树（gemini 7.0/Tab S3/Pixel 6.18）只作参考不作依赖，是否同意？其 config fragment/DTS overlay 借用须逐项核来源。

## 九、来源 URL

主线/Nura：

- https://git.zx2c4.com/wireguard-linux/tree/arch/arm64/boot/dts/qcom/Makefile?h=update-toolchain&id=45b890f7689eb0aba454fc5831d2d79763781677
- https://mirror.volia.net/debian/dists/sid/main/installer-arm64/20260628/images/device-tree/qcom/
- https://moritz.ddns.berlin/kiwix/content/wiki.nura.eco_en_all_maxi_2026-10/Xiaomi_Mi_5_(xiaomi-gemini)
- https://moritz.ddns.berlin/kiwix/content/wiki.nura.eco_en_all_maxi_2026-10/Xiaomi_Mi_5s_(xiaomi-capricorn)
- https://moritz.ddns.berlin/kiwix/content/wiki.nura.eco_en_all_maxi_2026-10/Sony_Xperia_XZ_(sony-kagura)
- https://moritz.ddns.berlin/kiwix/content/wiki.nura.eco_en_all_maxi_2026-10/Google_Pixel_(google-pixel)
- https://moritz.ddns.berlin/kiwix/content/wiki.nura.eco_en_all_maxi_2026-10/MSM8996_Mainlining
- https://opendevicedb.org/devices/xiaomi/mi-5s-plus/
- https://opendevicedb.org/devices/leeco/le-pro3/
- https://devices.ztos.online/cross/oneplus-oneplus3
- https://devices.ztos.online/cross/xiaomi-natrium
- https://docs.nura.eco/pmaports/main/device-categorization.html
- https://pkgs.nura.eco/package/v25.06/postmarketos/aarch64/device-oneplus-oneplus3t-nonfree-firmware
- https://wiki.debian.org/Mobian/Devices
- https://docs.somainline.org/platform/msm8996/sony/kagura/
- https://github.com/huabin1010/gemini-mainline-linux/blob/HEAD/README.md
- https://xdaforums.com/t/os-kernel-linux-7-3-t820-t825-mainline-linux-nura-postmarketos-plasma-android-lineageos-dual-boot.4809979/
- https://xdaforums.com/t/rom-gsi-kernel-17-0-qpr3-6-18-experimental-android-17-qpr3-cinnamonbun-on-ack-mainline-linux-6-18-for-google-pixel-sailfish.4809256/

Halium 系：

- https://xdaforums.com/t/oneplus3-t-official-droidian-debian-bookworm-for-oneplus-3-t.4482691/
- https://ubports.com/blog/ubports-news-1/ubuntu-touch-ota-21-release-3798
- https://xdaforums.com/t/treble-gsi-ubuntu-touch-for-oneplus-3-3t.4123989/
- https://git.ix5.org/felix/sx-docs/src/branch/master/content/posts/sailfish-installation-kagura.md
- https://docs.halium.org/en/latest/supplementary/devices/pme.html

Android ROM：

- https://xdaforums.com/t/rom-4-4-unofficial-lineageos-16-0-with-4-4-kernel.3963455/
- https://thecustomrom.com/roms/lineageos/gemini
- https://xdaforums.com/t/kernel-a15-sukisu-susfs-gemini-custom-kernel-for-lineage-22-2.4775995/
- https://thecustomrom.com/devices/xiaomi/capricorn
- https://android-rom-compat.peng.ly/devices/xiaomi/mi-5s-plus/
- https://xdaforums.com/t/official-lineageos-22-0-for-the-google-pixel-repartition-only.4656480/
- https://xdaforums.com/t/official-lineageos-22-0-for-the-google-pixel-xl-repartition-only.4656481/
- https://thecustomrom.com/roms/lineageos/h850
- https://romhaven.wikioasis.org/wiki/LG_G5_(h850)
- https://xdaforums.com/t/official-lineageos-20-for-the-lg-g5.4618093/
- https://xdaforums.com/t/rom-12-1-pme-lineageos-19-1-unofficial.4405291/
- https://xdaforums.com/t/rom-11-0-pme-lineageos-18-1-unofficial.4221753/page-4
- https://xdaforums.com/t/eol-eas-hmp-unofficial-lineage-os-15-1-for-xperia-xz.4418023/
- https://sx.ix5.org/info/sony-devices/
- https://github.com/sonyxperiadev/device-sony-tone
- https://xdaforums.com/t/unofficial-lineage-19-1-for-xperia-x-performance-treble.4479363/
- https://community.e.foundation/t/unofficial-build-sony-xperia-x-performance-dora-for-e-os-t/62848
- https://xdaforums.com/t/nx531j-10-0-treble-havoc-os-3-7-unofficial-nubia-z11.4089573/
- https://xdaforums.com/t/share-nubia-z11-nx531j-project-treble-android-10-11-aonly-gsi.4544987/
- https://wiki.lineageos.org/devices/zl1/build/variant1
- https://xdaforums.com/t/rom-12-1-lineageos-19-1-for-griffin-unofficial-18-feb.4496379/
- https://xdaforums.com/t/unofficial-lineageos-14-1-for-zs570kl.3589366/
- https://xdaforums.com/t/rom-unofficial-15-lineageos-22-2-for-oneplus-3-3t.4810786/post-90841839
- https://github.com/tangalbert919/android_kernel_oneplus_msm8996
- https://xdaforums.com/t/official-k4-4-beta-k4-9-aosip-pie.3870101/page-11
- https://lineageos.org/Changelog-32/
- https://lineageos.org/Changelog-26/
- https://xdaforums.com/t/rom-15-unofficial-lineageos-22-2-for-the-zte-axon-7-a2017g.4807999/

内核补丁：

- https://www.cybersecurity-now.co.uk/article/330218/how-i-fixed-power-management-on-a-mainline-oneplus-3t
- https://hackernoon.com/how-i-turned-a-oneplus-3t-into-a-postmarketos-home-server
- https://lore.kernel.org/phone-devel/1H1PLR.S9UFOHIJCU6S@gmail.com/T/
- https://lore.kernel.org/linux-clk/c3ac769f-59be-408a-81c8-9d6a2693d3f2@oss.qualcomm.com/
- https://lore.kernel.org/lkml/8c26d851-0ae7-466e-9e89-3b54b0559b0a@ieee.org/T/
- https://lists.openwall.net/netdev/2026/12/07/466
- https://lists.openwall.net/linux-kernel/2026/10/30/736
- https://lore.kernel.org/linux-arm-msm/?t=20181219221102
- https://ayakael.net/forge/pmaports/commits/commit/2bb6c15cbdfa1f54790030de8df4970a51422b98?page=3
- https://lwn.net/Articles/1008521/
- https://lore.kernel.org/lkml/20260807162405.GA896590-robh@kernel.org/T/

服务器实录：

- https://linux.do/t/topic/2898183?page=3
- https://www.v2ex.com/amp/t/1186994
- https://blog.ponder.work/2026/11/02/postmarketos-on-xiaomi-mi5/
- https://www.nodeseek.com/post-472933-1
- https://news.ycombinator.com/item?id=31841051

未核实明说：capricorn/kagura 高版本（A12+）非官方 LOS 未找到可信构建；小米 5/5s LOS24 与 LG G5 LOS23.2 只有聚合站记录；华硕 ZS570KL 内核确切版本号帖内未明示；gemini/Sony/Pixel 的 board-2 来源未取到包清单；Sony/小米/Pixel 有无私下 cpuidle 实现无命中；LG G5/HTC10/努比亚/乐视/Moto Z/华硕/Sony/Pixel 均无家庭服务器长期实录；酷安/B站/知乎未搜到同 SoC 常开实录。
