# OnePlus 3/3T 全相关仓库盘点 + 高通闭源驱动矩阵

> 调研日期 2026-12-17。目标：无头 Ubuntu Server（主线内核 + Ubuntu 24.04 arm64 rootfs + systemd + SSH + Docker + Tailscale，不要桌面/相机/通话）。
> 用户原话：「高通闭源驱动肯定是过不了的，所以说 1+3、1+3T 所有的相关仓库都要进行参考，以及各种第三方 ROM 的库也要进行参考」「还有高通的各种库也要进行去参考」「特别是官方开源的码源，我记得 1+3、1+3T 应该是已经开源了」。
> 配套文件：RESEARCH.md（方案简报）。标注「未核实」= 本轮没拿到证据，不作结论。

## 0. 结论先行

1. **用户记得对：官方确实开源了，且不止内核**——OnePlusOSS 有内核仓 + CAF 式 manifest/vendor 骨架仓；最终版 OxygenOS 9.0.6 的内核源码官方放出来了（2019-11-28 同步）。但边界从第一天就划死：OxygenOS 本体、OP 专有 device tree、相机算法、modem/GPU/DSP 固件与 HAL 源码始终闭源，闭源库靠 `pull_library.sh` 从真机抽。
2. **闭源墙的主体不是驱动，是固件文件**：WiFi/蓝牙/触摸/UFS/电量计/功放/充电在主线都有开源驱动；墙是 6 个设备签名 remoteproc 固件（`qcom/msm8996/oneplus3t/{a530_zap,adsp,mba,modem,slpi,venus}.mbn`，不在 linux-firmware，APQ8096 参考板版不能替代）+ WiFi 定制 board-2.bin。靠提取固件文件就能过，内核 `request_firmware` 加载。
3. **注定没有的**：指纹（TEE trustlet）、相机（HAL+算法闭源）、硬件密钥库（keymaster/gatekeeper）、Dash 快充专有逻辑。无头服务器全部无所谓。
4. **降级可用、需实测的**：蜂窝数据（主线 msm8996 至多 Partial，IPA 未进主线，OP3T 无实测记录，**不要依赖蜂窝做主链路**）、传感器（SLPI+sns-reg+2025 IIO 补丁，合入状态未核实）、音频（驱动在、UCM/ACDB 缺）、thermal（tsens 在、LMH/current-limit 主线空白，长期插电必须实测散热保护）、suspend/watchdog（状态未核实，服务器直接禁用 suspend）。
5. **Halium 不走**：Droidian（Android 9 底包）/UBports（7.1）买到的是 GPU 合成/相机/音频 HAL/RIL，无头用不上；代价是锁死老底包 + 3.18 下游内核 + Android 容器维护链。
6. **rootfs 高通用户态只装一组**：`linux-firmware` + `qrtr-tools`/`libqrtr1`/`rmtfs`/`tqftpserv`/`protection-domain-mapper`（后四者 noble 有现成包、按需 enable）；ModemManager 只在试蜂窝时装；其余 DSP/传感器/音频/GPU 用户态默认不装。设备固件 .mbn 自备文件，apt 里没有。

---

## 1. 官方开源（OnePlusOSS + 高通 CAF/QLI）

### 1.1 OnePlusOSS 组织 OP3/3T 相关仓全集（组织共 164 仓）

| 仓 | URL | 分支/版本 | 最后更新 | 包含 | 不包含 |
|---|---|---|---|---|---|
| android_kernel_oneplus_msm8996 | https://github.com/OnePlusOSS/android_kernel_oneplus_msm8996 | 见 1.2 分支表，默认 oneplus3/6.0.1 | 2020-01-31（P 分支末提交） | 完整 3.18 内核源码、DTS（15801/15811）、defconfig、OP 专有驱动（Dash 内核侧/FPC/触摸/TFA 等） | vendor HAL、固件、OOS 应用；个别二进制模块 |
| android（manifest，已 archived） | https://github.com/OnePlusOSS/android | oneplus3/6.0.1、QC8996_N、QC8996_N_7.1、QC8996_O_8.0（无 P 分支） | 2017-10-30 | repo manifest + README + pull_library.sh，CAF 式可编译社区版骨架 | 闭源库靠 pull_library.sh 从真机拉；OxygenOS 本体不在内 |
| android_vendor_oneplus_oneplus3 | https://github.com/OnePlusOSS/android_vendor_oneplus_oneplus3 | oneplus3/6.0.1 | 2016-09-21 | vendor makefile + 预编译 jar、Dash 二进制 | 源码——是 blob 仓 |
| android_vendor_oneplus_oneplus3T | https://github.com/OnePlusOSS/android_vendor_oneplus_oneplus3T | oneplus3T/6.0.1 | 仓活动 2022-04-18 | 同上 3T 版 | 同上 |
| android_vendor_oneplus_8996N | https://github.com/OnePlusOSS/android_vendor_oneplus_8996N | oneplus/QC8996_N | 2017-02-09 | Nougat vendor makefile + 相机等二进制 | 相机算法源码 |
| android_vendor_oneplus_8996O | https://github.com/OnePlusOSS/android_vendor_oneplus_8996O | oneplus/QC8996_O_8.0 | 2017-11-19 | Oreo vendor 骨架 | 同上 |
| android_vendor_qcom_thulium | https://github.com/OnePlusOSS/android_vendor_qcom_thulium | oneplus3/6.0.1 | 仓活动 2025-06-30 | 高通 thulium（msm8996 代号）vendor 骨架 | 高通闭源 HAL 源码 |
| android_device_qcom_common | https://github.com/OnePlusOSS/android_device_qcom_common | oneplus3/6.0.1 | 2016-06-14 | CAF device/qcom/common | **没有 android_device_oneplus_oneplus3——OP 专有 device tree 官方从未开源**（LOS 的 device 树是社区自写） |
| android_device_qcom_sepolicy 等 sepolicy 仓 | https://github.com/OnePlusOSS/android_device_qcom_sepolicy | oneplus3/6.0.1、QC8996_N_7.1 | 2016–2018 | SELinux policy | — |
| android_vendor_qcom_opensource_*（bluetooth/location/fm/wlan_qcacld-2.0） | https://github.com/OnePlusOSS/android_vendor_qcom-opensource_wlan_qcacld-2.0 | QC8996_N / QC8996_O_8.0 | 2017–2020 | 高通开源件：qcacld-2.0 WiFi 驱动源码等 | 闭源 HAL 本体 |

### 1.2 官方内核仓分支 ↔ OxygenOS 对应（末提交信息实查）

