# 一加 3T Ubuntu 类原生 Linux — 四方参考评审汇总

日期：2026-12-17。评审包：[REVIEW-PACKAGE.md](REVIEW-PACKAGE.md)。四方原文逐字保存在 `reviews/groq.md`、`reviews/gemini.md`、`reviews/hermes.md`、`reviews/vibe.md`；本文是 hu 汇总与取舍，不冒充原文。

用户口径已锁定：**要的是 Ubuntu 类原生系统，也就是原生 Linux 系统**。目标只有主线内核 + Ubuntu arm64 rootfs；Android 高版本 ROM 只作硬件行为、固件与 boot 参数参考，不作目标路线，Android + Termux/proot 不列正式 fallback。

## 1. 四方执行记录

| 方 | 角色 | 实际入口/模型 | 结果 |
|---|---|---|---|
| Groq | 推理评审挑漏洞 | 既有 `custom.groq` 客户端，`openai/gpt-oss-120b` | 成功。首轮输出截断，已用更紧的长度与防编造约束重试，`reviews/groq.md` 为完整第二轮原文 |
| Gemini | 对照审设计找 bug/不一致 | Antigravity 网关，请求与返回模型均为 `gemini-3.5-flash-lite` | 成功。按既有记录该网关存在 lite 映射，不把模型名外推为更高档模型 |
| Hermes | 星辰二号执行视角 | `~/workspace/tools/hermes-dispatch.sh`，超时 1800 秒 | 成功。回报未给出底层模型名；其本地无草稿文件，评审基于评审包文本，原文已明说 |
| Vibe | 代码落地评审 | 星辰二号 `/root/.local/bin/vibe` 3.1.4，headless prompt-file | 成功。export 未给出 active_model，本文不猜实际模型 |

## 2. 四方结论对照表

| 议题 | Groq | Gemini | Hermes | Vibe | hu 取舍 |
|---|---|---|---|---|---|
| 总路线 | 可行，先闭环验证 | 方向正确，先修冲突 | 方向正确，差三道硬闸 | 路线成立，先钉指针/断言 | **原生 Linux 路线定稿，不换 Halium/Termux** |
| 内核点版本 | 追 6.12 最新 point + cherry-pick | 钉已验证 6.12.95，不盲追新 | 先 6.12.95，升级作第二里程碑 | 钉分支顶端 commit，不急升 point | **先钉 arttttt 分支顶端 commit 并核 diff；首版不跳最新 point** |
| config 来源 | pmaports 钉版 | arm64 defconfig + fragment | defconfig + fragment | pmaports 钉 commit | **pmaports 钉 commit + fragment 全量断言；拉不到就 CI 失败，不静默 fallback defconfig** |
| board-2/zap/venus | 合并提取，失败 USB 降级 | 本机提取，失败 USB 降级 | 合并流水线，三 blob 独立状态 | 合并首启流水线，失败告警 | **合并首启提取，零 blob 镜像，失败只 USB 网卡 + 日志告警** |
| GPU 显示节点 | 禁 mdp/mdss，查 renderD128 | 保留 mdp/mdss，只关 DSI/PHY | 先禁，失败回退保留 | 先禁，CI 反编译断言，真机回退 | **首选全关显示四节点；另备保留 mdp/mdss 的回退 boot 变体** |
| QRTR 包 | 只留 libqrtr1 | 首版不预装 | 预装但禁用 | 首版不装 | **预装但 mask/disable**，方便基带实验且默认不启；若包 preset 会误启则改为不装 |
| rootfs 三致命差距 | 必修 | 必修 | 必修并给顺序 | 必修并给 overlay 清单 | **定稿前必修，CI 二次断言** |
| Docker | docker.io + AppArmor | docker.io + AppArmor | docker.io + AppArmor | docker.io + AppArmor | **docker.io + AppArmor** |
| boot 门禁 | 16MiB/60MiB | 16/50/64MiB | 16/50/60MiB 取最严 | 16/50/60MiB | **16MiB initramfs、50MiB 解压总和、60MiB combined 三门禁** |
| rootfs 布局 | 单 ext4 + PARTLABEL | 单 ext4 + PARTLABEL | 单 ext4 + PARTLABEL | 单 ext4 + PARTLABEL | **单 ext4 定稿** |
| sdf5 | 作固件缓存 | 未表态 | 首版不纳入 | 纳入救援/暂存 | **首版不纳入**，只作后续候选 |
| A11 健康基线 | 可选 | 未明确 | 先做 | 建议先做 | **先在当前系统做硬件基线；不为基线额外多刷一轮，除非当前系统状态不明** |
| 产物 | Release | Release 分卷 | Release 为主 | Release 为主 | **Release 为主，artifact 为辅** |
| watchdog | 智能插座 | 未表态 | 外部探活 + 插座断电 | 智能插座探活 | **外部探活判定 + 智能插座断电重启**，不能只靠插座 |

