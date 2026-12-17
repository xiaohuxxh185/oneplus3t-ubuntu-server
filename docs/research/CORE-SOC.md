# 一加 3T 核心 SoC 深挖 — CPU / 内核 / 基带 / GPU 及同级子系统

> 用途：供 Groq / Gemini / Hermes / Vibe 四方评审。用户强调：「最重要的就是 CPU 内核 基带 GPU 等等这些」，
> 后追加：「gpu 还是有用的，有些需要它加速」——GPU 口径已按启用加速重写（见 §4 与 §7 更正说明）。
> 前提：msm8996/骁龙 821，主线 arttttt/linux-op3t `op3t/6.12`（6.12.95）+ lk2nd + Ubuntu 24.04 arm64
> + systemd + SSH + Docker + Tailscale；无头、无桌面/相机/通话；屏幕损坏。
> 配套：RESEARCH.md（方案）、PITFALLS.md（案例坑）、REPO-INVENTORY.md（仓库/闭源矩阵）、
> LIBRARIES.md（五类库）、ROM-HIGH-VERSION.md（第三方 ROM 高版本）。本文只做核心 SoC 证据级深挖，不重复泛盘点。
> 标注：**实测**=同机型真机记录；**源码核实**=DTS/驱动/补丁/包索引原文；**转述**=wiki/规格站/二手；
> **未核实**=无直接证据，不得当结论。调研日期 2026-12-17。

## 0. 结论先行

| 核心件 | 一句话结论 | 分级 |
|---|---|---|
| CPU | Kryo 2+2 同构四核，主线 cpufreq/cpuidle 框架齐全，但待机功耗全靠 arttttt 未上游的 cpuidle 三层修复（65–68°C→43.3°C 实测）；ACD 半频 bug 修复 2026-11 才合入上游，6.12.95 不含、分支是否回移未核实 | 可用（带修复分支） |
| 内核 | 6.12 LTS 是正确基线（支持到 2028-12-31）；6.19.5 已 EOL 只作探针；最大维护风险是 arttttt cpuidle 补丁组单人原型、每次 rebase 要重跑 soak | 可用 |
| 基带 | 控制面（remoteproc 启动/QRTR 枚举/SIM/注网/可能短信）高概率可实验；数据面走 IPA v2.5 未进主线，6.12 上蜂窝数据基本不通。默认禁用、实验手动启用，不作 4G 备份上行 | 实验（控制面）/ 放弃（数据面） |
| GPU | **默认启用加速**：freedreno GLES 3.2/GL 4.5 离屏 + GLES compute 真能用；无 Vulkan（Turnip 只 a6xx+）、noble 包下 OpenCL 不可用；视频编解码是独立 Venus 块，一并启用。显示通路禁用 | 启用（加速） |
| 同级子系统 | 命门只有 RPM/GLINK、PCIe WiFi、UFS、PMIC 充电链；ADSP/SLPI/modem 不启动不拖累 WiFi/充电/CPU 待机，可全关；8996 没有 CDSP | 见 §5 |

最大风险排序：① arttttt cpuidle 补丁组未上游且含 smp.c 通用改动，rebase 风险；② ACD 半频无声降速
（升频后锁半速、报告频率正常）；③ 定制 board-2.bin 提取失败则 WiFi 不通（PITFALLS 已述）；
④ thermal 无 LMH 硬件限流、trip 偏高，长期满载靠软件降频；⑤ watchdog 节点启用未核实，按无狗设计。

---

## 1. CPU

### 1.1 拓扑与规格

- **源码核实**：4× Kryo（`compatible="qcom,kryo"`，ARMv8-A），2+2 两簇：cluster0=CPU0/1（power 簇，
  L2 512 KiB），cluster1=CPU2/3（perf 簇，L2 1 MiB）；四核 `capacity-dmips-mhz=<1024>` 全同——
  同微架构，差异只在 fmax 与 L2，不是 Cortex 大小核异构，调度器眼里近似同构、靠频率拉开。
  `enable-method="psci"`，`psci{compatible="arm,psci-1.0"; method="smc"}`。
- **转述**：营销规格 Snapdragon 821/MSM8996 Pro，2×2.342 GHz + 2×1.6 GHz，14 nm——与主线 DTS
  speedbin 表不完全对应，以 §1.2 为准。
- **源码核实**（linux-msm 状态页）：CPUfreq 5.14 入主线（注 6.3 前不稳定）、CPUidle 5.3、SMP 4.6、
  tsens 4.8、SPM 5.6 仅基础支持；Cache Topology、L3、DDRfreq、LMH、PDC/MPM 均未入主线。

### 1.2 OPP / speedbin（决定实际上限）

- **源码核实**：`msm8996pro.dtsi` 两簇 OPP 表 `compatible="operating-points-v2-kryo-cpu"`，
  nvmem speedbin 选档，**无 opp-microvolt、无 cpu-supply**（电压主线不调，见 §1.4）。
  Pro 版 bin0/bin1/bin2 对应位图 0x10/0x20/0x40，全 bin 通用档 0x70。
- 档位上限组合：**bin0=2188.8/2342.4 MHz，bin1=1996.8/2150.4，bin2=1593.6/1900.8**
  （power/perf）。最低档 307.2 MHz，中间约 76.8 MHz 步进。**实测** arttttt 机器为 bin0
  （钉频读数 2188800/2342400）；自家机器必须读 `scaling_available_frequencies`/`cpuinfo_max_freq`
  定 bin，不要预设 1.6/2.35。
- **源码核实**：下游 3.18 power 簇上限只有 1593.6，主线 bin0/bin1 的 2188.8/1996.8 超出下游名义值。
  无头求稳/控温建议 `scaling_max_freq` 把 power 簇压回 1593600、perf 簇从 1900800 或 2150400
  起步验证，不要默认吃满 bin0 上限。

### 1.3 cpufreq 驱动与 governor

- **源码核实**：驱动 `qcom-cpufreq-nvmem`（`CONFIG_ARM_QCOM_CPUFREQ_NVMEM`，依赖 ARM64+QFPROM+SMEM），
  读 SMEM msm-id + efuse speedbin 给 OPP 框架 supported-hw 位图，实际调频走 cpufreq-dt + `clk-cpu-8996`。
- **未核实**：arttttt 分支/pmaports 现行 config 的 governor 默认值未拿到原文。建议
  `CONFIG_CPU_FREQ_GOV_SCHEDUTIL=y` + 默认 schedutil（无头常开、突发负载），保留 powersave/performance
  供钉频测试；CI 断言 `scaling_governor=schedutil`。这是建议非已核实事实。

### 1.4 电压 / CPR 缺口

- **实测+源码**：主线无 CPU rail regulator、DTS 无 opp-microvolt，内核从不改 CPU 电压；下游实测
  kryo0 轨恒约 798681 µV、retention 轨 490527 µV 主线无人编程（靠 bootloader 残留）。
  结论：调频只动时钟不动电压，功耗收益主要来自 idle 而非 DVFS 电压档；cluster retention 实际
  省电量受 retention 电压未编程影响，未量化。

### 1.5 ACD 半频 bug（无声降速，必须处理）

- **源码核实**机理：>600 MHz 两档间升频时 PLL 在 ACD（Adaptive Clock Distribution）腿下重编程，
  ACD 锁存半速，簇实际跑报告频率一半，直到降到 600 MHz 以下清除；寄存器读数全正常，
  `scaling_cur_freq` 看不出来。表现为编译/Docker 突发升频后长期半速、无日志。