| 分支 | 对应版本 | 末提交 |
|---|---|---|
| oneplus3/6.0.1 | OOS 3.2.8 | 2016-11-29 |
| oneplus3T/6.0.1 | 3T 首发期 | 2016-12-22 |
| oneplus/QC8996_N | OOS 4.0.3（Android 7.0） | 2017-02-09 |
| oneplus/QC8996_N_7.1 | OOS 4.5.0（Android 7.1） | 2017-09-25 |
| oneplus/QC8996_O_8.0.0 | OOS 5.0.8（Android 8.0，逐版同步） | 2019-03-19 |
| oneplus/QC8996_P_9.0 | **OOS 9.0→9.0.4→9.0.6 逐版同步，9.0.6 同步提交 2019-11-28**，后加 2020-01-31 安全补丁 | 2020-01-31 |

- 不存在 QC8996_O_8.1 分支——官方从未上 8.1。
- 9.0.6 于 2019-11-20 推送、源码 11-28 同步，晚约 8 天；GPL 合规总体成立但有延迟前科（Nougat 期被 XDA 指违反 GPLv2 及时性；Oreo 分支初期被 issue #39 指「只有 CAF 源码、没有 OP 专有部分」，后续补齐）。
- Dash 是边界样本：官方原话——内核部分（如 GPIO）开源，OnePlus 专有部分二进制发布。相机同理，只放 camera binary，算法源码未开。
- manifest/vendor 骨架只维护到 Oreo（2017-10），Pie 期只剩内核仓同步。

### 1.3 高通官方开源

- **CAF（CodeLinaro）**：msm8996 走 msm-3.18 线（https://git.codelinaro.org/clo/la/kernel/msm-3.18 ），tag 形如 LA.UM.5.5.r1-*-8x96.0（7.1）、LA.UM.6.5.r1-*-8x96.0（Oreo）、LA.UM.7.5 系（Pie）。**msm-4.4 与 8996 基本无关**（那是 SD835 起的线），8996 官方终身 3.18；CAF 8996 线已停更/归档，末 tag 未核实。
- **Qualcomm Linux（QLI）**：https://github.com/qualcomm-linux/kernel （2025-03 建仓，面向 RB1/RB3 Gen2/RB8 等新 SoC），无 8996 专属线；8996 在主线靠社区 + 高通 OSS 员工补丁维护（如 2026-10 MSM8996/98 clk 稳定性系列），进 kernel.org 主线。意义：主线 msm8996-oneplus3t.dts 是活的、上游在修。

### 1.4 官方源码值得对照借用的文件

主线已有 msm8996-oneplus-common.dtsi + oneplus3/3t.dts（2022-10 上游化，开发时借助下游 DTS）。3.18→6.12 跨度过大，驱动**没有一个能整文件搬**，价值在参数/时序权威参考 + DTS 对照；可直接复用的是 DTS 数值。

| 文件（官方仓 P 分支） | 用途 |
|---|---|
| arch/arm64/boot/dts/15801_PVT/、15811_PVT/（15801=OP3、15811=OP3T）msm8996-mtp.dtsi 等 | 原厂板级 DTS 全集：GPIO/pinctrl、regulator、thermal、充电/电池参数，与主线 common.dtsi 对照查漏（主线是精简重写，thermal/充电细节大概率不如原厂全） |
| dsi-panel-samsung_s6e3fa3_1080p_cmd.dtsi、dsi-panel-samsung_s6e3fa5_1080p_cmd.dtsi | 两块面板原厂时序/初始化命令/供电——无头虽不用桌面，核对面板供电关断的唯一权威来源 |
| arch/arm64/configs/msm_defconfig、msm-perf_defconfig（**没有 oneplus3_defconfig**） | 查原厂驱动开关（CONFIG_QPNP_SMBCHARGER、CONFIG_FG_BQ27541、CONFIG_ONEPLUS_FASTCHG 等），diff 主线列「主线缺的驱动清单」 |
| drivers/power/oneplus_fastcg.c | Dash 内核侧源码有；专有部分在二进制，纯内核侧能否完成 20W 握手未核实 |
| drivers/power/qpnp-smbcharger.c + batterydata | SMBCHG 与电池数据表；限流/温控曲线对照主线充电驱动 |
| drivers/input/misc/fpc1020_tee.c | 指纹源码有但走 TEE；无头用不上，仅参考 GPIO/电源时序 |
| drivers/input/touchscreen/synaptics_driver_s3320.c | 触摸原厂驱动；主线已有 RMI4，原厂价值在手势/固件逻辑 |
| sound/soc/codecs/tfa9890/tfa98xx.c | TFA9890 原厂驱动；主线已有 tfa989x，对照 DSP 初始化/校准 |
| drivers/input/misc/tri_state_key.c | 三段式开关，主线无对应；无头可当物理开关输入，移植量小 |

**与 LOS 血缘**：LineageOS/android_kernel_oneplus_msm8996 就是在官方仓上长出来的（合官方同步提交 + CAF tag + 3.18.y stable；官方停更后社区续命，blob 更新到 OOS 9.0.6）。查原厂行为以官方仓为准，查社区修过什么坑看 LOS。

**许可合规**：官方内核 GPLv2（DTS 头 GPL-2.0-only）。移植/引用到公开仓：保留版权头与 SPDX、提交信息标注来源仓+分支+原提交、整文件引入保持 GPLv2 并注明修改；只借数值参数的在注释注明出处。vendor 二进制 blob 与 .mbn 固件不在 GPL 覆盖内，不要整包搬进公开仓。


---

## 2. 仓库盘点

### 2.1 主线 / pmOS / lk2nd 线

背景变化：postmarketOS 已改名/迁移为 **Nura**（pkgs.nura.eco、wiki.nura.eco），OP3T 在当前 wiki 类别为 **archived**（不再维护）；wiki 功能矩阵原文 Y/P/N 未取得（Anubis 拦截/镜像索引），子系统状态由 DTS/驱动/实测证据推断。

