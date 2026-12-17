# 一加 3/3T 第三方 ROM 高版本适配盘点

> 调研日期 2026-12-17。用途：供 Groq / Gemini / Hermes / Vibe 四方评审，回答「第三方 ROM 库的高版本适配对无头 Ubuntu Server（主线内核 6.12 + lk2nd + Ubuntu 24.04 arm64）有什么可借鉴」。
> 标注：= 帖内用户/作者真机记录；= 维护者自述、索引帖、第三方数据库；= 没查到一手证据，不编造。XDA 长帖读了 OP 与多页回复抽样，未逐楼读完的在文中明说；LOS 22.2、LOS 19.1、GSI Duet 三帖较短，读了全部可见回复。

## 0. 结论先行

1. **天花板已被捅破到 Android 15**：2026-11-30 出现非官方 LineageOS 22.2（Android 15）公开构建，关键不是换 ROM，而是把内核从下游 3.18 换成了 **4.4.302-perf+ 移植内核**（dianlujitao 原始移植 → tangalbert919 rebase → arvedviehweger/dk5av 完成）。有下载包名、device/kernel/vendor 三仓源码分支、至少两名用户实际刷机反馈（一位称一切正常，一位报热点不工作）。证据强度中上，但只有一个构建、帖龄约两周、维护者是 XDA 新号，长期维护未证实。
2. **Android 12 只有残缺包，13/14 原生 ROM 无可核实构建**：2022 年 LOS 19.1（A12，3.18 内核）无 SIM/蓝牙、相机崩，属「能开机截图」级；A13 只有 2026 年 GSI 拼凑 alpha（蜂窝死、permissive、要重分区）；A14 原生构建未搜到。所谓 PixelExperience 13.0 只有一条无链接的用户自述，按未核实处理。
3. **其余全部 ROM 封顶 Android 11 且停维护**：crDroid、PixelExperience、Evolution X、DerpFest、ArrowOS、Havoc、dotOS、Xtended、/e/OS、DivestOS 等最高 A10/A11，内核清一色 3.18，vendor 清一色 OOS 9.0.6 blob。AwakenOS、Project Elixir、StagOS、SparkOS、PixelOS、VoltageOS、iodéOS、CalyxOS、GrapheneOS、Syberia、Corvus、Fluid、CherishOS **均无 OP3/3T 构建**，明说搜不到。
4. **仍在动的只有三条线**：① LOS 22.2/A15（2026-11，单构建）；② hardened LineageOS 18.1（MSe1969，microG+签名，2025-12 仍有构建，A11 安全补丁回补）；③ LineageOS for microG 的 vanilla 18.1 月度构建（2026 年仍在构建名单内）。其余项目维护数 = 0。
5. **对 Ubuntu 路线的净影响：不改变草稿路线，但补上三个硬参数**——boot image 参数与分区大小从 LOS 22.2 的 BoardConfig 原文核实（与 RESEARCH.md 暂借的 marlin 值一致，TODO 可关闭）；Treblize 证明 sdf5 未用分区可改名复用；2026 年 9GiB 重分区 GSI 证明 GPT 大改 + 双 GPT 回读校验在实机可跑。HAL/blob 本身借不了（bionic 进不了 glibc），闭源驱动代码依然不存在。**没有任何主线内核 Android ROM**，主线只出现在 postmarketOS/lk2nd 路线。

## 1. 高版本天花板结论

| 层级 | 版本 | 代表 | 证据强度 | 可用性 |
|---|---|---|---|---|
| 官方天花板 | Android 11 | LineageOS 18.1 官方（2024-03 停）、crDroid 7.19（2022-06） | 强（官网/官方帖） | 稳定日用，已 EOL |
| 续命天花板 | Android 11 + 新补丁 | hardened LOS 18.1（2025-12 构建）、DivestOS 18.1（2024-11/12 ASB）、/e/OS v2.2-r（2024-07）、LOS4microG vanilla 18.1（2026 月度构建） | 强 | 稳定，补丁靠回补 |
| 残缺突破 | Android 12 | LOS 19.1 非官方（2022-03，3.18 内核） | 强（帖内一致） | 不可用：无 SIM/蓝牙、相机崩 |
| GSI 演示 | Android 13 | 3T Duet XperiaUI/HyperOS GSI（2026-12，alpha） | 中（单台 128GB 实测） | 演示级：蜂窝死、permissive、未加密 |
| **实际最高** | **Android 15** | **LOS 22.2 非官方（2026-11-30，4.4.302 内核）** | 中上（源码三仓+2 例用户实装） | 自述全功能，热点坏；待机/发热/SELinux/加密无数据 |
| 在研 | Android 17 目标 | keyvannn 的 4.4 内核 fork（lineage-24.0 分支，2026-12-02 提交） | 弱（只有内核仓，无 ROM 包） | 未发布 |