## 3. 共识

1. **路线共识**：主线 6.12 + lk2nd + Ubuntu 24.04 arm64 原生 Linux 成立；闭源墙靠放弃相机/指纹/通话、提取固件文件过 WiFi/GPU/Venus，不靠 Halium 或 Android 用户态。
2. **首启提取共识**：board-2、a530_zap、venus 合并为一条首启流水线，但三者独立记状态；公开仓与镜像零定制 blob；失败不阻塞 USB gadget SSH，日志必须可回收。
3. **内核断言共识**：钉 commit；fragment 显式补 schedutil、ARM_PSCI_CPUIDLE、WireGuard、AppArmor、CRYPTO_ZSTD、FW_LOADER_COMPRESS_ZSTD、DRM_MSM、VIDEO_QCOM_VENUS、QRTR 等；olddefconfig 后全量断言；kernel release、modules 目录、initramfs 模块路径三处一致。
4. **rootfs 共识**：修 authorized_keys 覆盖、host key/machine-id 烘焙、apt pockets 三致命差距；补 suspend mask、NM 省电/MAC、fake-hwclock/time-sync、apt 内核 pin、Docker 日志限量、resolv.conf；docker.io + AppArmor。
5. **刷机共识**：解锁前全分区备份两份并校验；只写 boot/userdata 白名单；userdata 用 TWRP dd + sha256 读回，绝不信 fastboot flash userdata；boot 可 fastboot 刷；不用 fastboot boot 测主线。
6. **验收共识**：采用 24h/7 天量化门槛，日均 ≤50°C、峰 ≤65°C、SOC 45–55% 且漂移 ≤5%、电池 ≤35°C、深睡 ≥80%、WiFi/Tailscale 零掉线、Docker 三件套、GPU/Venus 记录、reboot 干净、USB 拔插 10 次、断电自启实测。

## 4. 冲突点、理由与 hu 裁决

### 4.1 内核先升 point 还是先钉实机线

- Groq 主张直接追 6.12 最新 point 并 cherry-pick ACD，理由是 6.12.95 落后且缺修复。
- Gemini、Hermes 主张先钉已验证 6.12.95，理由是升 point 与 ACD/LVS2 回移叠加后无法归因。
- Vibe 主张钉分支顶端 commit、暂不升 point，理由是先可复现、soak 后再评估。
- **hu 裁决**：首版钉 arttttt 分支顶端具体 commit，先逐提交核 cpuidle 三层与 ACD 是否已含；ACD 缺失则最小系列回移并用实际吞吐验收。6.12 最新 point 作第二里程碑，不与首刷叠加变量。

### 4.2 pmaports config 还是 defconfig

- Gemini、Hermes 选 arm64 defconfig + fragment，理由是 pmaports 未钉版、olddefconfig 丢符号风险未清。
- Vibe、Groq 选 pmaports 钉 commit，理由是 SoC 既有配置更接近实机先例。
- **hu 裁决**：pmaports config 钉 commit 为首选，fragment 全量落地断言兜底；CI 拉不到或断言失败就红，不静默 fallback defconfig。defconfig 只作人工排障对照，不作自动降级。

### 4.3 QRTR 预装还是不装

- Hermes 主张预装不启，避免实验时重做镜像；Vibe、Gemini 主张首版不装，避免误启与膨胀；Groq 只留 libqrtr1。
- **hu 裁决**：预装 qrtr-tools/libqrtr1/rmtfs/tqftpserv/protection-domain-mapper，但全部 mask/disable，基带实验手动解 mask。若 noble 包 preset 在 chroot 中默认 enable 且无法可靠 mask，则改首版不装。ModemManager 仍只在实验阶段装。

### 4.4 GPU 显示节点全关还是保留

- Gemini 主张保留 mdp/mdss、只关 DSI/PHY，确保 renderD128；Hermes、Vibe 主张先全关，失败回退。
- **hu 裁决**：默认 DTB 全关 mdp/mdss/dsi/phy；同时产一份保留 mdp/mdss 的回退 boot 变体。真机先测默认版 renderD128 与 eglinfo，失败再刷回退版，不在首版长期保留显示通路。