- **源码核实**修复：Dmitry Baryshkov 2026-10-19 系列，升频期间切 PLL/2 非 ACD 腿、升完切回；
  2026-11-08 合入（commit `69ead47d97b2b9347772d9000f33fc2b39d4601c`），同系列含 Pro droop code 等。
- **推断+未核实**：6.12.95 与 6.19.5 都早于 2026-10，上游原版不含；arttttt `op3t/6.12` 是否
  cherry-pick 未核实。处置：回移该 commit 到 6.12 分支，或验收时升频压力后测实际吞吐
  （固定循环计时对比钉频），不能只看报告频率。回移时连同评审讨论（PLL/2 输出上限等价性）一起看。
- 注：PITFALLS 引用的 lore `20261130170855.3784416-1-grenudi` 不是 ACD 补丁，是 interconnect
  系列 Tested-by，引用时勿混。

### 1.6 cpuidle：主线现状与 arttttt 修复到底改什么

- **源码核实**主线现状：msm8996.dtsi 只有一个 idle state `cpu-sleep-0`
  （standalone-power-collapse，psci-suspend-param 0x00000004，entry/exit/min-residency 130/80/300 µs），
  无 cluster/system 状态。pmaports 家族 config `CONFIG_CPU_IDLE=y` 但
  `# CONFIG_ARM_PSCI_CPUIDLE is not set`——无驱动则 idle 只能 WFI，核不断电。
  **实测**这正是待机日均 65.2–68.1°C、CPU busy 均值 2.3%、拔电单点约 2.3 W 的根因。
- **实测** arttttt 修复分三层（未上游、原型性质）：
  1. 打开 `CONFIG_ARM_PSCI_CPUIDLE=y`，原参数 0x00000004 可用（0x40000004 被固件拒绝）。
  2. vendor SMC 深睡：置 `qcom,hyp-psci` 后发固定 SMC `0xC4000021`（EL2 高通 hypervisor 服务）；
     cpuidle-psci 加匹配 `qcom,idle-state-hyp-psci`。per-core 两状态后日均 46.0–47.9°C，
     拔电放电均值约 1.32 W。
  3. cluster/system：新写 `drivers/cpuidle/cpuidle-msm8996.c`（约 260 行，不走 genpd；每簇掩码、
     全局锁、最后核 compose 参数、IPI pending 守卫含 `arch/arm64/kernel/smp.c` 约 20 行补丁）。
     参数按下游 lpm-levels 公式合成、bit30 恒清：core 0x00000004、L2 retention 0x01000034、
     L2 power-off 0x01000044、system-ret 0x02002344、system-fpc 0x02003444。
- **实测** cluster/system 后日均 **43.3°C**、最低样本 40.3°C，cpu0 深睡驻留约 95%；
  全档钉频累计 39149 次 cluster collapse 无失败，50k cluster + 13k system soak 通过。
  system-fpc 未做下游要求的 `qcom,notify-rpm`+MPM 握手仍能回来——作者明说不证明可省，
  长睡异常时第一嫌疑。
- **实测教训**：min-residency 写太小（250 µs vs 应 800/5000 µs）会低频必死、高频没事，
  伪装成频率相关故障；`CONFIG_LOCALVERSION="-msm8996"` 丢失会找不到模块而无网，
  看似 cpuidle 挂死实为模块路径错位；`fastboot boot` 绕过 lk2nd fixup 不能测完整系统。
- **未核实**：未逐提交核对 `op3t/6.12` 顶端 diff，文章最终形态与分支顶端是否同一提交、
  cluster/system 默认开否，须拉分支 `git log/diff` 核实后才能写死。**这是刷机前必查项。**

### 1.7 热管理与负载预期

- **源码核实** thermal-zones：cpu-thermal0..3 绑 tsens 通道 3/5/8/10，trip 75°C passive /
  90°C warn / 110°C critical，cooling-maps 绑 CPU cooling device。**未核实** 6.12.95 分支
  trip/cooling 上限是否与此一致，刷机后读 `/sys/class/thermal/thermal_zone*/trip_point_*` 核实。
- 无风扇被动散热：持续编译必然撞 75°C 限频墙，吞吐按限频后频率估算；bootloader 停留是该机
  最热状态，不要久置。满载受控实测（stress-ng+温度/频率曲线）**未核实**，无数据不编。
- Docker/轻服务+Tailscale 有同机**实测**先例；本地编译只适合小项目/增量，内核级全量走 CI；
  容器设 cpuset/memory limit，编译容器限 2 核留 SSH 余量。
- cmdline：不要 `cpuidle.off=1`；不要靠 `clk_ignore_unused` 掩盖问题；保留 lk2nd 正常路径。
  arttttt 现行 cmdline 原文**未核实**。
- CPU CONFIG 建议：`ARM64/SMP/ARCH_QCOM/CPU_FREQ/CPU_FREQ_GOV_SCHEDUTIL/
  CPU_FREQ_DEFAULT_GOV_SCHEDUTIL/ARM_QCOM_CPUFREQ_NVMEM/CPU_IDLE/CPU_IDLE_GOV_MENU/
  ARM_PSCI_CPUIDLE/QCOM_SMEM/QCOM_QFPROM/THERMAL/QCOM_TSENS/CPU_THERMAL` 全 =y，
  `LOCALVERSION="-msm8996"`。`ARM_PSCI_CPUIDLE_DOMAIN`（genpd 路径）与 arttttt 私有驱动二选一，
  不要混开未验证组合。

**CPU 分级：可用**（前提：带 cpuidle 修复分支 + 回移/验证 ACD + 定 bin 后压上限）。

---

## 2. 内核总线

### 2.1 版本线对比

| 线 | 状态 | 处置 |
|---|---|---|
| 6.12 LTS（arttttt op3t/6.12，6.12.95） | 支持到 2028-12-31；2026-12 同线最新约 6.12.122，6.12.95 已落后约 27 个 point | **基线**；先在 6.12 线内升最新 point |
| 6.19.5（msm8996-mainline） | 非 LTS，2026-04-22 EOL；LVS2 约束致 OP3T 挂死，删约束补丁后实测可启动，WiFi/功耗未长期验证 | 只作新主线探针，不作长期基线 |
| msm8996-mainline（GitLab） | 贴近主线 staging，未上游补丁/DTS 演进来源 | 参考/取补丁 |
| pmaports linux-postmarketos-qcom-msm8996 | 家族共用包；找到的 config 原文是 6.3.1 时代，现行逐项未核实；cpuidle 关闭不适合服务器 | 只作 config 起点，叠 fragment+断言 |
| OnePlusOSS QC8996_P_9.0 下游 3.18 | CAF msm-3.18 + OP 改动；无现代 cgroup v2/eBPF/overlay/nftables，安全补丁断供 | 只作寄存器/DTS 数值考古（lpm-levels、thermal 等） |
| CAF msm-3.18 / QLI | 8996 官方终身 3.18，CAF 线停更；QLI 无 8996 线 | 参考 |
| 第三方 ROM 4.4.302（LOS 22.2/A15） | 2026-11 非官方构建，4.4 移植内核+OOS blob 跑 Android 15，热点坏、单构建 | 旁证：老 blob 可被新用户态硬撑，但 bionic/HAL 借不进 glibc；无主线内核 Android ROM（ROM-HIGH-VERSION） |

### 2.2 补丁归属

- **只在 arttttt（未上游）**：vendor SMC idle state、cpuidle-msm8996.c 私有驱动、smp.c IPI 守卫、
  domain-idle-states DTS 与时序。作者自述未投递、entry/exit 一处写反未修。升级整组 rebase+重测 soak，
  **最大维护风险**。