官方放弃 A12+ 的确切原因：LineageOS Changelog 26 称 AOSP 以 eBPF 取代 iptables，只有内核 4.9+ 具备所需能力，4.4 靠 backport 勉强，3.18 及以下「may be the end of the road」，hacky workaround 会破坏包过滤故不合并；Changelog 27 表格明确 MSM8996=3.18 停在 18.1、MSM8998=4.4 到 20。来源：https://lineageos.org/Changelog-26/ 、https://lineageos.org/Changelog-27/

## 2. 项目总表

| 项目 | 最高 Android | 最新构建 | 维护 | 内核 | vendor 来源 | 可用性 |
|---|---|---|---|---|---|---|
| LineageOS 官方 | 11（18.1） | 约 2024-03 停 | 否 | 3.18 | OOS 9.0.6 / TheMuppets | 稳定 EOL |
| LOS 22.2 非官方（dk5av） | **15** | 2026-11-30 | 单构建，未证实持续 | **4.4.302** | arvedviehweger vendor 仓 lineage-22.2 分支 | 自述全好，热点坏 |
| LOS 19.1 非官方（andr01dfr3ak） | 12 | 2022-03-22 | 否 | 3.18.124 | OOS 系（vendor 补丁 2019-10） | 残缺不可用 |
| hardened LOS 18.1（MSe1969） | 11 | 2025-12-21 构建记录 | **是** | 3.18+回补 | LOS 18.1 系 | 稳定，microG/签名 |
| LOS for microG vanilla 18.1 | 11 | 2026 月度构建名单含 oneplus3 | **是** | 3.18 | LOS 18.1 系 | 稳定 |
| crDroid 7.19 | 11 | 2022-06-18 | 否 | 3.18 | TheMuppets | 稳定 EOL |
| PixelExperience | 11 | 2021-09-21 | 否 | 3.18 | OOS 9.0.6 | 稳定 EOL |
| Evolution X | 11 非官方（官方 10） | 2021-05-16 | 否 | 3.18 | CAF LA.UM.8.6.2 89xx + daisy MIUI | EOL |
| DerpFest | 11 Alpha（官方 10） | 2020-12-08 | 否 | 3.18 | 同上 CAF 方案 | EOL |
| ArrowOS 11.0 | 11 | 2021 年春 | 否 | 3.18 | CAF LA.UM.8.6.r1 89xx | 稳定 EOL，enforcing |
| Havoc-OS 4.5 | 11 | 2021-05-21 | 否 | 3.18 | OOS 9.0.6 | EOL |
| dotOS 5.1.3 | 11 | 2021-08 | 否 | 3.18 | OOS 9.0.6 | EOL，偶发冻屏 |
| MSM Xtended XR Final | 11 | 2021-10-08 | 否 | 3.18 系 | OOS 9.0.6 | EOL |
| OctaviOS 2.8 | 11 | 2021-08-16 | 否 | 3.18 | OOS 9.0.6 | EOL |
| PixelPlusUI 3.5 | 11 | 2021-05-16 | 否 | 3.18 | OOS 9.0.6 | EOL |
| POSP 4.2.3 非官方 | 11 | 2021-09-11 | 否 | 3.18（Dragon） | OOS 9.0.6 | EOL |
| AICP 16.1 非官方 | 11 | 2021-09-13 | 否 | 3.18 | OOS 9.0.6 | EOL（官方止于 A9） |
| NitrogenOS | 11 测试包 | 2020-10-01 | 否 | 3.18 | OOS 9.0.6 | permissive，EOL |
| Resurrection Remix 8.7.3 | 10 | 2022-05-14 | 否 | 3.18 | OOS 9.0.6 | EOL，从未上 A11 |
| Paranoid Android Quartz 5 | 10 | 2020-07-20 | 否 | 3.18 | OOS 9.0.6 | EOL |
| Bootleggers 5.1 | 10 | 2021-05-09 | 否 | 3.18 | OOS 9.0.6 | EOL |
| AncientOS v3.5 | 10 | 2020-04-17 | 否 | 3.18 | OOS 9.0.6 | EOL |
| /e/OS v2.2-r | 11 | 2024-07 | 否（legacy） | 3.18 | LOS 18.1 系 | EOL |
| DivestOS 18.1 | 11 | 2024-11-13（12 月 ASB 候选 2024-12-15） | 否（2024-12 终止） | 3.18+400 补丁 | LOS blobs 再删减 | EOL，enforcing |
| GSI Duet（XperiaUI/HyperOS） | 13 GSI | 2026-12 alpha | 实验 | 4.4.302 | LOS 18.1 SDK30 vendor 改 | 演示级 |
| AwakenOS / Elixir / StagOS / SparkOS / PixelOS / VoltageOS / iodéOS / CalyxOS / GrapheneOS / Syberia / Corvus / Fluid / CherishOS | — | — | — | — | — | **无 OP3/3T 构建** |