### 4.5 sdf5 与 A11 基线

- Vibe、Groq 想用 sdf5，Hermes 反对首版纳入；Hermes、Vibe 建议 A11 健康基线。
- **hu 裁决**：sdf5 首版不动，避免 storage broken 个例扩大刷机面。硬件基线先在当前系统测电池、UFS、WiFi、USB、充电；只有当前系统不可用或状态不明时，才考虑刷仍维护的 A11 ROM 做基线。

### 4.6 四方原文中的错误或未证实建议（不采纳）

- Groq 原文出现编造的 commit、apt arm64 源写成 archive/security 主源、board-2 路径与 bdencoder 命令、ffmpeg qsv、把固件打 tar.gz 进 Release、apt pin 方向错误等；只采纳其风险框架，不采纳这些具体值。
- Gemini 原文的 bdwlan 路径、lk2nd `v0.22.0`、`CONFIG_APPARMOR` 符号、45MiB 分卷等未证实或错误；只采纳冲突识别与门禁思路。
- Hermes 原文的 `h264_venus` 编码器名、docker-compose-plugin、覆盖加密 footer、部分 sysfs 路径未证实；只采纳执行顺序、日志回收与逐级门禁。
- Vibe 原文把 SSH 公钥写到 root、mmdebstrap suites 写法、QRTR_SMD 等需复核；采纳其文件级改法框架，落地时以本机脚本与 noble 包实测为准。

## 5. 建议定稿改动清单（具体到文件）

### `config/build.env`

- 填 `KERNEL_COMMIT=<arttttt op3t/6.12 顶端完整 sha>`，保留分支名只作来源说明；CI 断言 checkout 后 HEAD 等于该 sha。
- 新增 `PMAPORTS_CONFIG_COMMIT=<完整 sha>`，`PMOS_CONFIG_URL` 改为该 commit 的 raw URL；新增 `LK2ND_SHA256=<实测哈希>`、`LINUX_FIRMWARE_COMMIT=<完整 sha>`。
- `BOARD2_URL` 删除或保持空并注释“定制 blob 禁止下载打包，首启本机提取”；mkbootimg 参数保留已核实值，注释更新为 LOS 22.2 BoardConfig 旁证，不再写 marlin 猜测。
- 新增 `BUILD_ID` 生成规则说明：kernel commit 短 sha + rootfs 构建日期/序号，写入镜像 `/etc/op3t-build-id` 与 Release manifest。

### `config/kernel-fragment.config`

- 追加并分组：`CONFIG_CPU_FREQ_GOV_SCHEDUTIL=y`、`CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL=y`、`CONFIG_ARM_PSCI_CPUIDLE=y`、`CONFIG_CPU_IDLE_GOV_MENU=y`、`CONFIG_WIREGUARD=m`、`CONFIG_SECURITY_APPARMOR=y`、`CONFIG_CRYPTO_ZSTD=y`、`CONFIG_FW_LOADER_COMPRESS_ZSTD=y`、`CONFIG_DRM_MSM=y`、`CONFIG_VIDEO_QCOM_VENUS=y`、`CONFIG_QRTR=m` 及 QRTR/remoteproc 依赖中经源码核实的符号。
- 保留 LOCALVERSION `-msm8996` 与 LOCALVERSION_AUTO 关闭；zram 明确 CRYPTO_ZSTD 与 overlay 算法一致。

### `scripts/build-kernel.sh`

- clone 后强制 checkout `KERNEL_COMMIT`，为空即失败；记录 `git rev-parse HEAD`、`git log -1 --oneline`、cpuidle/ACD 相关 diff 摘要到 artifact。
- pmaports config 拉取失败即失败，不 fallback defconfig；merge fragment 后逐项断言 fragment 每个符号在最终 `.config` 中落地，缺失打印清单并退出。
- 断言 `make kernelrelease` 以 `-msm8996` 结尾、modules_install 后目录名一致、modules.dep 非空；DTB 反编译抽查 gpu/venus okay、mdp/mdss/dsi/phy disabled（默认版）与回退版差异。
- 产物加 `build-manifest.json`：kernel commit、config commit、release、DTB 列表、sha256。

### `scripts/fetch-firmware.sh`