- **已上游、6.12.95 不含、建议回移**：ACD 半频修复 `69ead47d…` 及同系列；LVS2 约束删除
  （2026-10-29 投稿，合入状态未核实，基线若含 `27880745470a` 必须带）。
- **已上游且 6.12 已含**：cpufreq-nvmem、clk-cpu-8996、OPP/thermal DTS、tsens、PSCI cpuidle 框架
  （缺的只是 config 打开+状态描述）。

### 2.3 Docker/Tailscale CONFIG 清单（建议集，须 CI 断言）

以下为最低集整理，**不代表现行分支已全开**，逐项以最终 .config 断言为准：

- cgroup v2/命名空间：`CGROUPS/MEMCG/BLK_CGROUP/CGROUP_SCHED/CFS_BANDWIDTH/CPUSETS/
  CGROUP_PIDS/CGROUP_FREEZER/CGROUP_DEVICE/CGROUP_BPF/NAMESPACES/NET_NS/PID_NS/IPC_NS/
  UTS_NS/USER_NS/KEYS/POSIX_MQUEUE`；Ubuntu 24.04 默认 unified hierarchy，不要加
  `systemd.unified_cgroup_hierarchy=0`。
- eBPF：`BPF/BPF_SYSCALL/BPF_JIT/CGROUP_BPF` =y，`NET_CLS_BPF/NET_ACT_BPF` =m
  （缺 BPF_SYSCALL 时 runc cgroup device 规则直接失败，有实案）。
- 存储：`OVERLAY_FS/EXT4_FS/F2FS_FS` =y（root 选 ext4 求稳）；`ZRAM=m`、`ZSWAP=y`
  （6 GB 建议 zram 1–2 GB）。
- 网络/nftables：`NETFILTER/NF_TABLES/NF_TABLES_INET/NFT_COMPAT/NF_CONNTRACK/NF_NAT/
  BRIDGE/BRIDGE_NETFILTER/VETH` =y，`VXLAN/IP_NF_FILTER/IP_NF_NAT` =m（Docker 走 iptables-nft 兼容层）。
- WireGuard/Tailscale：`WIREGUARD=m`、`TUN=y`（内核 WG 优于 userspace netstack 功耗/性能）。
- AppArmor：`SECURITY_APPARMOR/DEFAULT_SECURITY_APPARMOR/SECURITY` =y，cmdline
  `apparmor=1 security=apparmor`。
- 模块签名：自编建议 `MODULE_SIG/MODULE_SIG_ALL` 或关键驱动全 =y；保留模块必须保证
  `/lib/modules/$(uname -r)` 与 LOCALVERSION 一致，CI 断言 release 字符串。

### 2.4 CI 校验与升级路径（建议）

1. fragment 入仓 + merge_config 合并后断言脚本逐项 grep 最终 .config（含不应出现项），
   防 olddefconfig 静默丢符号（arttttt 已踩：跨版 config olddefconfig 丢约 450 符号且退出码 0）。
2. 产物指纹：release 字符串、initramfs 大小 ±5%、DTB 反编译抽查 idle-states/thermal/OPP。
3. 真机冒烟（刷入非 fastboot boot）：SSH、cpuidle usage 增长且 rejected 不涨、cluster/system
   计数增长、24 h 温度对比、升频吞吐测 ACD、Docker hello-world+overlay2+cgroup v2 控制器、
   Tailscale 内核 WG 接口。
4. 升级：6.12 线内升最新 point → 回移 ACD/LVS2 → rebase cpuidle 组 → soak；跨 6.18 LTS 前
   先在新主线验证 WiFi/UFS/USB gadget/cpuidle 三层计数。6.19 线已 EOL 不作基线。

**内核分级：可用**（6.12 LTS 基线 + 断言 + soak 纪律；维护风险集中在 cpuidle 补丁组）。

---

## 3. 基带 / modem

### 3.1 到底能到哪一步（分级）

| 级别 | 内容 | 判定 | 依据 |
|---|---|---|---|
| L1 | remoteproc 启动 MSS | 高概率可达 | DTS 已启用、驱动主线多年 |
| L2 | QRTR 枚举（qrtr-lookup 见服务） | 高概率可达 | GLINK/SMEM+QRTR 主线 |
| L3 | QMI 服务（DMS/NAS/UIM/WMS/WDS 控制面） | 中高，需 rmtfs 配合 | 同 SoC 小米 5 Partial |
| L4 | SIM 识别/注网/信号 | 中等，双卡 UIM 选卡是坑 | pmOS 有 uim-selection hack |
| L5 | 短信收发 | 中低，取决于承载（CS vs IMS） | 小米 5 Partial+hack，OP3T 无实测 |
| L6 | 蜂窝数据（有 netdev 且通流量） | **6.12 基本不通** | 数据面 IPA v2.5 未进主线 |
| L7 | IPA 硬件加速数据面 | 未进主线；2026-12 有补丁在审，未合入、未测 8996 | 见 §3.4 |

一句话：**控制面值得实验，数据面在 6.12 没有主线通路，别指望当 4G 备份上行。默认禁用、实验手动启用。**
OP3T 真机 L1–L5 任一级公开实测：无。

### 3.2 硬件与固件

- **转述**：骁龙 821 集成 X12 LTE modem，Cat.12 下行 600 Mbps/Cat.13 上行 150 Mbps，双卡双待 DSDS。
Hexagon 680 是 ADSP，modem 子系统 MSS 是另一颗 QDSP6 v5（驱动名 q6v5 由此来），勿混。
- **源码核实** DTS：`&mss_pil { firmware-name = "qcom/msm8996/oneplus3t/mba.mbn",
"qcom/msm8996/oneplus3t/modem.mbn"; status = "okay";}`。MBA=Modem Boot Authenticator，
MSS 自认证：AP 加载 MBA，MBA 校验/加载 modem.mbn（不走 TrustZone PAS，这正是 q6v5_mss
与 q6v5_pas 的区别）。固件为设备签名版，pmOS firmware-oneplus-oneplus3t 包内含，
源自 NON-HLOS 提取；modem.mbn 内含运营商 MCFG。
- **转述**：mpss reserved memory 约 98 MiB，**禁用 modem 也不回收**，除非改 DTS（不建议，
收益约 1.6% 内存且与其它 PIL 区相邻）。
- modem 不随 probe 自动启动，由 rmtfs -s 或写 remoteproc state 拉起——默认禁用天然成立：
不启用户态，modem 就躺着，零 RF、零看门狗风险。WiFi 是 PCIe QCA6174，不依赖 modem。

### 3.3 驱动 / CONFIG / 用户态