## 3. 重点项目详情

### 3.1 LineageOS 22.2 / Android 15（2026-11-30）——唯一高版本正道

- 帖子：https://xdaforums.com/t/rom-unofficial-15-lineageos-22-2-for-oneplus-3-3t.4810786/post-90841839 ，作者 dk5av，构建 `lineage-22.2-20261130-UNOFFICIAL-oneplus3.zip` + `oneplus3-recovery.img`；要求 Lineage recovery、**明确警告不要用 TWRP**（会 bootloop），format data/system 后 sideload。
- 内核血统：dianlujitao 原始 4.4 移植 → tangalbert919 rebase 到 CAF 4.4（其 README 自述早期 USB 与整个 power stack 坏、难点是 QPNP SMB 充电驱动无法从 OP5 的 SMB2 抄）→ arvedviehweger 继续 → dk5av 出包。OP 自述 Dash Charging 已工作，说明电源栈后来已修。4.4 能上 A12+ 推断依赖 LOS 为 4.4 做的 eBPF backport（msm8998 同款），具体 CONFIG_BPF。
- 源码三仓（2026-12-17 实查分支与末提交）：
- device：https://github.com/arvedviehweger/android_device_oneplus_oneplus3 分支 `lineage-22.2`，末提交 2026-11-13；另有 `lineage-18.1-4.4` 分支。
- kernel：https://github.com/arvedviehweger/android_kernel_oneplus_msm8996 分支 `op3-22.2`，末提交 2026-11-29；默认分支 `staging/lineage-19.1-4.4`，另有 staging 4.9 与 lineage-20 分支（说明 4.9/20 曾尝试，未出包）。
- vendor：https://github.com/arvedviehweger/proprietary_vendor_oneplus 分支 `lineage-22.2`，末提交 2026-10-16（含从 OnePlus 5 借 CACertService，说明 blob 是拼凑续命）；blob 具体来源帖中未说明，推测 TheMuppets 系 fork。
- 另一条在研线：https://github.com/keyvannn/android_kernel_oneplus_msm8996 分支 `lineage-24.0`，末提交 2026-12-02（修 USB OTG host 检测 + 启用 exFAT/NTFS），作者在 22.2 帖内提议以此做 Android 17/LOS 24。无 ROM 包。
- 功能：WiFi、RIL 通话+数据、蓝牙、NFC、相机、音频、GPS、指纹、传感器、三段开关、Dash 快充、双击唤醒、microG 均宣称可用；用户 deadshadow 实装 NikGapps basic 称一切正常、安全补丁最新；用户 Shaham.744 报 **hotspot 不工作**。SELinux、加密、VoLTE、OTA、待机/发热/重启：帖中无数据。
- BoardConfig 原文实查（lineage-22.2 分支，2026-12-17 抓取）：
- `BOARD_KERNEL_BASE=0x80000000`、`BOARD_KERNEL_PAGESIZE=4096`、`BOARD_KERNEL_TAGS_OFFSET=0x02000000`、`BOARD_RAMDISK_OFFSET=0x02200000`、`BOARD_KERNEL_IMAGE_NAME=Image.gz-dtb`——与 RESEARCH.md 暂借的 marlin 值完全一致，mkbootimg 参数 TODO 可关闭。
- 分区：boot 67108864（64MiB）、recovery 64MiB、cache 256MiB、system 3154116608（约 2.94GiB）、userdata 57436708864（64GB 版）、flash block 262144。
- cmdline：`androidboot.hardware=qcom user_debug=31 msm_rtb.filter=0x237 ehci-hcd.park=3 lpm_levels.sleep_disabled=1 cma=32M@0-0xffffffff loop.max_part=7 androidboot.boot_devices=soc/624000.ufshc`。
- `PRODUCT_FULL_TREBLE_OVERRIDE=true`、`BOARD_VNDK_VERSION=current`、`PRODUCT_VENDOR_MOVE_ENABLED=true`、`AB_OTA_UPDATER=false`、`BOARD_AVB_ENABLE=false`——即 Treble 化靠 vendor move 把 blob 搬进 vendor 目录布局，仍是单槽、无 super、无 AVB。
- 内核配置：`vendor/xiaomi/mi8996_defconfig + vendor/oneplus/oneplus3.config`——直接借小米 msm8996 defconfig，与主线侧同 SoC 互借结论一致。
- 相机 32 位 only（`BOARD_QTI_CAMERA_32BIT_ONLY=true`）、NQ NFC、QCA BT Rome、HWC2/gralloc1/ION 老图形栈。
- fstab 原文实查：system ext4 first_stage_mount；userdata ext4 `fileencryption=ice,quota`（声明 FBE，但实际是否启用，与历史 FDE 路线不同，见 §5.3）；modem 分区挂 `/vendor/firmware_mnt`（vfat）、bluetooth 挂 `/vendor/bt_firmware`、dsp 挂 `/vendor/dsp`、persist 挂 `/mnt/vendor/persist`；zram 512MiB。
- manifest 原文实查：target-level 5，HIDL HAL 为 audio 6.0、soundtrigger 2.1、media.omx 1.0、graphics allocator 2.0/mapper 2.0/composer 2.1、vendor.display.config 1.1 等——新 framework 继续调用旧 HIDL HAL 靠兼容层，proprietary-files.txt 共 969 行，含大量 `DISABLE_DEPS` 标记（blob 依赖靠禁用检查硬撑）。