| 名称 | URL | 状态 | 能借什么 |
|---|---|---|---|
| msm8996-mainline/linux | https://gitlab.com/msm8996-mainline/linux.git | close-to-mainline staging fork，WIP；间接证据仍活跃（2026-10-29 LKML 补丁以其 v6.19.5 在 OP3T 测试 https://lists.openwall.net/linux-kernel/2026/10/29/2278 ）；维护者/最近提交未核实 | 未上游补丁集、DTS 演进、传感器新驱动 staging 来源 |
| 主线 OP3/3T DTS | https://lore.kernel.org/phone-devel/20221023204505.115141-4-hpausten@protonmail.com/T/ | 2022-10 入主线；2026-10 仍有 LVS2 修复补丁 | DTS 本体直接用；跟新近修复 |
| arttttt/linux-op3t | https://github.com/arttttt/linux-op3t | op3t/6.12 分支 6.12.95 + cpuidle 功耗修复（RESEARCH.md 已核实） | 已验证基线内核 |
| arttttt/oneplus3t-pmos-server | https://github.com/arttttt/oneplus3t-pmos-server ；文章 https://hackernoon.com/how-i-turned-a-oneplus-3t-into-a-postmarketos-home-server | 活跃（2026-10 仍有提交）；实测 lk2nd 512KiB offset、4Kn sector-size 坑、6.19.5 initramfs 前挂起退回旧版、USB 网 172.16.42.1/Docker/Tailscale 可跑 | 无头服务器全套现成方案：刷机 pipeline、battery guard、Docker/Tailscale、已知坑 |
| pmaports linux-postmarketos-qcom-msm8996 | 构建日志 https://builds.sr.ht/~postmarketos/job/1925807 | 仍在构建（2026-11-03 main 6.19.5-r1 成功），但 OP3T 上 6.19.5 挂起 + 设备 archived | msm8996 kconfig、补丁集、打包方式；不要盲目追最新版 |
| pmaports device-oneplus-oneplus3t | https://pkgs.nura.eco/package/v25.06/postmarketos/aarch64/device-oneplus-oneplus3t-nonfree-firmware | v25.06 3-r1；子包含 -kernel-s6e3fa3 / -kernel-s6e3fa5（面板变体，TWRP 里 cat /proc/cmdline 查）、-nonfree-firmware；deviceinfo 原文（mkbootimg 参数）未取得 | 面板区分方法、固件依赖清单；deviceinfo 参数勿猜、须另取原文 |
| pmaports firmware-oneplus-oneplus3t | https://pkgs.nura.eco/contents?name=firmware-oneplus-oneplus3t&repo=postmarketos&branch=v25.06&arch=aarch64 | v25.06 2-r1，v25.12 仍在构建；共 8 文件：定制 ath10k board-2.bin + qcom/msm8996/oneplus3t/{a530_zap,adsp,mba,modem,slpi,venus}.mbn + mkinitfs 文件清单 | **闭源墙核心件一站齐**，解包借用/提取方法参照 |
| pmaports soc-qcom-msm8996(-nonfree-firmware) | https://pkgs.nura.eco/package/v25.06/postmarketos/aarch64/soc-qcom-msm8996-nonfree-firmware | 1-r4，**空 metapackage**（1.3KiB、无文件），本体另有 -ucm 音频子包 | 只是依赖壳；真固件看上一行 + linux-firmware |
| lk2nd | https://github.com/msm8916-mainline/lk2nd ；https://github.com/msm8916-mainline/lk2nd/releases | 活跃；新 codebase pre-release（extlinux.conf、simplefb/ramoops，缺 boot.img 启动），legacy 版为 512KiB offset 约定；最新版本号未完全核实 | 启动约定、fastboot 接口、调试；新旧兼容性未核实，钉版需确认 |
| msm8996-mainline/sns-reg | https://gitlab.com/msm8996-mainline/sns-reg | 传感器 Sensor Registry 用户态 server | 要传感器时必需 |
| linux-msm 主线状态页 | https://linux-msm.github.io/mainline-status/soc/msm8996 | 2026-05-29 发布；各子系统入主线版本（UFS 4.18、PCIe 4.15、cpufreq 5.14、GPU 5.2、Venus 5.4、DSI 5.14…），IPA/LMH/GNSS 空白 | 子系统状态速查 |

### 2.2 Android / 第三方 ROM / TWRP / vendor 线

| 名称 | URL | 状态 | 能借什么 |
|---|---|---|---|
| LineageOS device tree | https://github.com/LineageOS/android_device_oneplus_oneplus3 | 默认 lineage-18.1（Android 11），官方构建已停（最后官方包约 2024-03） | proprietary-files.txt（961 行约 900 文件，判断哪些硬件靠 blob 的权威清单）、BoardConfig、配置/init/sepolicy |
| LineageOS kernel | https://github.com/LineageOS/android_kernel_oneplus_msm8996 | lineage-18.1，下游 3.18；Android 12+ 因 3.18 无 eBPF 被官方放弃 | 下游驱动/DTS 参数参考，主线不能直接用 |
| TheMuppets vendor | https://github.com/TheMuppets/proprietary_vendor_oneplus | 默认分支已 lineage-19.1 且无 oneplus3 目录；OP3/3T blob 在 **lineage-18.1 分支** oneplus3/proprietary/ | 全部 vendor blob 实物，免自己从 OOS 提取 |
| crDroid | https://github.com/frazerecho/android_device_oneplus_oneplus3 | 官方 7.19（Android 11）2022-06 后 EOL | LOS 树拷贝，无额外价值 |
| PixelExperience | 官方 discontinued，最后构建约 2021-09 | 停更 | 无额外价值 |
| Resurrection Remix | https://github.com/ResurrectionRemix | OP3/3T 官方 8.7.2（Android 10）2021-08 后停 | 无独立 blob |
| AICP | https://github.com/AICP/device_oneplus_oneplus3 | 默认 p9.0（Android 9，2019-02） | 老版 LOS 树，对照旧清单 |
| Havoc-OS / dotOS / ArrowOS | 各组织仓 | 均停在 Android 11 期（2021 年中） | LOS 树改名；ArrowOS 曾切 NQ NFC 栈可作 NFC 参考 |
| Nameless / VoltageOS | https://github.com/NamelessRom 、https://github.com/VoltageOS | OP3 支持 2016 年后无 / 未找到 OP3 支持 | 无 |
| TWRP device tree | https://github.com/TeamWin/android_device_oneplus_oneplus3 | 默认 android-9.0；最后镜像 twrp-3.7.0_9-0-oneplus3.img（2022-10-06），实际停更 | recovery.fstab 分区表权威来源、刷机/备份清单 |
| OxygenOS 固件 | 官方最终版 9.0.6 全量包 OnePlus3TOxygen_28_OTA_086_all_1911042121_9156030ead54e.zip；镜像 https://www.celsoazevedo.com/files/android/oneplus3t-modem-firmware/ | 官方终止支持，镜像站仍在 | firmware-update/ 全套固件分区，提取 modem/adsp/venus/bdwlan 的源头 |

blob 分类要点（TheMuppets lineage-18.1，按 proprietary-files.txt）：相机 chromatix 数百个占大头；Radio/IMS、CNE/DPM、Adreno 用户态、GPS、ADSP skel、sensors.qti、指纹 FPC、NFC libpn548ad_fw.so、ACDB、tfa98xx.cnt、Synaptics 触摸固件、Dash dashd、thermal-engine、qseecomd 等。**venus/adsp/modem/WiFi 校准不在 vendor 清单内**——在固件分区里；WiFi 类目只有 cnss-daemon。