- **源码核实**：`drivers/remoteproc/qcom_q6v5_mss.c`，`CONFIG_QCOM_Q6V5_MSS`，依赖 SMEM、
GLINK_SMEM、SYSMON；8996 支持自 2017 年，DTS 节点 5.19 加入并在小米/DragonBoard 820c 启用。
linux-msm 状态页：MDSP/SLPI 5.19、ADSP 4.12、IPA=N/A。
- 建议 CONFIG（分支实际开关**未核实**，查 /proc/config.gz）：`QCOM_Q6V5_MSS/SMEM/
RPMSG_QCOM_GLINK_SMEM/QRTR/QCOM_SYSMON`。`CONFIG_QCOM_IPA` 只支持 v3+（SDM845 起）对 8996 无用；
`QCOM_BAM_DMUX` 是 8916/8974 世代，8996 数据面不是它。
- 传输分层：SMEM+GLINK → QRTR（AF_QIPCRTR，5.9 起 qrtr-ns 进内核）→ QMI 服务。
libqmi QRTR 后端自 1.26 起有（`qrtr://0`），Ubuntu modemmanager 包依赖 libqmi/libqrtr 现成。
- 三守护进程：**rmtfs 必需**（QRTR 远程文件系统服务 EFS modemst1/2/fsg/fsc，没有它 modem
启动中途停滞、40–60 秒看门狗复位；`-P` 按 GPT label、`-r` 只读、`-s` 顺带启动）；
**tqftpserv** 对 8996 modem 是否必需**未核实**（WCN3990 世代 WiFi PD 必需，8996 WiFi 不走
modem PD，大概率不依赖，装上无害）；**pd-mapper** 内核静态表是否含 8996 **未核实**，
实验时用户态一并起。noble 均有现成包（REPO-INVENTORY 已核）。
- 启动顺序：pd-mapper → tqftpserv → rmtfs（先 -r）→ 启动 MSS → qrtr-lookup 见服务 →
uim-selection → ModemManager。服务必须先于/同时于 modem 注册，否则等不到 rmtfs 看门狗复位。

### 3.4 IPA 数据面确切状态

- **源码核实**：8996 的 IPA 是 **v2.5**（32 位微控制器+BAM 传输），主线 IPA 驱动只支持 v3.0+。
- **源码核实**：2026-12-07 有 `[PATCH 00/16] net: ipa: ipa2 support` 在 lore 评审，
含 `qcom,msm8996-ipa` binding 但**没加 8996 DTS 节点**，实测机 sdm660 小米 clover；
截至 2026-12-17 未合入，更不在 6.12。追数据面=等合入/自带补丁栈+写 8996 IPA 节点+真机验证，
是内核开发活不是配置活。
- 小米 5 wiki 标 Mobile data=Partial 与无 IPA 之间机制**未核实**，不能外推 OP3T/Ubuntu。
Pixel marlin 主线 modem 实测未找到；arttttt 服务器仓无 modem 启用记录。

### 3.5 SIM / 短信 / VoLTE

- ModemManager 能做：SIM/PIN、注网/信号、短信（WMS）、bearer 控制面、飞行模式。
做不到：无 IPA 的实际数据流量、VoLTE。
- **转述**双卡坑：须先 QMI UIM 激活卡槽 primary GW session，否则 sim-missing；
pmOS 用 msm-modem-uim-selection 在 MM 前选槽，OP3T 实验预期要处理。
- VoLTE 做不了的原因：IMS 栈在 modem 固件里，AP 侧缺应答 QMI IMS Data 服务（service 770）
建 ims PDN 的一环；pmOS 解法 81voltd+qcom-imsd+q6voiced 主要在 SDM845 PoC，8996 无实测。
不要通话就整条 IMS 链不碰；连带影响：运营商若只走 IMS 送达短信，无 81voltd 收不到——
L5 只给中低的原因，短信实验收不到先怀疑承载而非 QMI。
- 第三方 ROM 对照：LOS 22.2/A15 自述 RIL 通话+数据可用、热点坏（ROM-HIGH-VERSION）——
那是 4.4 下游内核+Android RIL blob 的功劳，不可移植主线 Ubuntu。

### 3.6 分区、功耗、取舍与验收

| 项 | 用途 | 备注 |
|---|---|---|
| mba.mbn + modem.mbn | MSS 固件 | /lib/firmware，签名版不可换机 |
| NON-HLOS（modem 分区） | 固件来源含 MCFG | 只提取；确切 label 以 GPT 实查为准 |
| modemst1/2、fsg、fsc | EFS（IMEI/校准/NV） | rmtfs 服务对象；**先整份备份**，实验先只读/副本 |
| persist | 校准/DRM，modem 可能读 NV | 备份勿格式化；是否必需未核实 |

- 功耗：OP3T 主线 modem 开/关实测**无数据**。定性：注册待机有寻呼唤醒+QRTR 心跳，
估计增量几十到一两百 mW、发射 1 W 级（经验估计，须 A/B 实测）；固定成本 98 MiB reserved。
无数据面收益时开着只换短信可能+功耗+复位风险，性价比低。
- **默认禁用（基线）**：DTS 不动，不装 ModemManager、不启三守护、不写 remoteproc state。
**实验启用**仅当目标是短信/注网控制面；目标 4G 上行直接放弃等 ipa2。
- 实验验收按级设门（任一级失败即停）：前置备份 EFS 并校验哈希、放固件、查 CONFIG、装
qrtr-tools/rmtfs/tqftpserv/protection-domain-mapper/libqmi-utils/modemmanager；
L1 起服务→start→dmesg 无 fatal、静置 3 分钟过看门狗；L2 `qrtr-lookup` 见服务；
L3 `qmicli -d qrtr://0 --dms-get-imei` 与本机一致；L4 插卡 uim/nas 注网（处理选卡）；
L5 mmcli 双向短信并记录承载；L6 数据预期失败只记录不调试；功耗 A/B 各 1 小时；
回滚停 MM→stop→停守护，EFS 哈希与备份比对。

**基带分级：实验（控制面 L1–L5）/ 放弃（数据面 L6–L7、VoLTE）**。

---

## 4. GPU / 显示（启用加速口径）

> 用户追加「gpu 还是有用的，有些需要它加速」。本节按**默认启用 Adreno 530 + Venus、禁用显示通路**
> 评估。LIBRARIES.md「Mesa 不装」旧结论在本节 §4.7 给更正说明（不改该文件本身）。

### 4.1 Mesa / freedreno 现成包与 API 等级

- **包索引核实**：noble Mesa 发布版 24.0.5-1ubuntu1（arm64），noble-updates 已滚动到
25.2.8-0ubuntu0.24.04.x；arm64 有 `libgl1-mesa-dri`（含 freedreno `msm_dri.so`）、
`libegl-mesa0`、`libgles2`、`libgbm1`、`libdrm-freedreno1`、`mesa-vulkan-drivers`、
`mesa-opencl-icd`（universe）。A530 支持远早于 Mesa 24，24.0.5 对 GLES 已足够。
- **源码核实**（Mesa 官方文档）：freedreno 实现 **OpenGL ES 3.2、桌面 OpenGL 4.5**；
Turnip 是 Adreno **6xx** Vulkan 1.3，官方明说无移植 a5xx 计划——**A530 无 Vulkan**，
装 mesa-vulkan-drivers 最多得 llvmpipe。依赖 Vulkan 的加速（llama.cpp Vulkan、wgpu/WebGPU、
Vulkan Video）不要规划。
- **源码核实** Rusticl/OpenCL：freedreno Rusticl 于 Mesa 24.3 合并，测试/CI 为 a6xx+；
noble 24.0.5 早于 24.3，25.2.8 里 a530 不在范围；Mesa main 2026-08 才加 a530 OpenCL CI，
不在 noble 包。**noble 现成包下 A530 OpenCL 按不可用规划**；GPU 计算现实路径是
**GLES 3.1/3.2 compute shader**，或将来实验自编 Mesa main。
- **源码核实** headless：DRM render node（/dev/dri/renderD128）+ GBM + EGL surfaceless
离屏渲染，不需桌面/Xorg/compositor，kmscube offscreen 已验证此路径。
**未核实**：mdp/mdss 禁用后 render node 是否仍正常创建（理论 GPU 独立 device 不依赖 KMS）；
若 renderD128 不出现，回退保留 mdp/mdss okay、只关 DSI/PHY。
- A530 规格**转述**：821 版最高 652.8 MHz，GMEM 1 MB，数百 GFLOPS 量级（口径冲突不写死）。
VA-API 高通平台无驱动，视频走 V4L2。