### 3.2 LineageOS 19.1 / Android 12（2022）——3.18 硬 boot 的反例

开发者 andr01dfr3ak，构建 2022-03-22，内核 3.18.124，下载 https://androidfilehost.com/?fid=2981970449027578460 。不工作：无 SIM、无蓝牙、相机崩、视频播放、麦克风存疑、大部分 GApps 12；可用：显示、触摸、声音、WiFi、Magisk。作者自评不稳定、非日用。证明 eBPF 缺失不挡 boot，挡的是网络过滤与 HAL 时序。帖子：https://xdaforums.com/t/rom-12-0-unofficial-lineageos-19-1-for-oneplus-3-3t.4444013/

### 3.3 A11 续命线（仍维护的唯二）

- **hardened LineageOS 18.1**（MSe1969）：microG、签名构建、ASB 回补（2024-03 起回补 A12 补丁）、Mulch WebView、GrapheneOS 式 secure app spawning；2025-05、2025-12-21 构建有用户实测记录，XDA 帖 2026 年仍活跃。源码在 Codeberg lin18-microG。帖子：https://xdaforums.com/t/rom-unofficial-11-0-microg-signed-hardened-lineageos-18-1-oneplus-3-3t.4347693/post-89550305
- **LineageOS for microG vanilla 18.1**：2026 年月度构建名单仍含 oneplus3（docker-lineage-cicd 构建记录实查）。https://github.com/lineageos4microg/docker-lineage-cicd/issues/873
- 两者都是 3.18 内核 + A11，对 Ubuntu 的价值仅是「补丁最新下游树」的硬件行为对照，不提供新驱动。

### 3.4 主流 A11 ROM 群（2021 年集体停更）

共同点：3.18 内核、OOS 9.0.6 firmware 打底、SELinux 多为 enforcing。Gaurav24 一人维护 ArrowOS/DerpFest/PixelExperience 的 device 树，blob 方案最清晰：ADSP/媒体/CNE/WFD/Radio-IMS/传感器/充电/DRM/Gatekeeper/Keystore/蓝牙/GPS/图形 blob 取自 CAF LA.UM.8.6.2.r1-06600-89xx.0，部分图形 blob 取自小米 daisy MIUI 包——核对 blob 出处时 Evolution X/DerpFest changelog 是现成清单。