OOS 9.0.x 固件分区（非 A/B，3T 无 abl 用 aboot）：NON-HLOS.bin→modem、adspso.bin→dsp、BTFM.bin→bluetooth、emmc_appsboot.mbn→aboot、xbl.elf→xbl、tz/hyp/rpm/keymaster/cmnlib/devcfg/pmic/mdtp 等，多数有 *bak。persist、modemst1/2、fsg 不在 OTA 包内（校准/NV，**刷机勿动**）。无独立 vendor 分区（/vendor 是 /system/vendor 符号链接）。

可提取固件（主线真正需要的只有这些）：

| 文件 | 来源 | 主线用途 |
|---|---|---|
| a530_zap.mbn | TheMuppets a530_zap.mdt+.b00-.b02（或 -pro 版，3T 用 zap-pro.elf）pil-squasher 合并 | freedreno GPU zap，request_firmware 加载 |
| adsp.mbn / slpi.mbn | dsp 分区 adspso.bin 内 image/ 合并 | remoteproc q6v5 PAS；adsp 管音频、slpi 管 SSC 传感器 |
| mba.mbn + modem.mbn | modem 分区 NON-HLOS.bin（FAT）内 image/ 合并 | mss remoteproc，蜂窝/GPS 底层；无头可不启 |
| venus.mbn | NON-HLOS 内 image/venus.* 合并 | Venus 视频编解码；无头可不用 |
| bdwlan30.bin → ath10k board-2.bin | NON-HLOS 提取，qca-swiss-army-knife 生成（pmOS 已这么做，未上游） | WiFi 板级校准，**必须**；ath10k 本体 firmware-6.bin 用 linux-firmware |
| 蓝牙 rampatch/NVM | linux-firmware qca/ 通用文件；OOS BTFM.bin 是 Android 格式不能直喂主线；板级 NVM 是否需 persist 提取未核实 | QCA6174 蓝牙（UART） |
| 传感器 registry / ACDB / tfa98xx.cnt / 指纹 / NFC .so / 全部 HAL .so | TheMuppets | 主线基本无用（ACDB 无加载器、指纹走 TEE、HAL 是 bionic/HIDL）；传感器 registry 格式不同需转换，未核实 |

### 2.3 Halium 线（Droidian / UBports）

| 名称 | URL | 状态 | 能借什么 |
|---|---|---|---|
| Droidian adaptation-droidian-oneplus3 | https://github.com/orgs/droidian-devices/repositories | 官方支持（2023-06 入 official builds），api28 = Android 9 vendor，2025-02 有更新 | 适配包结构参考；无头主线几乎无直接复用 |
| Droidian linux-android-oneplus-oneplus3 | 同上组织页 | 下游 Android 内核 + 打包，2024-08 更新 | 下游对照 |
| Droidian 镜像 | https://github.com/droidian-images/droidian/releases | 仍列 OP3/3T recovery-flashable；相机不工作、无全盘加密 | 功能状态证据 |
| Droidian OP3 功能（XDA 官方帖） | https://xdaforums.com/t/oneplus3-t-official-droidian-debian-bookworm-for-oneplus-3-t.4482691/ | WiFi/音频/蜂窝数据/通话/SMS/蓝牙可用（靠 Android RIL/HAL） | 证明 Halium「能打电话」非主线 modem 之功 |
| UBports 设备页 | https://devices.ubuntu-touch.io/device/oneplus3/ | **当前版不支持**，仅 16.04 xenial OTA-25（2023-04），无安全修复 | 新版已放弃的直接证据 |
| UBports 旧移植 | https://github.com/Vince1171/android_kernel_oneplus_msm8996 、https://github.com/Vince1171/android_device_oneplus_oneplus3 、https://github.com/Halium/halium-devices/blob/halium-7.1/manifests/oneplus_oneplus3.xml | Halium 7.1；2019 状态音频/通话/4G/WiFi/GPS/蓝牙可用，视频/指纹缺失 | 历史参考，底包太老 |
| Halium 组织 OP3 仓 | https://github.com/Halium/android_device_oneplus_oneplus3 、https://github.com/Halium/android_kernel_oneplus_msm8996 | 内核 v3.18.31 | 下游对照 |
| libhybris | https://github.com/libhybris/libhybris/ | 活跃度未逐仓核实 | 机制理解 |

Halium 机制与代价：版本与 Android/LOS 锁定（7.1↔LOS14.1、9↔16、11↔18.1…），libhybris 让 glibc 进程加载 bionic Android 驱动，需裁剪 Android 作容器跑 HAL。落到 OP3T：Droidian 锁 Android 9/OOS 9.0.6 + Treble 化分区，UBports 锁 7.1；内核冻结 3.18；要养 Android 容器+gbinder+ofono-ril-binder+pulseaudio-droid+gst-droid 全链，而无头只用得上 RIL 一条。**不走。**

### 2.4 同 SoC msm8996 参考机

| 机型 | 状态 | 互借判断 |
|---|---|---|
| 小米5 gemini | 主线 DTS 入上游，pmOS testing（另有 archived 说法，两说并存未核实）；modem 通话/SMS/数据 Partial，相机坏、充电 Partial https://moritz.ddns.berlin/kiwix/content/wiki.nura.eco_en_all_maxi_2026-10/Xiaomi_Mi_5_(xiaomi-gemini) | 同 SoC 主线标杆；IMX298 与 OP3 同款后摄（无头不需要） |
| 小米 Note2 scorpio / 5s Plus natrium | 主线 DTS 入上游；scorpio 是小米 8996 主线起点（2021-03） | xiaomi-common.dtsi 的 rmtfs 保留内存、充电写法可对照（PMIC 型号需核对） |
| 小米5s capricorn | 未找到主线 DTS/pmOS 包，未核实有移植 | 只能借框架自写 |
| Pixel/XL marlin/sailfish | UBports 停 16.04，未找到主线 DTS/pmOS 包 | 几乎无可借；充电方案与 OP3T 不同（其 mkbootimg 参数 RESEARCH.md 暂借用，须对照原厂 boot 头） |
| LG G5 | 未找到主线 DTS/pmOS 包，未核实（lk2nd msm8996 镜像支持名单含 G5/V20） | 无 |
| 索尼 XZ kagura / X Performance dora / XZs keyaki | 主线 DTS 入上游（tone 平台，8996 主线最早参考之一） | SoC 公共部分可对照；面板/充电索尼自有不可直借 |