| API | 状态 | 等级 |
|---|---|---|
| GLES 3.2 / GL 4.5（freedreno） | 主力加速面 | 源码核实 |
| GLES compute shader | 可用 | 源码核实 |
| EGL/GBM surfaceless 离屏 | 可用 | 源码核实 |
| Vulkan（Turnip） | 无，无移植计划 | 源码核实 |
| OpenCL（Rusticl，noble 包） | 按不可用规划 | 源码核实 |
| OpenCL（自编 Mesa main） | 实验 | 转述/未核实 |

### 4.2 固件四件套 + Venus

| 文件 | 作用 | 来源/再分发 |
|---|---|---|
| `qcom/a530_pm4.fw` | ME/PM4 命令流微控制器 | linux-firmware，可再分发 |
| `qcom/a530_pfp.fw` | PFP 预取解析器 | linux-firmware，可再分发 |
| `qcom/a530v3_gpmu.fw2` | GPMU 电源管理（注意准确名带 v3/.fw2） | linux-firmware，可再分发 |
| `qcom/msm8996/oneplus3t/a530_zap.mbn` | zap shader：退出 GPU secure mode | **设备签名专有 blob**，不在 linux-firmware 通用路径 |
| `qcom/msm8996/oneplus3t/venus.mbn` | Venus 编解码固件 | **设备专有 blob**，NON-HLOS 提取合成 |

- **源码核实** DTS：`&gpu { status="okay"; zap-shader { firmware-name=
"qcom/msm8996/oneplus3t/a530_zap.mbn";};}`，`&venus { firmware-name=
"qcom/msm8996/oneplus3t/venus.mbn"; status="okay";}`。
- zap 来源：pmOS firmware 包内文件源自 TheMuppets `a530_zap-pro.elf`（3T 用 -pro 版）改名；
linux-firmware 通用 zap 签名体系不同，**未核实**能否过 3T secure world，倾向不能替代。
再分发：zap/venus 专有，公开仓只放提取脚本、首启从本机分区提取/本地注入，不打包 blob
（与 board-2.bin 同原则）；pfp/pm4/gpmu 装 linux-firmware（或拆分包
linux-firmware-qualcomm-graphics，以 apt 源为准）。
- 首启提取：原厂 NON-HLOS/vendor 提取后放 `/lib/firmware/qcom/msm8996/oneplus3t/`；
GPU/Venus 固件首次 open 时才加载（limbo），rootfs 挂载后放置即可，不需进 initramfs。
- **缺 zap 后果（源码核实）**：不阻塞整机启动，阻塞 GPU 首次 open/hw_init；DTS 已声明 zap 时
缺文件 fallback 写 SECVID 可能触发 permission violation 甚至 crash。**启用 GPU 必须放对 zap，
不要裸启用。** 无后台无限重试，反复耗电只来自服务反复 open 失败刷日志。

### 4.3 devfreq / IOMMU / msm DRM / DTS / CONFIG

- **源码核实** GPU 节点 `gpu@b00000`，compatible `qcom,adreno-530.2`，OPP 133/214/315/401.8/
510/560/624 MHz，8996Pro 加 652.8（仅 bin0）；自家 speed bin **未核实**，以 devfreq 表为准。
devfreq simple_ondemand（upthreshold 50、polling 50 ms），初始 suspended 随 runtime PM 启停；
GPU 已注册 thermal cooling device。
- **源码核实** SMMU-v2 多个：adreno_smmu（GPU 必留）、mdp_smmu（显示）、venus_smmu（勿误关）。
`CONFIG_DRM_MSM` 依赖 IOMMU 并 select IOMMU_IO_PGTABLE；freedreno buffer 经 GEM+SMMU 隔离。
8998 前 IOMMU 被 TZ/hypervisor 介导，纯 CPU/Docker 不依赖，GPU/Venus 依赖。
- **源码核实** CONFIG：`DRM_MSM` 无独立 GPU 开关（Adreno 随之编入；`DRM_MSM_GPU_SUDO` 生产勿开）；
`DRM_MSM_MDP5/DRM_MSM_DSI/DRM_MSM_DSI_14NM_PHY` 显示相关，编了节点 disabled 即不 probe，
保留作回退；Venus 需 `VIDEO_QCOM_VENUS`；devfreq 需 `DEVFREQ_GOV_SIMPLE_ONDEMAND`。
- 显示通路 MDSS+MDP5+DSI0+14nm PHY；主线 DTS mdp/mdss/dsi/phy okay 但**无 panel 节点**，
点不了屏、无 fbcon 救援价值。面板 s6e3fa3/s6e3fa5 只有下游 dtsi，主线无 panel compatible；
pmOS 靠 kernel variant 子包区分。无头全部禁用零损失。
- 推荐 DTS：`&gpu okay`、`&venus okay`（主线默认已 okay，保持 firmware-name）；
`&mdp/&mdss/&mdss_dsi0/&mdss_dsi0_phy disabled`。

### 4.4 加速场景逐项

| 场景 | 判定 | 说明 |
|---|---|---|
| ffmpeg/GStreamer 硬解 | ✅ 真能（Venus） | V4L2 M2M stateful，h264/hevc/vp9_v4l2m2m；同 8996 的 DragonBoard 820c 已验证解码多格式；GStreamer v4l2h264dec 等。VA-API 不可用、Jellyfin 无高通硬转码官方支持、ffmpeg CLI 直连 Venus 有挂死个案，本机未核实 |
| ffmpeg/GStreamer 硬编 | ✅ 真能（Venus） | h264_v4l2m2m 编码 820c 已验证；HEVC encode 固件是否开放未核实，以 `v4l2-ctl --list-formats-out` 为准；量级 4K30、H.264/H.265/VP8/VP9 |
| GL 离屏渲染/合成 | ✅ 真能 | EGL surfaceless+GLES：服务端渲染、瓦片、图表、shader 视频滤镜、wlroots headless 合成。A530 本体最实在加速面 |
| 视频转码流水线 | ✅ 真能（组合） | Venus 解码→GLES shader 处理→Venus 编码，CPU 只调度。最值得做的管线 |
| 图片/缩略图 | ⚠️ CPU 更快 | libvips/Pillow 无 GPU 路径，瓶颈编解码；GPU resize 付上传/回读，小图必输 |
| 浏览器/WebGL | ⚠️ 理论 | headless Chromium 默认关 GPU/SwiftShader，需参数+render node 才可能 freedreno WebGL2；WebGPU 依赖 Vulkan 不可用；普通抓取 CPU 足够 |
| AI 推理 | ⚠️ 理论，现 CPU 更快 | llama.cpp Adreno 路径 OpenCL/Vulkan 在 noble+a530 均不可用；LLM/embedding 按 Kryo NEON 规划。Rusticl a530 成熟后重评小模型 |
| 密码学/哈希 | ⚠️ 理论 | hashcat 依赖 OpenCL 不可用；GLES compute 自写无现成工具；TLS/文件哈希 CPU 加密扩展更快 |
| 远程桌面/串流 | ⚠️ 编码真能、整链理论 | Venus H.264 可做编码器；Sunshine 上游无 V4L2 编码（未合并 PR）；无 KMS scanout 需虚拟显示拼链。可实验非开箱 |

### 4.5 功耗代价与空闲低功耗配置