- crDroid 7.19（2022-06-18，hhrokarvi）：官方线最后构建，加密/microG 可用；个别用户 LTE 只连 Edge，疑固件需重刷 9.0.6。https://crdroid.net/oneplus3/7
- PixelExperience（2021-09-21，Gaurav24）：早期加密不工作、待机不深睡（每小时掉电 7.5% 个例）、OTA 可用。
- ArrowOS 11.0（2021 年春，Gaurav24）：enforcing、加密可用、切 NQ NFC 栈；回复有 sensor_SMD wakelock 不深睡、电池容量误报 3000mAh（3T 应 3400）等记录——**wakelock 不深睡是 A11 ROM 通病，对 Ubuntu 待机功耗是旁证：传感器 SMD 唤醒源要留意**。
- Evolution X 5.7 非官方 / DerpFest 11 Alpha / Havoc 4.5 / dotOS 5.1.3 / Xtended XR Final / OctaviOS 2.8 / PixelPlusUI 3.5 / POSP 4.2.3 / AICP 16.1 非官方：均 2021 年停，细节见总表；dotOS 维护者明说 A12 不会来，Xtended 明示 Final A11。
- NitrogenOS：A11 测试包，SELinux permissive（作者明示）。
- Resurrection Remix 8.7.3（2022-05-14）：A10 封顶，从未上 A11；Paranoid Android Quartz 5（A10，加密下相机/手电有问题）。

### 3.5 隐私 ROM

- /e/OS：官方曾含 oneplus3，R 线 v2.2（2024-07）为末版，2024-09 列 legacy；社区重编 e-2.3-r-LEGACY（2025-01，非更新）。https://community.e.foundation/t/legacy-builds-collection-for-legacy-devices/65181?u=urs_lesse
- DivestOS 18.1：本线维护最久，2024-11-13 构建、12 月 ASB 候选 2024-12-15，2024-12-17/18 宣布终止；内核 400+ CVE 回补；bootloader 无法 relock（只认 test-keys）。https://xdaforums.com/t/4285915/
- iodéOS / CalyxOS / GrapheneOS：无 OP3/3T 构建。

## 4. GSI / Treble 线

### 4.1 Treblize：vendor 复用未用分区，不动 userdata

simonsmh 的 OP3Treble：定制 TWRP 跑 `treblize`，本质 `sgdisk --typecode=5:8300 /dev/block/sdf` + `--change-name=5:vendor`，把 UFS sdf LUN 第 5 分区（原厂无名、从不被任何 ROM 触碰）改名为 vendor，不动分区边界、不缩 userdata。流程定式：twrp-op3treble-3.3.1-1 → treblize → LOS 16 Treble 填充 /vendor（须 OOS 9.0.4/9.0.6 打底）→ wipe 除 vendor 外分区 → GSI 刷 system。Droidian/Ubuntu Touch Halium-9 同此定式。风险：phh wiki 警告部分用户 treblize 后 storage broken。sdf5 确切大小。
来源：https://github-wiki-see.page/m/phhusson/treble_experimentations/wiki/OnePlus-3-and-3T 、https://xdaforums.com/t/treble-unofficial-lineageos-16-0-treble-for-oneplus-3-3t.3830455/page-4

### 4.2 格式与加密

- A-only → 2019-08-26 起 system-as-root（标「A/B」只是镜像格式，**不是双槽**；2026 Duet 帖明示无 slot switch、无 super、无 fastbootd）。**动态分区/super：无任何 OP3 实现**。
- 加密：历史路线 FDE（forceencrypt + dm-crypt footer），有专门去加密帖；FBE 在 A11 及以前无实现证据，LOS 22.2 fstab 声明 `fileencryption=ice` 但是否真启用。Duet 成品未加密。
- GSI 实测（phh wiki，LOS16 vendor）：相机（需 linkerfix shim）、扬声器/麦、蓝牙、WiFi、SIM/数据/语音、指纹、NFC、离线充电 Working；VoLTE 未测；**SELinux 多数 permissive**。Android 11 Pixel GSI 流畅但偶发重启。AndyYan LOS GSI 的 OP3 实测记录。大镜像 GSI 因 system 分区太小刷不进——9GiB 重分区的直接动因。

### 4.3 2026 Duet：9GiB 重分区 + A13 OEM GSI（alpha）