互借四项：**WiFi board 文件不可跨机借**（含射频校准/区域功率表，借的是生成方法不是文件）；**面板不可借**（各机不同，无头用 simplefb/关屏）；**充电可借**（qcom-smbchg PMI8994/8996 系列 2022-08 投递；但 pmOS wiki 旧文称无充电驱动须 recovery 充电，与 SMBCHG 是否已在 OP3T 验证未核实——无头常开头号风险，须实测）；**cpuidle/cpufreq** SoC 公共已在主线，直接受益。


---

## 3. 高通库 / 用户态组件盘点

总判断：无头 rootfs 真正装的高通用户态只有一组——`linux-firmware` + `qrtr-tools`/`libqrtr1`/`rmtfs`/`tqftpserv`/`protection-domain-mapper`（noble 均有现成包，后四者按需 enable）。ModemManager 只在试蜂窝时装。其余默认不装。设备专属 .mbn 不在任何 apt 包里，必须自备。

**蜂窝数据结论：主线 msm8996 至多 Partial 且需 hack，OP3T 蜂窝数据未核实为可用，服务器网络以 WiFi/USB 网卡为准。** 证据：linux-msm status 页 msm8996 的 IPA = N/A（modem 数据面未进主线）https://linux-msm.github.io/mainline-status/soc/msm8996 ；小米5 功能表通话/SMS/数据全 Partial 并明说需 ModemManager/ofono 大量 hack；OP3T pmOS 服务器实录只证明 WiFi/SSH/Docker/Tailscale，未证明蜂窝。服务编排序 pmOS 已有现成件：tqftpserv 先于 rmtfs、rmtfs 先于 NetworkManager。注意 OP3T WiFi 是 PCIe QCA6174，不依赖 modem PD（与 SDM845 不同），不起 modem 不影响 WiFi。

| 组件 | 开源否 | 8996 适用 | noble apt 包 | 装/不装 | 理由 / URL |
|---|---|---|---|---|---|
| CAF msm 内核（3.18 线；4.4 与 8996 无关） | 开源下游 | 是（终身 3.18） | 无 | 不用 | 老下游线，仅查原厂驱动/DTS 参考 https://git.codelinaro.org/clo/la/kernel/msm-3.18 |
| Qualcomm Linux / QLI | 开源 | 无证据（新 SoC/开发板） | 无 | 不用 | 与 8996 无关 https://github.com/qualcomm-linux/kernel |
| msm8996-mainline + linux-msm status | 开源 | 是 | 无（内核侧） | 参考 | 补丁/DTS 对照 https://linux-msm.github.io/mainline-status/soc/msm8996 |
| rmtfs | 开源 linux-msm | 是 | `rmtfs` 1.0-3 universe arm64 | 装，按需启用 | modem 访问 persist/EFS；不起 modem 可不 enable https://packages.ubuntu.com/en/noble/rmtfs |
| tqftpserv | 开源 linux-msm | 是 | `tqftpserv` 1.0-5 universe arm64 | 装，按需启用 | QRTR TFTP，PD 加载固件 https://packages.ubuntu.com/en/noble/tqftpserv |
| pd-mapper | 开源 linux-msm | 是 | `protection-domain-mapper` 1.0-4ubuntu4 arm64 | 装，按需启用 | PD 查询；内核 in-kernel pd_mapper 是否在 6.12.95 未核实，先装用户态 https://packages.ubuntu.com/noble/arm64/protection-domain-mapper |
| qrtr / libqrtr | 开源 linux-msm | 是 | `qrtr-tools`、`libqrtr1`（源包 qrtr 1.0-2ubuntu3） | 装 | 上面三者的依赖底座；qrtr-ns 现代内核已内置 |
| ModemManager + libqmi | 开源 | 部分（蜂窝 Partial） | `modemmanager` 1.23.4（libqmi-glib5） | 默认不装 | 无头不用通话/短信，装了大概率也调不通数据 https://packages.ubuntu.com/en/noble/modemmanager |
| modem/mba/adsp/slpi/venus/a530_zap .mbn | 闭源 blob | 设备专属 | 无 | 自备文件 | NON-HLOS/vendor 提取放 qcom/msm8996/oneplus3t/；不启对应 remoteproc 可不放 |
| hexagonrpcd | 开源 linux-msm | 部分 | 无（noble 未查到，plucky 0.3.2 起才有） | 不装 | 无 DSP registry 需求；要用得自编译 https://launchpad.net/ubuntu/+source/hexagonrpc |
| libssc | 开源 GPLv3 | **否**（面向 2018+ 第二代 SSC；8996 是第一代 QMI-only） | 无 | 不装 | 8996 传感器路径是 slpi 固件 + sns-reg + Sensor Manager IIO 补丁；无头不需要 https://codeberg.org/DylanVanAssche/libssc |
| fastrpc | 开源 qualcomm/fastrpc | 部分（8996 无 CDSP） | 无（noble 未查到） | 不装 | 无 DSP 计算需求 |
| ADSP 音频 + alsa-ucm-conf | 开源 | OP3T/WCD9335 UCM 未核实到 | `alsa-ucm-conf` 1.2.10（all） | 不装 | 包能装但大概率无 OP3T 现成 UCM；无头不做本地音频 https://github.com/alsa-project/alsa-ucm-conf |
| Venus 编解码 | 驱动开源（主线 V4L2 5.4）+ 固件闭源 | 是 | 无（内核驱动） | 内核保留，固件自备 | venus.mbn 自备；通用 venus 固件能否替代未核实；2026 补丁称 8996 Venus caps 解析有 bug，6.12.95 需实测 |
| Mesa freedreno a530 | 开源 | 是（GLES 3.2/GL 4.5；**无 Vulkan**，Turnip 只做 6xx） | libgl1-mesa-dri 等 24.0.5 | 不装 | 无头无桌面；离屏 GL 才考虑 https://docs.mesa3d.org/drivers/freedreno.html |
| msm DRM | 开源主线 | 是 | 无（内核驱动） | 内核保留 | 留 framebuffer/控制台，用户态不装显示栈 |
| linux-firmware | 闭源 blob 集合（可再分发） | 是（ath10k firmware-6、qca 蓝牙、a530 通用微码） | `linux-firmware` noble arm64 | **装** | WiFi/BT 固件主来源；通用 board-2.bin 是否含 OP3T 条目未核实，须换定制版（见矩阵） |
| kvalo/ath10k-firmware | 闭源 blob 上游仓 | 是 | 无（经 linux-firmware 发布） | 不单独装 | 已被 linux-firmware 收录 |
| ath10k-bdencoder | 开源 qca-swiss-army-knife | 是 | 无 | 不装 rootfs | 构建机改 board 文件时用 https://github.com/qca/qca-swiss-army-knife |
| 蓝牙 qca rampatch/NVM | 闭源 blob | 是（Rome 6174A；linux-firmware 有 rampatch_usb_00000302/nvm_usb_00000302，OP3T UART 确切文件名未核实） | 随 linux-firmware | 随包装 | 无头不用蓝牙可不启；文件名以实机 dmesg 为准 |
| linux-firmware-qca | — | — | **noble 无此包名**（Alpine/pmOS 拆分名） | 不装 | Ubuntu 只有一个大包 linux-firmware，别找错 |
| diag / diag-router | 开源实现 linux-msm/diag；官方 BSP 版闭源 | 是 | 无 | 不装 | 仅 modem 崩溃调试时自编译开源版 |
| thermal-engine | 闭源 | 下游 Android 用 | 无 | 闭源无替代，不装 | 主线替代 tsens（4.8）+ DTS thermal zones + cpufreq；LMH/current-limit 主线空白，cooling map 完整性未核实，长期插电必须实测 |
| time-services/time_daemon | 高通列为开源仓 | 部分 | 无 | 不装 | 替代 systemd-timesyncd/chrony+NTP；离线重启时间取决于 PMIC RTC，未核实 |
| qseecom/TrustZone/keymaster/gatekeeper | 闭源 | 是（Android 侧） | 无 | 闭源无替代，不装 | 无硬件密钥库/指纹/Widevine；SSH/Docker/Tailscale 不受影响 |
| sensors.qcom | 闭源 | Android 侧 | 无 | 闭源，不装 | 主线替代 slpi+sns-reg+IIO 驱动；无头不需要 |