- 空闲**机制源码核实、数值未核实**：无 job 时 runtime suspend、GPU_GDSC 门控、时钟关、
devfreq 不轮询；没人 open render node 连固件都不加载。启用不用增量预计很小，
但无 OP3T 主线开/关 GPU 的 mW 实测，不编数字。禁用省的主要是确定性不是电量。
- 负载**转述**：GPU 满载与 CPU 共享热预算和电源域投票，抢热互压频率；持续转码/渲染
建议 devfreq `max_freq` 限 510/560 MHz 换热稳定（真机验证后定）。
- 与 cpuidle 关系**推论**：GPU runtime suspend 不阻止 CPU 深 idle；频繁小 job 唤醒 CPU
破坏深 idle，devfreq 50 ms 轮询也是唤醒源。批处理、大 job、低唤醒频率是功耗关键；
job 后尽快回 suspend，不要常驻进程占 context 空转。
- 默认配置：DTS 如 §4.3；不装桌面/compositor 常驻，批处理按需 open；devfreq 保持默认；
runtime PM `power/control=auto` 不要设 on；Venus 不用不 open /dev/video*。

### 4.6 包与验收命令（只写命令）

```bash
sudo apt install libgl1-mesa-dri libegl-mesa0 libegl1 libgles2 libgbm1 \
mesa-utils mesa-utils-extra kmscube \
linux-firmware ffmpeg v4l-utils gstreamer1.0-tools gstreamer1.0-plugins-good
# 不装 mesa-vulkan-drivers（A530 无 Turnip）；实验 OpenCL 才装 mesa-opencl-icd clinfo（预期无设备）
ls -l /lib/firmware/qcom/a530_pm4.fw /lib/firmware/qcom/a530_pfp.fw /lib/firmware/qcom/a530v3_gpmu.fw2
ls -l /lib/firmware/qcom/msm8996/oneplus3t/a530_zap.mbn /lib/firmware/qcom/msm8996/oneplus3t/venus.mbn
apt policy libgl1-mesa-dri libegl-mesa0
ls -l /dev/dri/; dmesg | grep -iE 'msm|adreno|venus|zap|firmware'
eglinfo -B; es2_info | head -n 30
vulkaninfo --summary # 预期只有 llvmpipe/无设备，确认无 Turnip
clinfo -l # 预期无 Adreno 设备（noble 包）
cat /sys/class/devfreq/*/available_frequencies /sys/class/devfreq/*/governor /sys/class/devfreq/*/cur_freq
cat /sys/bus/platform/devices/b00000.gpu/power/runtime_status
v4l2-ctl --list-devices; v4l2-ctl -d /dev/video0 --list-formats-out; v4l2-ctl -d /dev/video1 --list-formats-out
ffmpeg -hide_banner -decoders | grep v4l2m2m; ffmpeg -hide_banner -encoders | grep v4l2m2m
ffmpeg -hide_banner -c:v h264_v4l2m2m -i test.mp4 -f null -
ffmpeg -hide_banner -f lavfi -i testsrc2=size=1920x1080:rate=30 -t 10 -c:v h264_v4l2m2m -f null -
gst-inspect-1.0 | grep -E 'v4l2.*(dec|enc)'
```

### 4.7 LIBRARIES.md 更正说明（不改该文件）

1. 「Mesa 默认不装」→ **装 Mesa 最小包集**（libgl1-mesa-dri/libegl-mesa0/libgles2/libgbm1），
freedreno GLES 3.2/GL 4.5 离屏加速；不装桌面、不装 mesa-vulkan-drivers。
2. 「GPU 无用/建议禁用」类表述 → GPU 默认启用（空闲 runtime PM 门控），显示四节点禁用；
加速面 GLES 离屏/compute + Venus 编解码。
3. 视频编解码若归到 GPU → 更正为独立 Venus 块、V4L2 M2M、需 venus.mbn，与 Mesa 无关。
4. OpenCL 若写可用、gpmu 若写 `a530_gpmu.fw` → 更正为 noble 下 A530 OpenCL 不可用、
gpmu 为 `a530v3_gpmu.fw2`。
5. 固件清单补四件套+venus.mbn 路径与再分发边界（zap/venus 专有 blob 首启提取）。

**GPU 分级：启用（加速）**；Venus 启用；显示放弃；Vulkan/OpenCL 放弃（noble 包）/实验（自编 Mesa）。

---

## 5. 同级核心子系统

总判断：服务器命门只有 **RPM/GLINK、PCIe QCA6174、UFS、PMIC 充电链**；
ADSP/SLPI/modem/venus 不启动不拖累 WiFi/充电/CPU 待机（无反例证据），无头可关（venus 按 §4 启用加速）。

| 子系统 | 驱动/CONFIG | DTS/固件 | 状态一句话 | 分级 |
|---|---|---|---|---|
| ADSP | qcom_q6v5_pas / QCOM_Q6V5_PAS | adsp_pil pas_id=1；adsp.mbn | 主线 4.12，管音频 Q6ASM/AFE，无头可关 | 降级（不需要） |
| SLPI/SSC | qcom_q6v5_pas | slpi_pil pas_id=12；slpi.mbn | 主线 5.19，传感器独占 SLPI 总线 AP 直达不了，无 registry 服务端也用不了 | 放弃 |
| CDSP | — | — | **8996 没有 CDSP**（SDM845 起才有），Hexagon 680 只有 ADSP+SLPI | 放弃（不存在） |
| Modem/MPSS | qcom_q6v5_mss | mss_pil；mba+modem.mbn | 见 §3，默认禁用 | 实验/放弃 |
| Venus | venus-core / VIDEO_QCOM_VENUS | &venus okay；venus.mbn | 主线 5.4 V4L2 M2M，见 §4 | 启用（加速） |
| WLAN QCA6174 | ath10k_pci / ATH10K_PCI，qcom-pcie | &pcie0 okay，wlan_en=PM8994 GPIO8；firmware-6+定制 board-2 | 主线 4.18，须 pcie_aspm=off pci=nomsi | 可用（命门） |
| 蓝牙 QCA6174 | hci_uart+btqca | blsp1_uart2 子节点 qcom,qca6174-bt；rampatch/nvm 文件名未核实 | 与 WiFi 同 combo 共电源，不用别拉起 | 降级 |
| UFS | ufs-qcom / SCSI_UFS_QCOM，phy-qcom-ufs | &ufshc/&ufsphy okay | 主线 4.18，UFS 2.0，注意 4Kn | 可用（命门） |
| USB/gadget | dwc3-qcom / USB_DWC3_QCOM，configfs | &usb3 okay 但只挂 USB2 PHY、限 high-speed | SoC 有 USB3 整机只给 USB2 Type-C；gadget 网卡可用 | 降级（USB2） |
| FUSB301 | 主线无驱动（FUSB302 是另一颗） | common DTS 无节点 | autonomous CC 硬件自理角色，Linux 拿不到角色事件，OTG 靠 extcon/手动 | 降级 |
| PMIC/充电/电量计 | qcom-smbchg，bq27541 / BATTERY_BQ27XXX | pm8994/pmi8994/pmi8996 dtsi，fuel-gauge@55 | input_current_limit 浮充已实测；Dash 快充无主线 | 可用（命门） |
| TSENS thermal | qcom_tsens / QCOM_TSENS | thermal-sensor@4a9000 | 主线 4.8；LMH 空白无硬件限流，靠 trip+cooling | 降级 |
| TrustZone/QSEE | qcom_scm / QCOM_SCM | firmware/scm | PAS 认证/PSCI 走它；不通则远程处理器起不来，CPU/WiFi/UFS 不受影响 | 可用（隐形命门） |
| RPM/GLINK/SMEM | glink_rpm / RPMSG_QCOM_GLINK_RPM，SMEM | rpm-glink/rpm_requests 下挂 regulators | **全机命门**：时钟/稳压器投票全走它，不通 UFS 都起不来 | 可用（命门） |
| 时钟/稳压器 | gcc-msm8996、clk-smd-rpm、regulator-qcom-smd/spmi | rpmcc、rpm-pm8994-regulators | GCC 4.6/RPMCC 4.15；CPU 电压主线不调 | 降级 |
| IOMMU | arm-smmu+qcom / ARM_SMMU_QCOM | msm8996-smmu-v2 多节点 | GPU/Venus 依赖，纯 CPU/Docker 不依赖 | 降级 |
| Watchdog | qcom-wdt / QCOM_WDT | common DTS 无节点，状态页空白，启用未核实 | 按无狗设计，systemd watchdog 防不了内核挂死 | 实验/未核实 |
| RTC | rtc-pm8xxx / RTC_DRV_PM8XXX | PM8994 内节点 | 靠电池维持，是否可写未核实，NTP 兜底 | 可用（降级） |