XperiaUI 13（NipponGSI）与 HyperOS 1（MysticGSI）双 GSI 到桌面。布局 System 9216MiB / Vendor 3008MiB / Boot 64MiB；PC Python 工具改两张 GPT（sda16=System、sde20=Vendor）、ext4 收缩、双 GPT 回读验证、备份可回滚；内核 4.4.302（取自 LOS 22.2）、vendor 为 LOS 18.1 SDK30 改 DFE 版、permissive、未加密、Magisk 31。已知坏：**蜂窝无服务**、相机缺 lib；扬声器需补 `/vendor/firmware/tfa98xx.cnt`（4994 字节）才注册声卡。帖子：https://xdaforums.com/t/oneplus-3t-gsi-android-13-3t-duet-xperiaui-hyperos-1-9-gib-treble-guide-128-gb-alpha.4812593/#post-90857595

## 5. 内核与 vendor 适配技术

### 5.1 三条绕墙路线

1. **3.18 硬 boot**：LOS 19.1 证明能开机但功能残缺（§3.2）。
2. **4.4 内核移植**：唯一正道，已跑通 A15（§3.1）。血统与难点（SMB 充电、USB、power stack）在 tangalbert919 仓 README 有记录：https://github.com/tangalbert919/android_kernel_oneplus_msm8996
3. **GSI + 旧 vendor 拼凑**：Duet A13，蜂窝/相机先死，演示级（§4.3）。

3.18 时代 backport 有据部分：f2fs（合并 f2fs-stable for 3.18）、WireGuard（Sultan 内核内置）、USB gadget configfs（`androidboot.usbconfigfs=true`）、CAF tag 上游化。cgroup v2、overlayfs、memfd、exFAT、ashmem/binder 更新在 OP3 3.18 上的具体记录——对 Ubuntu 无影响，主线 6.12 全有。keyvannn 的 4.4 fork 2026-12 已启用 exFAT/NTFS 并修 USB OTG host 检测，说明 4.4 线仍在补 USB/存储。

### 5.2 vendor/HAL 兼容手法

- **linkerfix/shim**：OP3Treble 有 linkerfix 仓，相机靠 shim 加载；phh 给出等价做法 `patchelf --add-needed libcamera_shim.so /vendor/lib/hw/camera.msm8996.so`，根因是 VNDK linker namespace 拒绝旧 vendor 库。
- **HAL 版本**（init 日志实测，LOS16 期）：audio@2.0、fingerprint@2.1、bluetooth@1.0、camera.provider@2.4、power@1.0-qti、sensors@1.0、gnss@1.0、gralloc@2.0、light@2.0；LOS 22.2 manifest 已升到 audio 6.0 等（§3.1），靠旧 HIDL + framework 兼容层 + `DISABLE_DEPS` 硬撑。binder 64 位（`TARGET_USES_64_BIT_BINDER=true`，msm8996 通用配置）；HIDL→AIDL 桥的 OP3 专项实现。
- **SELinux**：官方 LOS 18.1/Arrow/DivestOS enforcing；GSI/Duet permissive；NitrogenOS permissive；LOS 22.2。
- **各硬件靠什么撑**：相机=shim+旧 provider（A13 GSI 已坏）；指纹/传感器/音频/GPU/modem/WiFi/蓝牙在 LOS 22.2 自述全好，在 GSI 路线蜂窝先死；音频另有 tfa98xx.cnt 缺失坑；ArrowOS 记录过切 AOSP 蓝牙栈修 BT、Dirac 音频、vndk-sp partial Treble。

### 5.3 分区与 boot 参数（实测数字汇总）

- boot sde18=64MiB、recovery sde21=64MiB、system sde20≈2.94GiB（BoardConfig 3154116608）、cache 256MiB、userdata sda15（64GB 版约 54.9GB）；sdf5 未用分区可复用；128GB 版已有改 GPT 到 System 9GiB+Vendor 3GiB 的工具与回滚流程。
- boot 参数：base 0x80000000、pagesize 4096、tags offset 0x02000000、ramdisk offset 0x02200000（BoardConfig 原文，§3.1）；原厂 cmdline 含 `lpm_levels.sleep_disabled=1`（下游默认禁深度睡眠——与主线 cpuidle 功耗问题互为旁证）。

## 6. 对 Ubuntu 项目的净影响

### 6.1 改变/关闭草稿 TODO 的