linux-firmware 里有什么/没有什么（确切路径）：
- 有：`ath10k/QCA6174/hw3.0/{firmware-6.bin,board.bin,board-2.bin(通用)}`、`qca/rampatch_usb_00000302.bin`+`nvm_usb_00000302.bin`、`qcom/a530_pfp.fw`、`qcom/a530_pm4.fw`、`qcom/a530v3_gpmu.fw2`、`qcom/a530_zap.mdt`（旧分段）、`qcom/venus-1.8/venus.mbn`（通用）。
- 没有：`qcom/msm8996/oneplus3t/*.mbn` 设备签名版。linux-firmware 只有 APQ8096 参考板版 `qcom/apq8096/{a530_zap,adsp,mba,modem,wlanmdsp}.mbn`，签名绑定平台，**不能替代**。

---

## 4. 闭源驱动矩阵

结论分级：可用 = 开源驱动 + 可得固件，无头可直接用；降级 = 能用但有限制/需实测/需自备固件；放弃 = 闭源无通路或无头不需要；未核实 = 本轮无证据。

| 子系统 | 主线开源驱动 | 需要的固件/blob | 来源仓库 | 无头需要 | 结论 |
|---|---|---|---|---|---|
| WiFi ath10k/QCA6174 | 有，ath10k_pci（PCIe）；须 cmdline `pcie_aspm=off pci=nomsi` | firmware-6.bin（linux-firmware）+ **定制 board-2.bin**（bdwlan30.bin 生成） | linux-firmware + pmOS firmware-oneplus-oneplus3t / 自机 NON-HLOS | 是，主链路 | **可用**（board-2.bin 必须定制版，通用版大概率不起） |
| 蓝牙 QCA6174 Rome | 有，hci_qca/btqca，UART serdev，DTS qcom,qca6174-bt | rampatch/nvm（linux-firmware qca/，UART 确切文件名未核实） | linux-firmware | 否 | 降级（固件文件名待实机确认） |
| GPU Adreno 530 | 有，msm DRM + Mesa freedreno FD530（GLES 3.1/3.2，无 Vulkan） | a530_pfp/pm4/gpmu（linux-firmware）+ 设备签名 a530_zap.mbn（zap-pro） | linux-firmware + pmOS 包/TheMuppets | 否（simplefb 足够） | 降级（无 Vulkan/OpenCL 现成路径；不装 Mesa 时 probe 失败影响未核实） |
| 显示面板 s6e3fa3/5 | DSI 主线 5.14；面板驱动名/compatible 未核实（pmOS 用 kernel variant 子包区分，推断补丁在 msm8996 fork）；下游名 qcom,mdss_dsi_samsung_s6e3fa3_1080p_cmd | 无（init 序列在驱动/DTS，原厂 dtsi 有全参数） | 主线 + OnePlusOSS 面板 dtsi | 否（屏已坏，simplefb/关屏） | 降级 |
| 触摸 Synaptics RMI4 | 有，syna,rmi4-i2c，DTS 已描述 | 无 | 主线 | 否 | 可用 |
| UFS | 有，ufs-qcom 4.18 | 无 | 主线 | 是 | 可用（注意 4Kn sector-size 镜像坑） |
| USB gadget | 有，dwc3-qcom（msm8996-dwc3），pmOS 实测 USB 网可用；Type-C USB2.0 | 无 | 主线 | 是，首启登录 | 可用 |
| 充电 qcom-smbchg | 有，drivers/power/supply/qcom-smbchg.c（2022-08，PMI8994/8996，input_current_limit 节点）；合入主线版本未核实，arttttt 内核中存在 | 无 | 主线/arttttt + OnePlusOSS qpnp-smbcharger 参数对照 | 是，浮充 50% | 可用（Dash 20W 专有握手未核实，普通充电+限流可用） |
| 电量计 BQ27541 | 有，ti,bq27541，/sys/class/power_supply/bq27541-0/ 实测 | 无 | 主线 | 是 | 可用 |
| Thermal | 有，qcom tsens（msm8996-tsens，校准走 qfprom）；LMH/current-limit 主线空白 | 无外部文件；thermal-engine 闭源无替代 | 主线 + OnePlusOSS thermal 节点对照 | 是 | 降级（cooling map 完整性未核实，长期插电须实测降频/关机保护） |
| CPU cpufreq | 有，qcom-cpufreq-nvmem（speedbin 选 OPP），5.14 入主线、6.3 前不稳定 | 无 | 主线 | 是 | 可用（6.12 已覆盖稳定期） |
| CPU cpuidle | 有，PSCI+cpuidle-psci；原 param 可疑，arttttt 6.12 分支含功耗修复（待机 65–68°C→约 43°C） | 依赖 TZ/PSCI 原厂固件 | 主线 + arttttt | 是 | 可用（必须带修复分支，裸主线待机功耗高） |
| Modem/蜂窝 QMI | 有，qcom_q6v5_mss remoteproc + QRTR/QMI；IPA 数据面未进主线 | mba.mbn+modem.mbn 设备版 + EFS/persist | pmOS 包/自机提取 + rmtfs/tqftpserv/pd-mapper/ModemManager | 否（WiFi 为主） | 降级（Partial 需 hack，OP3T 数据未核实可用，不作主链路） |
| GPS | 走 modem GNSS 服务，单独状态未核实 | 随 modem 固件 | 同上 | 否 | 降级（未核实） |
| 传感器（加速度/陀螺/光线/距离等） | 2025 QRTR + Qualcomm Sensor Manager IIO 补丁（专为 8996/8998 SSC）；合入主线未核实；传感器只能经 SSC 访问 | slpi.mbn 设备版 + sns-reg server + sensor_def 配置 | msm8996-mainline/sns-reg + pmOS 包 | 否 | 降级（libssc 代际不对不能用） |
| 指纹 FPC1020 | 无通路：下游只控电源/GPIO，匹配在 QSEE TEE trustlet，主线无 QSEECOM，libfprint 不支持 | TEE trustlet 闭源 | OnePlusOSS fpc1020_tee.c 仅参考 | 否 | **放弃** |
| 相机 IMX298/3P8SP | camss 主线支持 8996 CSI；sensor 驱动状态未核实；HAL/算法闭源 | venus.mbn 设备版 + chromatix blob | TheMuppets（HAL 无用） | 否 | **放弃** |
| 音频 ADSP/WCD9335+TFA9890 | 有，wcd9335.c + SLIMbus + tfa989x，DTS 已描述 | adsp.mbn 设备版；ACDB 主线无加载器、UCM 未核实 | 主线 + pmOS 包 + OnePlusOSS tfa98xx 对照 | 否 | 降级（驱动在，校准/UCM 缺） |
| 振动 | 未核实（本轮未查到 OP3T 主线 vibrator 节点证据） | 未核实 | — | 否 | 未核实 |
| NFC PN548 | 有通用 nxp-nci 驱动；wiki 标 OP3T NFC=Y；DTS 节点/芯片型号未核实 | libpn548ad_fw.so 内嵌固件需剥离，未核实可行性 | 主线 + TheMuppets | 否 | 降级 |
| LED | PM8994 LPG/PWM 6.0 入主线；OP3T RGB LED 节点未核实 | 无 | 主线 | 否（可作状态灯） | 降级 |
| RTC | 有，PM8994 RTC 4.12 | 无 | 主线 | 是（无 RTC 持久性/离线时间未核实，靠 NTP） | 可用 |
| Watchdog | PM8994 watchdog 标 N/A；qcom-wdt 主线存在但 OP3T DTS 启用未核实 | 无 | 主线 | 希望有（防死机） | 降级（未核实，服务器建议确认后启用） |
| Suspend | OP3T 专属状态未核实（同 SoC 有成功线索） | 依赖 RPM/TZ 原厂固件 | — | 否，常开禁用 | 降级（直接禁用 suspend，只靠 cpuidle） |