### 相互依赖

- **RPM 不响应=全面拖累**：regulator/clk probe 失败或投票超时，先于功耗问题暴露。
- **SCM 不通**只拖远程处理器认证与 PSCI idle；固件缺失只让该 remoteproc 启动失败不连坐。
- modem+ADSP 同时上电崩溃案例**未找到**；无头两个都不启问题自动消失。
- SLPI 与音频弱耦合：音频 APR 在 ADSP，SLPI 崩只灭传感器，互不拖 CPU/WiFi。
- WiFi 拖累链：PCIe 不 train 则 ath10k 无设备；蓝牙同 combo，WiFi 电源没起 BT 也超时；
BT 单关不影响 WiFi。
- 充电不依赖远程处理器：AP 挂死时 PMIC 按最后 input_current_limit 供电——浮充回路失效
是最危险模式（悄悄充满或放空），守护服务须有外部监控。
- 重启拖累主因是 cpuidle 参数（min-residency 太小、bit30 乱设致 PS_HOLD 复位且 pstore 不存活），
不是远程处理器。

---

## 6. 功耗与稳定性总账

同机型实测锚点（pmOS+Docker+Tailscale，WiFi 在线，无风扇）：修 cpuidle 前日均 65.2–68.1°C、
拔电单点约 2.3 W；per-core idle 后日均 46.0–47.9°C、放电均值约 1.32 W；cluster/system 后
日均 **43.3°C**、最低 40.3°C（该阶段未测瓦数）。电池温度当时 24.7°C，热在 SoC 不在电池。

| 状态 | 温度预期 | 功耗预期 | 证据 |
|---|---|---|---|
| 待机（WiFi 在线、Docker 空载、cpuidle 全开） | 日均约 43°C，峰 <57°C | ≤1.32 W（全开后应更低，未测） | 实测温度/转述瓦数上界 |
| WiFi 在线但 cpuidle 未修 | 日均 65–68°C | 约 2.3 W | 实测 |
| Docker 空载增量 | 同量级 | 估计 <0.2 W | 未核实推算 |
| 满载编译（4 核持续） | 冲 75°C trip 降频，峰 75–90°C | 估计 4–6 W | 未核实推算 |
| GPU/Venus 启用空闲 | 同待机 | 增量预计小，无 mW 实测 | 机制源码/数值未核实 |
| GPU/Venus 持续负载 | 与 CPU 共享热预算，互压频率 | 未测，建议限频 510/560 MHz | 转述+推论 |

- **suspend 禁用**：服务器常在线；MPM 唤醒握手主线没有，system collapse 靠固件兜底能醒
不等于 suspend-to-RAM 能醒；ath10k/dwc3/UFS resume 无长期验证，醒不来只能拔电。
cpuidle 已拿大部分收益（43°C/≤1.3 W），不赌 suspend。镜像 mask sleep/suspend targets
+ WiFi powersave=2（PITFALLS 2.9）。
- **watchdog 兜底**：硬件狗未核实按无狗；顺序 systemd RuntimeWatchdogSec（若 /dev/watchdog 存在）
→ 外部探活告警 → 智能插座断电重启。PMIC warm-reset 原因寄存器可区分复位类型，复位后先读。
- **长期常开**：50% SOC 浮充正确（满电老化约 4 倍于 40–60%，温度每 +10°C 约翻倍），
前提电池本体温度低；环境热/散热差时电池 >35–45°C 老化加速鼓包风险升。浮充回路单点
失效最危险，须监控 SOC 漂移与守护服务存活。2016 老电池上线前查鼓包。
- **24 h 验收**：零复位、日均 ≤50°C/峰 ≤65°C、SOC 45–55% 且电池电流均值≈0、电池 ≤35°C、
WiFi/Tailscale 零掉线、cpuidle 最深驻留 ≥80%、dmesg 无新增 remoteproc/ath10k/UFS 错误。
- **7 天验收**：同上且 SOC 漂移 ≤5%、无 thermal trip 记录、无文件系统错误、容器零异常重启、
可选短时拔电采样 ≤1.5 W。

采集命令（只写命令，不执行刷机）：

```bash
uptime; uname -a; cat /proc/cmdline
zgrep -E 'CONFIG_(ARM_PSCI_CPUIDLE|ARM_QCOM_CPUFREQ_NVMEM|QCOM_Q6V5_MSS|QCOM_Q6V5_PAS|VIDEO_QCOM_VENUS|ATH10K_PCI|SCSI_UFS_QCOM|USB_DWC3_QCOM|QCOM_TSENS|QCOM_WDT|RTC_DRV_PM8XXX|DRM_MSM|WIREGUARD|OVERLAY_FS|BPF_SYSCALL)=' /proc/config.gz
for r in /sys/class/remoteproc/*; do echo "$r $(cat $r/name) $(cat $r/state)"; done
ls /dev/watchdog* /sys/class/watchdog/ 2>/dev/null
for z in /sys/class/thermal/thermal_zone*; do echo "$z $(cat $z/type) $(cat $z/temp)"; done
for p in /sys/class/power_supply/*; do echo "== $p"; grep -H. $p/{capacity,current_now,voltage_now,temp,status,online,input_current_limit} 2>/dev/null; done
for c in /sys/devices/system/cpu/cpu[0-9]*/cpuidle/state*; do echo "$c $(cat $c/name) usage=$(cat $c/usage) time=$(cat $c/time) rejected=$(cat $c/rejected 2>/dev/null)"; done
cat /sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq /sys/devices/system/cpu/cpu*/cpufreq/scaling_max_freq
iw dev wlan0 link; iw dev wlan0 get power_save; ip -s link show wlan0
lsblk -o NAME,SIZE,DISC-GRAN; cat /sys/block/sd*/queue/hw_sector_size 2>/dev/null
dmesg | grep -iE 'remoteproc|ath10k|pcie|ufs|dwc3|smbchg|bq27541|tsens|thermal|watchdog|rpm|glink|adreno|venus' | tail -n 100
journalctl -b -p warning --no-pager | tail -n 100
docker ps -a; docker stats --no-stream; tailscale status
cat /sys/class/rtc/rtc0/{date,time} 2>/dev/null; timedatectl
```

---

## 7. 决策表