- 只拉 linux-firmware 标准文件并钉 commit + sha256；或改装 noble `linux-firmware-qualcomm-wireless` 与 graphics 相关包，二选一后删另一条路径，避免双来源。
- 删除 BOARD2_URL 下载定制 blob 的能力；脚本只处理可再分发固件。

### `scripts/build-rootfs.sh`

- mmdebstrap 源写全 noble、noble-updates、noble-security，arm64 用 ports.ubuntu.com/ubuntu-ports；落盘 sources 同步完整。
- 包清单补：systemd-resolved、systemd-timesyncd、fake-hwclock、wireless-regdb、iw、python3、apparmor、Mesa 最小集、ffmpeg、v4l-utils、gstreamer 工具与 good 插件、QRTR 一组（mask/disable）。
- 顺序固定：mmdebstrap → chroot 装包 → cp overlay → 注入 ubuntu 用户 authorized_keys → 清理 host key/machine-id/resolv.conf → 写 build-id/manifest → initramfs → boot 组装 → 大小门禁 → ext4 镜像。
- overlay 删除 `home/ubuntu/.ssh/authorized_keys` 占位；注入后断言文件存在、权限 600、含公钥指纹；SSH_PUBLIC_KEY 为空时构建失败或明确产出“无首启登录”标记，不静默出镜像。
- 清理：删 `etc/ssh/ssh_host_*`，machine-id 清空为 0 字节，resolv.conf 改 resolved stub 软链；CI 断言镜像内无 host key、machine-id 为空。
- initramfs 模块清单补 cfg80211/mac80211/PCIe PHY 等依赖并打印内容；三门禁：initramfs ≤16MiB、解压 kernel + initramfs + DTB ≤50MiB、combined-boot ≤60MiB。
- ext4 保持 `-b 4096`，加 e2fsck/debugfs 断言、noatime fstab、首启扩容标记；镜像 manifest 写 kernel commit/release/BUILD_ID。

### `overlay/`

- 新增 NM headless 配置：wifi.powersave=2、cloned-mac permanent、scan-rand-mac no、autoconnect-retries=0，USB gadget unmanaged 保留。
- 新增 sleep/suspend/hibernate/hybrid-sleep mask 与 logind ignore；journald 补 Compress/SystemMaxFileSize；Docker daemon.json 日志限量；apt preferences 封 linux-image/headers/modules/generic；tailscaled After/Wants time-sync。
- 新增首启提取服务与脚本：只读挂载 modem/NON-HLOS，探测 bdwlan30.bin，生成 board-2，提取 a530_zap/venus，三者独立状态与 sha256 日志；失败只告警不阻塞 USB SSH；成功后重载 ath10k 或提示重启。
- 电池守护补温度降流与 SOC 漂移告警；首启扩容补 e2fsck 前置与防重复标记。

### `.github/workflows/build-kernel.yml` / `build-rootfs.yml`

- actions 钉 commit sha；kernel job 断言 commit、fragment、release、DTB、大小、哈希；artifact 名含 kernel commit 短 sha。
- rootfs job 下载指定 kernel run 后断言 manifest 的 kernel commit/release 与 artifact 一致；断言 apt pockets、包清单、overlay 不变量、镜像 build-id、三门禁；存档 dpkg -l、工具链版本、build.env 快照。
- Release 为主发布 combined-boot 双面板/回退变体、rootfs 分卷、SHA256SUMS、manifest；artifact 只作 CI 衔接与短期下载。

### `docs/flashing.md`

- 写清数据线、当前系统硬件基线、全分区备份两份、解锁、TWRP、dd 白名单、sha256 读回、首启 USB SSH、WiFi/Tailscale 人工注入、提取日志回收、救砖回退。
- 明确不用 fastboot flash userdata、不用 fastboot boot 测主线、首版不动 sdf5、不覆盖 persist/EFS。

## 6. 仍需用户拍板

1. **数据线与刷机主机**：何时备好能传数据的数据线和能跑 fastboot/adb 的电脑；没有线，刷机与真机验收无法开始。
2. **GPU 加速目标负载**：主要是 Venus 转码、GLES 离屏，还是两者都要；这决定首版验收样本与是否限频。
3. **外部看门狗条件**：是否有可断电重启的智能插座或另一台常开主机做探活；没有则 7 天验收只能靠人工巡检。

除以上三项，定稿改动可按第 5 节直接推进；基带实验排首版后，Android ROM 不作 fallback。