统计：可用 9（WiFi、触摸、UFS、USB gadget、充电、电量计、cpufreq、cpuidle、RTC）；降级 12（蓝牙、GPU、显示、thermal、modem、GPS、传感器、音频、NFC、LED、watchdog、suspend）；放弃 2（指纹、相机）；未核实 1（振动）。无头必需子系统全部在「可用」列——这是方案成立的根本原因。


---

## 5. 闭源墙的实际影响

### 5.1 注定没有的（无头无所谓）

- 指纹、相机、硬件密钥库/Widevine、Dash 专有快充逻辑、OxygenOS 本体与 OP device tree。全部与无头定位无关，放弃即可，不构成损失。
- 真损失只有两项且都可绕：蜂窝数据不可靠（WiFi/USB 网兜底）、thermal-engine 缺失导致散热保护靠主线 thermal（必须实测，见 6）。

### 5.2 靠提取固件文件就能过的（固件 ≠ 驱动）

主线驱动开源、内核 request_firmware 加载闭源固件文件——这是高通平台主线化的标准形态，墙在文件层不在驱动层：

- 6 个设备签名 .mbn（a530_zap/adsp/mba/modem/slpi/venus）+ 定制 board-2.bin。来源三选一：pmOS firmware-oneplus-oneplus3t 包解包、自机 NON-HLOS/adspso 提取 squash、TheMuppets 分片合并。
- 无头最小集：WiFi 必需 firmware-6 + 定制 board-2.bin；蓝牙 rampatch/nvm 随 linux-firmware；GPU/显示只留 simplefb 可不放 zap（probe 失败影响未核实，实机看 dmesg）；modem/slpi/adsp/venus 按启用取舍，不启的 remoteproc 可不放固件（自动启动行为对功耗的影响未核实，建议 DTS/服务层显式禁用不用的 remoteproc）。

### 5.3 靠 Halium 借 Android 驱动的（为什么不走）

Halium/libhybris 能借到 GPU 合成、相机、音频 HAL、RIL——无头全用不上；代价锁 Android 9（Droidian）或 7.1（UBports）底包 + 3.18 内核 + Android 容器维护链，且底包漏洞冻结。唯一相关收益「蜂窝现成」是 Android RIL 的功劳，不可移植到主线 Ubuntu。主线路线真正可借的是 pmOS/msm8996-mainline 的 SoC 公共补丁、固件打包手法、modem 服务编排，不是 Halium 本身。

### 5.4 再分发许可与各项目实际做法

| 项目 | 做法 |
|---|---|
| postmarketOS | 三级偏好：① linux-firmware 上游文件；② pmaports 打 firmware-vendor-device 包；③ msm-firmware-loader 运行时从设备分区加载。实际 OP3 包：APKBUILD `license="proprietary"`，源码仓不存 blob、构建时按 URL+sha512 拉（NON-HLOS 从 GitLab 个人仓、a530_zap 从 TheMuppets raw），但**构建产物 .apk 进官方二进制仓分发**——「源码仓不存、二进制照发」，无逐文件许可文本 https://docs.nura.eco/pmaports/main/packaging/firmware-packages.html |
| linux-firmware | WHENCE 逐文件登记许可；ath10k LICENSE.QualcommAtheros_ath10k 允许二进制不修改再分发（保留声明、不得背书/逆向），但「Software」定义为提交到 linux-firmware.git 的镜像——**自制 OP3 定制 board-2.bin 不在该许可覆盖内** |
| Debian | firmware-nonfree 进 non-free-firmware 区，copyright 逐文件登记，Files-Excluded 剔除不可再分发文件——先审许可、不可发的不发 |
| Ubuntu | linux-firmware 在 noble main，靠上游 WHENCE 许可集；rootfs 装这包覆盖 ath10k 上游与 a530 通用文件 |
| LineageOS | 仓内不放 blob，只放 proprietary-files.txt + extract-files.sh，构建者自机提取（部分条目 SHA1 pin 注明来源） |
| TheMuppets | 提取好的 blob 整仓公开托管，无明确 LICENSE，社区默许、厂商未追责的灰色再分发；未找到针对该仓的 DMCA 记录（未核实≠不存在）。已知高通 DMCA 大规模下架是 2014 年 Cyveillance 代发打掉 116 仓（含高通自家仓，误伤性质）——风险真实但针对 board-2.bin/a530_zap 的下架案例未找到 |