| 子系统 | 处置 | 理由 | 改变结论所需证据 |
|---|---|---|---|
| CPU cpufreq | 启用（schedutil+压上限） | 主线齐全，bin 决定上限 | 本机 bin 与热实测后调上限 |
| CPU cpuidle | 启用（arttttt 三层） | 待机功耗命门，实测 43.3°C | 分支 diff 核实+soak 复现；上游化后切上游 |
| ACD 修复 | 回移/验证 | 无声半速 | 分支已含的证据或吞吐实测正常 |
| 内核基线 | 6.12 LTS | 支持到 2028，6.19 已 EOL | 6.18 LTS 上 WiFi/UFS/cpuidle 全验证 |
| 基带控制面 | 实验启用 | L1–L5 高概率，短信可能 | 真机 L1–L5 实测+功耗 A/B |
| 基带数据面/IPA | 放弃 | IPA v2.5 未进主线 | ipa2 合入+8996 节点+真机通流量 |
| VoLTE/IMS | 放弃 | AP 侧 IMS 应答缺失，8996 无实测 | 81voltd 类在 8996 实测注册 |
| **GPU Adreno 530** | **启用（加速）** | GLES 离屏/compute 真能，空闲门控 | eglinfo 失败/zap crash 无解，或空闲增量 >100 mW 实测 → 降按需/禁用 |
| Venus 编解码 | 启用（加速） | V4L2 M2M 硬编硬解最值钱 | 本机 h264_v4l2m2m 挂死且 GStreamer 同失败 → 降实验 |
| 显示 MDP/DSI/面板 | 禁用 | 无 panel 节点、屏坏、无救援价值 | 换屏+主线 panel 驱动出现 |
| Vulkan/OpenCL | 放弃（noble）/实验（自编） | Turnip 无 a5xx，Rusticl a530 不在包 | clinfo 见设备且推理跑通 |
| ADSP/SLPI | 禁用 | 音频/传感器不需要，不拖累 | 出现音频/传感器需求且 UCM/registry 通 |
| WLAN/蓝牙 | WiFi 启用，蓝牙默认关 | WiFi 命门，蓝牙无头无用 | 蓝牙固件文件名实机确认后可选 |
| UFS/USB gadget | 启用 | 存储与救援通道命门 | — |
| 充电/电量计 | 启用+闭环浮充 | 常开命门 | 本机充电/限流实测（刷机后第一验收） |
| Thermal | 启用+用户态提前降载 | 无 LMH，trip 偏高 | 本机 trip/cooling 实测后调阈值 |
| Watchdog | 实验/按无狗 | 节点启用未核实 | /dev/watchdog 存在且超时复位实测 |
| Suspend | 禁用 | 常在线+resume 未验证 | MPM 握手+全设备 resume 长测 |
| RTC | 启用+NTP/fake-hwclock | 时钟死锁防护 | 断电保持实测 |

给四方的问题（8 条）：

1. arttttt op3t/6.12 顶端 diff 与文章 cpuidle 三层形态是否一致、cluster/system 默认开否？谁拉分支核实？
2. ACD 修复回移到 6.12 的方式：cherry-pick `69ead47d…` 全系列还是只取 [05/10]？吞吐验收脚本怎么写？
3. CPU 上限压法：power 1593.6 / perf 1900.8 起步是否过保守？以什么温度/吞吐判据放开？
4. GPU+Venus 默认启用下，zap/venus 首启提取脚本与 board-2.bin 提取能否合并一条流水线？提取失败降级策略？
5. mdp/mdss 禁用后 renderD128 是否正常——先按禁用刷还是先保留验证再关？
6. 基带实验是否排进首版后里程碑？短信目标是否值得 EFS 只读实验的复位风险？
7. thermal 用户态提前降载阈值（CPU/电池温度、降频档位）与浮充限流曲线怎么定？
8. watchdog 无狗兜底选外部探活+智能插座，还是先查 DTS 节点尝试启用 qcom-wdt？

---

## 8. 来源 URL

CPU/内核：
- https://linux-msm.github.io/mainline-status/soc/msm8996
- https://www.cybersecurity-now.co.uk/article/330218/how-i-fixed-power-management-on-a-mainline-oneplus3t
- https://hackernoon.com/how-i-turned-a-oneplus-3t-into-a-postmarketos-home-server
- https://github.com/arttttt/linux-op3t
- https://nxr.netbsd.org/xref/src/sys/external/gpl2/dts/dist/arch/arm64/boot/dts/qcom/msm8996pro.dtsi
- https://lore.kernel.org/linux-clk/c3ac769f-59be-408a-81c8-9d6a2693d3f2@oss.qualcomm.com/
- https://lkml.indiana.edu/2611.1/01060.html
- https://lists.openwall.net/linux-kernel/2026/10/29/2278
- https://endoflife.date/linux
- https://ayakael.net/forge/pmaports/raw/commit/9731827819dfbe8ffbf6ec6bcbf896b241115762/device/community/linux-postmarketos-qcom-msm8996/config-postmarketos-qcom-msm8996.aarch64
- https://www.notebookcheck.net/Qualcomm-Snapdragon-821-MSM8996-Pro-SoC.180683.0.html

基带：
- https://lore.kernel.org/linux-arm-msm/20180924234526.22916-1-bjorn.andersson@linaro.org/T/
- https://pkgs.nura.eco/contents?name=firmware-oneplus-oneplus3t&repo=postmarketos&branch=v25.06&arch=aarch64
- https://lore.kernel.org/lkml/8c26d851-0ae7-466e-9e89-3b54b0559b0a@ieee.org/T/
- https://lists.openwall.net/netdev/2026/12/07/467
- https://moritz.ddns.berlin/kiwix/content/wiki.nura.eco_en_all_maxi_2026-10/Xiaomi_Mi_5_(xiaomi-gemini)
- https://manpages.debian.org/unstable/81voltd/81voltd.1.en.html
- https://www.openimsd.de/pages/architecture.html
- https://packages.ubuntu.com/fi/questing/net/modemmanager
- https://lwn.net/Articles/971021/

GPU/Venus：
- https://docs.mesa3d.org/drivers/freedreno.html
- https://packages.ubuntu.com/noble/libgl1-mesa-dri
- https://launchpad.net/ubuntu/noble/+source/mesa
- https://www.phoronix.com/news/Freedreno-Rusticl-Mesa-24.3
- https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/30835
- https://kernel.googlesource.com/pub/scm/linux/kernel/git/firmware/linux-firmware/+/56bb432a65bce10ff415231c3cdbf50cc81c03a6/qcom/
- https://nxr.netbsd.org/xref/src/sys/external/gpl2/dts/dist/arch/arm64/boot/dts/qcom/msm8996-oneplus3t.dts
- https://nxr.netbsd.org/xref/src/sys/external/gpl2/dts/dist/arch/arm64/boot/dts/qcom/msm8996-oneplus-common.dtsi
- https://lore.kernel.org/linux-arm-msm/20220724140421.1933004-1-dmitry.baryshkov@linaro.org/T/
- https://ffmpeg.org/pipermail/ffmpeg-devel/2017-September/216201.html
- https://lwn.net/Articles/713849/
- https://www.notebookcheck.net/Qualcomm-Adreno-530.156189.0.html

同级子系统/功耗：
- https://emainline.gitlab.io/2021/10/06/Unlocking_SSC_P1.html
- https://lore.kernel.org/linux-arm-kernel/20180525040246.12104-1-bjorn.andersson@linaro.org/T/
- https://www.oneplus.com/my/3t/specs
- https://www.kernel.org/doc/Documentation/devicetree/bindings/iommu/arm%2Csmmu.txt

本地配套：RESEARCH.md、PITFALLS.md、REPO-INVENTORY.md、LIBRARIES.md、ROM-HIGH-VERSION.md
（同目录；ROM 高版本结论：LOS 22.2/A15 靠 4.4 下游内核+blob，HAL 借不进 glibc，无主线 Android ROM）。