1. **mkbootimg 参数已核实**：base/pagesize/tags/ramdisk offset 与 RESEARCH.md 暂借 marlin 值一致，boot 分区 64MiB 确认。决策点 5、10 的参数部分可关闭（initramfs 上限仍按 64MiB 减 lk2nd 512KiB 与 kernel 计算）。
2. **sdf5 未用分区可复用**：Treblize 证明改名复用安全（有 storage broken 个例，需备份 GPT）。可作 rootfs 种子/固件暂存/救援系统候选，不必先动 userdata。是否采用见决策问题。
3. **GPT 大改有实机先例**：Duet 的双 GPT 写入+回读+serial 绑定+拒绝加密 footer 的校验方法可直接借鉴到刷机脚本的安全检查。

### 6.2 只是旁证的

- 4.4 内核移植证明下游驱动栈（SMB 充电、USB、power）在新内核上可修通，但与主线 6.12 是两条独立路线，补丁不可直接搬；其价值是硬件行为对照（如充电/USB 坑位清单）。
- A11 ROM 的 sensor_SMD wakelock 不深睡、原厂 cmdline `lpm_levels.sleep_disabled=1`，旁证待机功耗是这台机器的固有难点，主线 cpuidle 修复分支的选择正确。
- LOS 22.2 自述 RIL/通话/数据可用，证明 modem 硬件与固件在新系统可工作，但走的是 Android RIL blob，不证明主线 QRTR/QMI 数据面可用（REPO-INVENTORY 结论不变）。
- 固件提取清单与既有结论一致：NON-HLOS.bin 内 image/ 取 adsp/modem/slpi/venus 分段 pil-squasher 合成、a530_zap（3 用 zap、3T 用 zap-pro，别混）、bdwlan30.bin 生成 board-2.bin、tfa98xx.cnt 音频固件。无新增可提取件。

### 6.3 明确借不了的

- **bionic HAL blob 不能进 glibc Ubuntu**：camera.msm8996.so、RIL、GPU 用户态、sensors.qti 等只能靠 Halium/libhybris 容器，与纯主线无头目标冲突；HAL 清单仅作硬件型号索引。
- 闭源驱动代码依然不存在：Dash 充电握手、相机 ISP、modem 内部逻辑无源码；thermal-engine.conf 等 Android 配置数值，不照搬。
- LOS 22.2 的「全好」清单独立实测样本少（1 例正面 + 1 例热点坏），SELinux/加密/待机无数据，不作驱动依据。

## 7. 给四方的决策问题（8 条）

1. sdf5 未用分区是否纳入布局设计（救援/固件暂存），还是保持只动 boot+userdata 的最小改动？
2. mkbootimg 参数已核实，是否同意关闭 RESEARCH 决策点 5 并把参数钉进 build.env？
3. 是否需要把 LOS 22.2 的 4.4 内核仓列为硬件行为对照源（充电/USB/power 坑位），还是只看主线/arttttt？
4. hardened LOS 18.1 / LOS4microG 仍在出包，刷机前是否先用它做整机硬件健康基线测试（电池、UFS、WiFi）再刷 Ubuntu？
5. Duet 的 GPT 校验方法（双 GPT 回读、serial 绑定、拒加密 footer）是否移植进刷机脚本？
6. LOS 22.2 证明 modem 在 Android 栈可用，是否因此提高主线蜂窝数据的优先级，还是维持 WiFi/USB 主链路？
7. 若 LOS 22.2 持续更新，是否保留「Android 15 当服务器底座 + Termux/proot」作为 Ubuntu 主线失败时的 fallback？
8. keyvannn 的 lineage-24.0 内核线（A17 目标）是否值得跟踪，还是与本项目无关不跟？

## 8. 来源 URL 列表