**对本项目的可操作结论**（公开仓 xiaohuxxh185/oneplus3t-ubuntu-server）：
1. 能走 Ubuntu linux-firmware 的不自带。
2. 机型定制文件（board-2.bin、.mbn、a530_zap-pro）学 LOS/pmOS 源码仓模式：仓里只放提取/生成脚本 + 哈希 + proprietary 声明，构建时从用户自备底包或 TheMuppets 拉取；**不把 blob 提交进公开仓**。
3. 若发预制镜像带 blob，等于步 pmOS 二进制仓/TheMuppets 后尘——业界普遍这么干且未见执法，但许可上无据，发布说明须明示。更稳：镜像零 blob + 首启提取脚本，或 msm-firmware-loader 运行时从设备 modem 分区加载。

---

## 6. 落到 rootfs 的装包清单

**装**：`linux-firmware`、`qrtr-tools`、`libqrtr1`、`rmtfs`、`tqftpserv`、`protection-domain-mapper`（后四者按需 enable；不起 modem 时装而不启，避免 modem 崩溃拖累与耗电）。
**自备文件**：定制 board-2.bin 覆盖 `/lib/firmware/ath10k/QCA6174/hw3.0/board-2.bin`；按启用放 `qcom/msm8996/oneplus3t/*.mbn`。
**试蜂窝才装**：`modemmanager`（+libqmi 依赖自动带）。
**明确不装**：hexagonrpcd（noble 无包、无需求）、libssc（代际不对）、fastrpc、alsa-ucm-conf（无 OP3T UCM 证据）、Mesa 显示栈（无头）、diag、thermal-engine/time_daemon/qseecom/sensors.qcom（闭源无包）、linux-firmware-qca（noble 无此包名）、ath10k-bdencoder（构建机工具不进 rootfs）。
**闭源无替代、靠实测兜底**：thermal 散热保护（tsens+thermal zones，长期插电测高温降频与关机）、设备 .mbn（提取）、硬件密钥库（放弃，不影响 SSH/Docker/Tailscale）。

## 7. 对 RESEARCH.md 方案的修正建议

1. **决策点 8（board-2.bin）已有答案**：pmOS 包解包或自机 NON-HLOS 提取均可；公开仓不存 blob、workflow 构建时拉取+验哈希（学 pmOS APKBUILD），或镜像零 blob 首启提取。通用 linux-firmware board-2.bin 不可指望。
2. **决策点 9（GPU/modem/ADSP 固件不装）**：方向成立，但补两点——不装 Mesa 时 GPU probe 加载 zap 失败的影响未核实、remoteproc 自动启动对功耗影响未核实，首启须看 dmesg 并显式禁用不用的 remoteproc；蓝牙固件随 linux-firmware 装、UART 文件名以 dmesg 为准。
3. **新增 rootfs 包**：qrtr-tools/libqrtr1/rmtfs/tqftpserv/protection-domain-mapper 应进 build-rootfs 清单（noble 现成包），即使默认不 enable modem 也先装好，省得联调时再改镜像。
4. **充电风险升级**：pmOS wiki 旧文「无充电驱动须 recovery 充电」与 qcom-smbchg 已投递的矛盾未解，arttttt battery-guard 实测节点存在是强证据，但本机充电+限流必须列为刷机后第一验收项（先于 Docker/Tailscale）。
5. **thermal 单独立项**：RESEARCH 决策点 15 的 thermal 不是可选项——thermal-engine 闭源、LMH 主线空白，长期插电服务器须实测高温降频/关机保护，并对照 OnePlusOSS 原厂 thermal 节点补 DTS cooling map。
6. **蜂窝降级为独立里程碑**：不要把 modem 联调排进首版验收；WiFi/USB 网为唯一主链路，蜂窝作后续实验（装 ModemManager+自备 modem 固件+EFS，预期不稳定）。
7. **官方 DTS 对照进流程**：刷机前把 OnePlusOSS P 分支 15811_PVT 的 thermal/充电/电池/面板参数与 arttttt 内核 DTS diff 一遍，查主线精简重写漏了什么；GPL 引用按 1.4 合规做法标注。
8. **lk2nd 钉版注意**：新 codebase 缺 boot.img 启动、legacy 才是 512KiB offset 约定，RESEARCH 钉 22.0 的 TODO 必须先确认该版属 legacy 线再刷。
9. **pmOS 已 archived**：pmaports device 包不再维护，deviceinfo 参数与固件包要趁现在把原文/文件清单固化进本仓文档（只记参数与哈希，不存 blob），不要指望上游长期可拉。

## 8. 未核实清单（勿当结论）

- pmaports deviceinfo 原文（mkbootimg base/pagesize/offsets/cmdline）；msm8996-mainline 维护者/最近提交；lk2nd 最新版本号与新旧兼容性；wiki 功能矩阵原文；gemini 是 testing 还是 archived。
- 蓝牙 UART rampatch 确切文件名与板级 NVM 来源；面板驱动名/compatible；qcom-smbchg 合入主线版本与 OP3T 实测；Sensor Manager IIO 与 in-kernel pd-mapper 是否在 6.12.95 内。
- modem/GPS 在 OP3T 的实测等级；watchdog/suspend/vibrator/LED 在 OP3T DTS 的启用状态；相机 sensor 主线驱动状态；NFC 芯片型号与固件剥离可行性。
- CAF msm-3.18 末 tag；Dash 纯内核侧可否独立完成快充握手；LICENSE.qcom 对 a530 zap 的逐字条款；TheMuppets 历史 DMCA；capricorn/marlin/LG G5 的 pmOS 下游旧包是否存在。
- noble 中 hexagonrpcd/libssc/fastrpc/diag/time-services/ath10k-bdencoder「无包」为搜索未发现，未逐个打开 packages.ubuntu.com 精确页复核；alsa-ucm-conf 是否含 OP3T UCM 未找到证据。