- LOS 22.2 帖：https://xdaforums.com/t/rom-unofficial-15-lineageos-22-2-for-oneplus-3-3t.4810786/post-90841839
- LOS 22.2 源码：https://github.com/arvedviehweger/android_device_oneplus_oneplus3 、https://github.com/arvedviehweger/android_kernel_oneplus_msm8996 、https://github.com/arvedviehweger/proprietary_vendor_oneplus
- keyvannn 内核：https://github.com/keyvannn/android_kernel_oneplus_msm8996
- tangalbert919 4.4 移植：https://github.com/tangalbert919/android_kernel_oneplus_msm8996
- LOS 19.1 帖：https://xdaforums.com/t/rom-12-0-unofficial-lineageos-19-1-for-oneplus-3-3t.4444013/
- 官方放弃原因：https://lineageos.org/Changelog-26/ 、https://lineageos.org/Changelog-27/
- hardened LOS 18.1：https://xdaforums.com/t/rom-unofficial-11-0-microg-signed-hardened-lineageos-18-1-oneplus-3-3t.4347693/post-89550305 、https://codeberg.org/lin18-microG/local_manifests/src/branch/lineage-18.1/README.md
- LOS4microG 构建记录：https://github.com/lineageos4microg/docker-lineage-cicd/issues/873
- crDroid：https://crdroid.net/oneplus3/7 、https://xdaforums.com/t/eol-rom-11-0-official-crdroid-android-v7-19-oneplus3.4238839/post-89650036
- PixelExperience：https://xdaforums.com/t/closed-rom-11-0-oneplus-3-3t-pixel-experience-plus-edition-21-09-2021.4196403/page-17
- Evolution X：https://xdaforums.com/t/rom-official-10-0-evolution-x-4-6-oneplus3-08-15-2020-ota.3942385/ 、https://xdaforums.com/t/evolution-x-5-7-for-the-oneplus3-3t-unofficial-16-05-2021.4277735/
- DerpFest：https://xdaforums.com/t/rom-official-10-0-derpfest-for-oneplus-3-3t-vanilla-gapps-2020-10-08.4053409/page-6
- ArrowOS：https://xdaforums.com/t/closed-rom-official-android-11-0-arrowos-11-0-for-oneplus3-3t-weekly.4172699/
- Xtended：https://xdaforums.com/t/stable-project-xtended-xr-vx-r-final-a11-r-android-11-october-8th-2021.3693585/page-175
- dotOS：https://xdaforums.com/t/closed-rom-11-0-official-dotos-v5-1-1-oneplus3-3t-15th-june-2021.4232593/
- OctaviOS：https://xdaforums.com/t/rom-octavios-2-8-official-11-0-16-aug-2021.4205407/
- PixelPlusUI：https://xdaforums.com/t/pixelplusui-official-android-11-for-oneplus-3-3t-3-5-jasper-16-05-2021.4235309/
- POSP：https://xdaforums.com/t/posp-v4-2-3-android-11-oneplus-3-3t-un-official-build-11-09-2021.4282345/
- AICP：https://xdaforums.com/t/pre-official-aicp-14-0-9-0-oneplus3-3t.3899005/ 、https://sourceforge.net/projects/aicp-r16-1-fy/
- Resurrection Remix：https://xdaforums.com/t/closed-10-0-official-resurrection-remix-v8-7-2-oneplus-3-3t-28-08-2021.4146273/
- NitrogenOS：https://xdaforums.com/t/rom-10-0-0-nitrogen-os-beta.3737654/
- Paranoid Android：https://xdaforums.com/t/paranoid-android-quartz-5-oneplus-3-t.4083489/
- Bootleggers：https://xdaforums.com/t/bootleggers-rom-oneplus-3-3t-android-10-28-04-2020-unofficial-build-5-1.4090569/
- /e/OS legacy：https://community.e.foundation/t/legacy-builds-collection-for-legacy-devices/65181?u=urs_lesse
- DivestOS：https://xdaforums.com/t/4285915/ 、https://divestos-archive.codeberg.page/page/news.html#end
- ROM 索引帖：https://xdaforums.com/t/index-oneplus-3-3t-roms-kernels-gapps-recovery-mods-2021-05-27.3688139/page-5
- Treble wiki：https://github-wiki-see.page/m/phhusson/treble_experimentations/wiki/OnePlus-3-and-3T
- LOS 16 Treble 帖：https://xdaforums.com/t/treble-unofficial-lineageos-16-0-treble-for-oneplus-3-3t.3830455/page-4
- Henk's TWRP：https://xdaforums.com/t/recovery-henks-twrp-recovery.4000479/
- GSI Duet：https://xdaforums.com/t/oneplus-3t-gsi-android-13-3t-duet-xperiaui-hyperos-1-9-gib-treble-guide-128-gb-alpha.4812593/#post-90857595
- linkerfix/shim：https://github.com/phhusson/treble_experimentations/issues/165
- 去加密帖：https://xdaforums.com/t/disable-dm-verity-force-encryption-oneplus-3t-3-for-oreo-oxygen-os.3688748/page-34
- 聚合站（官方线口径）：https://thecustomrom.com/devices/oneplus/oneplus3
