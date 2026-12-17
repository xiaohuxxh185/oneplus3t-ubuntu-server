# 别人自编译 Ubuntu/Debian 类原生系统 — 案例与坑清单

> 用途：补 RESEARCH.md 之外「其他机型/其他人自编译的案例与坑」，供四方评审（Groq/Gemini/Hermes/Vibe）与构建脚本定稿。
> 用户强调：先看别人自编译的参考、注意哪些问题、有哪些坑；高通闭源驱动是硬墙。
> 调研日期 2026-12-17。标注：作者真机记录；wiki/论坛/媒体汇总；无案例、机理推断。
> 影响等级针对本项目：一加 3T（msm8996）无头 Ubuntu Server，主线内核 + Ubuntu 24.04 arm64 + systemd + SSH + Docker + Tailscale，lk2nd 引导，GitHub Actions 编译。
> 仓库清单与闭源驱动矩阵在 REPO-INVENTORY.md（另一路），本文只报案例、翻车与绕法，不重复盘仓。

## 0. 一句话结论

3T 是少数「无头需求全在主线已通区」的机型：CPU/内存/UFS/WiFi/USB 网卡/SSH/Docker 都有同机型或同族实测先例；闭源墙（相机/指纹/modem/传感器/GPU/快充）无头场景全部可放弃绕开。真正决定成败的致命坑只有一小撮：**WiFi 定制 board-2.bin、内核版本锁定与 LOCALVERSION、4Kn 扇区、fastboot 假成功、initramfs/boot 容量、cpuidle 功耗、电池浮充、禁 suspend/WiFi 省电**。AI 能加速脚本/DTS/编译循环，解决不了 TEE/IMS/ISP 类硬墙，也替代不了真机日志。

---

## 1. 案例速览表

| # | 机型/SoC | 系统/方法 | 结果 | 来源 |
|---|---|---|---|---|
| 1 | 一加 3T / msm8996 | postmarketOS 主线 6.12.10 + lk2nd + Docker + Tailscale，电池浮充 50% | 无头服务器跑通（Telegram bot+Portainer），空闲 CPU 0%、尖峰 6–8% | https://hackernoon.com/how-i-turned-a-oneplus-3t-into-a-postmarketos-home-server |
| 2 | 一加 3T / msm8996 | pmOS 最新版内核 6.19.5 | 卡 lk2nd splash、initramfs 前挂死，无 USB 网卡无串口；退回旧版才开机 | 同上 |
| 3 | 红米 Note 4X mido / msm8953 | 自编译主线内核（抄 pmOS config）+ lk2nd extlinux + Ubuntu 26.04 rootfs | 装上能亮、GNOME 可用；相机放弃、WiFi 未给连通日志、无长期稳定性数据 | https://ratizux.github.io/2026/04/21/1.html |
| 4 | 一加 6/6T / sdm845 | Mobian（Debian 系主线）bootimg + 单 ext4 占 userdata + droid-juicer 首启提取固件 | WiFi/相机/扬声器测过；suspend 多方面损坏、通话不可靠 | https://wiki.debian.org/InstallingDebianOn/OnePlus/OnePlus6 |
| 5 | 一加 6 / sdm845 | 先 pmOS（musl）后改 Mobian Debian 13 glibc | musl 兼容差放弃 pmOS；Mobian 息屏 WiFi/SSH 稳定（禁 suspend+关 WiFi 省电后） | https://github.com/SZYTree0312/oneplus6-flash-journal |
| 6 | 红米 Note 5 whyred / sdm660 | pmOS edge 主线自编内核 + 降满充电压 4.408→4.082V，7×24 内网服务器 | SSH 通、systemd 无 failed；充电停充循环物理跑不起来、rmmod 充电驱动触发 use-after-free 假死 | https://github.com/superfreazy/whyred-linux |
| 7 | 小米 5 gemini / msm8996 | Nura（原 postmarketOS）testing，内核 6.19.5 | USB 网络/WiFi/蓝牙/3D Works，但 WiFi 不稳定信号差；相机/GPS/传感器 Broken | https://moritz.ddns.berlin/kiwix/content/wiki.nura.eco_en_all_maxi_2026-10/Xiaomi_Mi_5_(xiaomi-gemini) |
| 8 | 小米 Note 2 scorpio / msm8996Pro | Nura testing，内核 6.19.5，同族文档最完整 | WiFi/USB/UFS Works；modem+ADSP 同时上电曾整机崩溃（MR 修复）；指纹/移动数据/通话 Broken | https://moritz.ddns.berlin/kiwix/content/wiki.nura.eco_en_all_maxi_2026-10/Xiaomi_Mi_Note_2_(xiaomi-scorpio) |
| 9 | 小米 5 / msm8996 | 个人项目主线 7.0 + Ubuntu 26.04 arm64，固件本机提取不进仓 | 宣称 ath10k WiFi、freedreno 可用 | https://github.com/huabin1010/gemini-mainline-linux |
| 10 | Pixel/XL marlin / msm8996Pro、索尼 XZ kagura / msm8996 | Nura 主线 | not booting，内核能编但启动 panic；有 DTS ≠ 能启动 | https://moritz.ddns.berlin/kiwix/content/wiki.nura.eco_en_all_maxi_2026-10/Google_Pixel_(google-pixel) |
| 11 | 小米平板 6 Pro / sm8450 | AI 辅助移植：社区 sm8450-mainline + 厂商源码补板级适配，Ubuntu 26.04+GNOME | 约一个月、145 亿 token；显示/触控/GPU/WiFi/蓝牙通；相机/麦克风/快充不支持、suspend/USB 部分支持 | https://yzddmr6.com/posts/xiaomipad-6pro-linux/ |
| 12 | 小米 6 / sdm835 | 2022 年 pmOS 跑 Docker | 跑出 Hello from Docker；后来上游包更新屏幕卡死，维护者弃坑，机器卖掉 | 同上（作者自述前史） |
| 13 | 小米 12S Ultra thor / sm8450 | 主线 7.2.10 + 自研 DTS/面板驱动 + Ubuntu 26.04，fork 同 SoC 姊妹机成果 | 宣称 GPU/WiFi/5G/VoLTE/相机/深睡全通 | https://github.com/xlisp/thor-install-ubuntu-full |
| 14 | 红米 K40 alioth | pmbootstrap 自编 pmOS+Phosh（testing 级第三方仓） | 开机连 WiFi；未报长期稳定性/Docker/发热 | https://www.nodeseek.com/post-888018-1 |
| 15 | CMF Phone 1 | 刷 pmOS | 设备页绿格多但 WiFi/蓝牙/硬件加速全坏，放弃原生退回安卓+Termux | https://nowletus.com/news/my-server-is-a-phone-now-now9153.html |
| 16 | 乐视 X620 / MT6797 | 保留原厂 3.18 下游内核 + 自建 Alpine rootfs | USB 网卡+WiFi 双路 SSH；fastboot 触发自动回锁、熵不足 SSH 卡死装 haveged 解 | https://www.vgover.com/news/246042 |
| 17 | Poco F1 / sdm845 | Droidian（Halium） | 内核锁死原厂 4.9.2、Debian 10，维护者因 Mobian 已支持停更；作者结论「不如刷 Mobian」 | https://ivonblog.com/en-us/posts/droidian-xiaomi-poco-f1/ |
| 18 | 红米 Note 7 | Droidian（Halium） | Docker 不可用、rootless Podman hello-world 都跑不起来，作者放弃 Droidian | https://blog.ctms.me/posts/2023-11-14-droidian-flop/ |
| 19 | 一加 3/3T | Droidian 官方（Halium 9/Android 9 基线，须 treblize） | 相机不能用、全盘加密不可用、Waydroid 因内核缺 veth 不可用 | https://github.com/droidian-images/droidian/releases |
| 20 | 一加 3/3T | Ubuntu Touch Halium 7.1 / Halium 9 GSI | 通话/短信/4G 可用，但指纹缺失（7.1）、3T 相机让 Android 层崩溃、WiFi/电话开机竞态、关机重启大多不工作、RIL 静默冻结、apt 升级须 hold 包否则不开机 | https://forums.ubports.com/topic/4481/halium9-gsi-oneplus-3-t |
| 21 | 三星 S21 Ultra | 主线 Ubuntu 无头服务器 | 相机/GPU/音频/视频输出/suspend/KVM 全不通，但 WiFi/USB3 千兆/Docker/WireGuard 通，作者明确当无头机用 | https://github.com/papadopouloskyriakos/unboundsrv |
| 22 | 小米 6 | Ubuntu Touch | apt upgrade 后重启进不了系统；根分区仅 3G、root 改不了密码 | https://www.cnblogs.com/x383494/p/18300143 |

平台覆盖说明：LINUX DO 有实帖且回复区已读；NodeSeek 有 K40 实录；酷安公开搜索只有 Linux Deploy 备份包帖，原生自编译帖搜不到（疑需 App 内搜索/登录）；B站以标题党/搬运为主，无可核实长期复盘；知乎仅 1 条相关回答；V2EX 回复区共识偏悲观（针对全功能需求）。搜不到的没编造。

---

## 2. 坑清单（致命级）

### 2.1 WiFi 定制 board-2.bin — 唯一无线网卡的命门
- 坑：QCA6174 需要定制 board-2.bin，由 modem 固件 NON-HLOS.bin 里的 bdwlan30.bin 生成、未上游化；只用 linux-firmware 通用版大概率固件超时（EAGAIN）、WiFi 起不来。ath10k 对 board data 敏感是经典故障，邮件列表有换正确 board 文件后恢复的实测。
- 谁踩过：3T 先例（RESEARCH 2.6 已核实）；mido 需提取 wcnss.*+WCNSS_qcom_wlan_nv.bin 并重载 qcom_wcnss_pilhttps://ratizux.github.io/2026/04/21/1.html ；一加 6 靠 droid-juicer 运行时提取，且 board-2 带美国法规域、2.4GHz 信道 12/13 被忽略，改法规域不总有效，要自制 board-2.binhttps://moritz.ddns.berlin/kiwix/content/wiki.nura.eco_en_all_maxi_2026-10/OnePlus_6_(oneplus-enchilada) ；红米 7A 无头节点 rmtfs 必须保留，误删 WiFi 起不来https://mechres.dev/devices/xiaomi-redmi-7a-pine 。
- 规避：①刷机前备份 modem/persist/EFS；②学 Mobian droid-juicer：公开仓只放提取逻辑，首启从本机分区提取/生成 board-2.bin 到 /lib/firmware，不分发 blob（见 4.3 合规）；③验收查 AP 信道，国内 AP 若在 12/13 信道而校准带法规域限制会「搜不到自家 WiFi」，改 AP 信道或重制 board-2；④NM 连接设 `wifi.cloned-mac-address=permanent`、`wifi.scan-rand-mac-address=no`、`ipv4.dhcp-client-id=mac`，防 MAC 随机化乱租约（ath10k 无 OTP MAC 时随机生成属理论风险，3T 无案例）；⑤长时吞吐+断线重连+弱信号浸泡测试，gemini 同族 WiFi 明说不稳定信号差，不能点亮即验收。

### 2.2 内核版本锁定 + LOCALVERSION 不匹配
- 坑：追新内核直接不开机；模块目录与内核 release 不一致则机器能开机但无网络接口，无头机失联且无屏看日志。
- 谁踩过：3T 上 pmOS 6.19.5 initramfs 前挂死；自编版漏 `CONFIG_LOCALVERSION="-msm8996"` 后自报 6.12.95 与模块目录 6.12.95-msm8996 对不上、initramfs 少 1.2MB、无网络，作者误判多轮https://buaq.net/go-431626.html ；小米 6 上游包更新卡死屏幕、维护者弃坑。
- 规避：锁已验证组合（arttttt op3t/6.12 分支钉 commit），不追 edge/最新主线；fragment 固定 `CONFIG_LOCALVERSION="-msm8996"`、`CONFIG_LOCALVERSION_AUTO=n`；CI 断言 `make kernelrelease` == /lib/modules/<release> 目录名 == initramfs 内模块路径，depmod 后校验 modules.dep 非空。注意：中文社区有「锁 6.3.1 线」的说法，与 RESEARCH 核实冲突——6.3.1 在 3T 上 WiFi 不通（PCIe 链路不训练），6.12.10+cmdline 参数才通，不要锁 6.3.1。

### 2.3 4Kn 扇区 / GPT / 扩容
- 坑：userdata 是 4Kn UFS，镜像按 512 扇区写嵌套 GPT，内核读不出子分区，initramfs 报 failed to mount subpartitions；小镜像写大分区后备份 GPT 落在分区中段会被内核拒。
- 谁踩过：3T 先例，pmbootstrap 须 `--sector-size 4096` 且设备 profile 缺此项。
- 规避：草稿单 ext4 占 userdata 已绕开嵌套 GPT；仍须 `mkfs.ext4 -b 4096`、镜像大小 4096 整数倍（对齐 1MiB 更稳）；首启 `resize2fs /dev/disk/by-partlabel/userdata` 不带数字参数扩满（带数字时单位是 filesystem block 不是 sector，混淆是经典报错），扩容前 `e2fsck -fn`，成功后写标记防重复；Mobian 首启自动扩容有先例，验收给足时间别误判卡死。

### 2.4 fastboot 假成功 / 不信返回码
- 坑：3T 原厂 `fastboot flash userdata` 报成功却什么都不写（no-op）；adb 大文件写入还会断连。乐视 X620 更极端：fastboot boot/reboot 触发自动回锁、返回 OKAY 同时后台上锁。
- 谁踩过：3T 先例，改 TWRP 内 dd 直写 by-name/userdata + sha256 上传校验 + 写后读回校验；X620 同法解决https://www.vgover.com/news/246042 。
- 规避：绝不信 fastboot 返回码，写后读回 SHA256 比对；保留 TWRP 救砖通道、不动 recovery 分区；刷机脚本硬编码分区白名单（只允许 boot/userdata），by-name 写入前打印分区大小与预期比对；`fastboot boot` 绕过 lk2nd fixup，不能用它测主线内核（RESEARCH 2.5）。

### 2.5 initramfs / boot 分区容量
- 坑：3T boot 分区 64MB（TWRP 分区日志实测），lk2nd 占前 512KiB，可用约 63.5MiB；Ubuntu initramfs-tools 默认 `MODULES=most` 极易超限，超限刷写失败或截断。先例 kernel 约 10.48MB + ramdisk 约 11.64MB，余量充足。
- 口径冲突：mido 作者写「lk2nd 要求 initramfs 不能超过 16M」；lk2nd 现行文档口径是 extlinux 启动时内核（解压后）+initramfs+DTB 合计共享内存上限 50MiB（msm8960 为 128MiB），另有项目称 lk2nd 忽略小于 16MiB 的分区。mido 的 16M 可能是旧版限制或记混。来源：https://docsearch.algolia.com/mcp/docs/repo/msm8916-mainline/lk2nd 、https://github.com/Pinniped-OS/factory/issues/257 。
- 规避：`MODULES=list` + 手工模块清单（UFS PHY/控制器、dwc3、configfs、ext4、ath10k 依赖链，清单抄 pmOS early modules）+ `COMPRESS=zstd`，initramfs 按 ≤16M 精简最稳妥；CI 硬门禁 combined-boot.img ≤60MiB 否则构建失败；定版 lk2nd 后按其 boot.md 原文核对上限，并把「kernel 解压后+initramfs+DTB」总和做进 CI 断言；刷前 `fastboot getvar partition-size:boot` 复核。

### 2.6 cpuidle 缺失 → 待机发热
- 坑：家族内核曾因多台 msm8996 设备 wiki 提到 CPU idle 锁死而关闭 `CONFIG_ARM_PSCI_CPUIDLE`，无 cpuidle 时 idle 退化 WFI、SoC 常供电，3T 空载长期 65–70°C（日均 65.2–68.1°C、CPU 忙仅 2.3%）、拔电约 2.3W；修 cpuidle 后约 43°C。
- 谁踩过：3T 先例作者写记录器+修电源管理https://www.cybersecurity-now.co.uk/article/330218/how-i-fixed-power-management-on-a-mainline-oneplus-3t 。
- 规避：用含 cpuidle 修复的分支（arttttt op3t/6.12）；注意 cpuidle 深睡与 suspend-to-RAM 是两回事，禁 suspend 时不要关 cpuidle；长时待机+负载浸泡测锁死/WiFi 掉线/USB 掉线；TSENS 热区被动跳变 75°C、临界 110°C 太高，密封手机不能等 75°C 才降频，设保守 cpufreq 上限，用户态热看门狗读 cpu thermal zone + bq27541 电池温度提前降载；另有 ACD 半频 bug：msm8996 CPU 簇 600MHz 以上切频后可能锁半频（2026-10 上游补丁），确认所选内核含修复并用实际跑分而非 cpufreq 报告值验收 https://lore.kernel.org/lkml/20261130170855.3784416-1-grenudi@gmail.com/T/ 。

### 2.7 电池浮充 / 鼓包 / 不能拆电池
- 坑：100% SoC+高温长期浮充容量衰减是 40–60% 的 2–4 倍，每升 10°C 翻倍；24/7 插电手机数月鼓包顶开后盖是维修界常见案例，鼓包=内短路前兆。3T 是 2016 年老电池。拆电池也不行：PMIC 无电芯缓冲，SoC 电流尖峰拉垮电源轨直接重启。
- 谁踩过：3T 先例留电池浮充约 50%（3.7–3.8V）；LINUX DO 回复 Termux 挂一段时间电池鼓包https://linux.do/t/topic/189277 ；whyred 降满充电压、且 USB 常插时停充复充循环物理跑不起来、rmmod qcom_smbx 触发 use-after-free 假死。
- 规避：照搬闭环限充（每 20 秒读 bq27541-0/capacity 与 current_now，比例调 qcom-smbchg-usb/input_current_limit 使净电流趋零、维持约 50%，节点 RESEARCH 2.7 已核实）；别指望软件停充循环；充电驱动模块绝不热卸载；温度超 45°C 降限流；禁用 Dash 快充（主线无支持证据，5V+限流正合需求）；上线前目检鼓包、已鼓包换电芯；放置不燃平面、定期查后盖缝隙；实测满载 Docker 时电池电流方向为正或零（5V 充电若实际不工作则致命，gemini 旧文「所有 msm8996 不充电」与较新 SMBCharger 表述冲突，属过期文本，本机必须实测）。

### 2.8 解锁清数据 / EFS 备份
- 坑：`fastboot flashing unlock` 清 userdata；IMEI 在 modemst1/modemst2+fsg（+fsc），persist 存传感器校准，误刷损坏丢 IMEI/无蜂窝且无备份极难恢复，XDA/一加社区反复警告。本方案只刷 boot+userdata，风险来自误操作（刷错分区名、整盘 dd）。
- 规避：解锁前全分区 dd 备份+manifest（名字/大小/sha256，先例备 56 分区 3.4GB 且真用上恢复），至少 modemst1/modemst2/fsc/fsg/persist/modem/boot/recovery；备份存两份（电脑+云盘）；固件 blob 丢失后无官方下载渠道，备份即唯一来源。

### 2.9 suspend / WiFi 省电 → 无头失联
- 坑：一加 6 息屏断 WiFi，SSH 只能亮屏几秒窗口抢连，USB gadget 息屏也断；mask sleep/suspend target+关 WiFi powersave 后解决。3T wiki 已知问题：电源键使屏幕 suspend 后无法 resume、桌面启动约 30 秒后 suspend 永不 resume。Mobian 内核 7.1+ suspend 多方面损坏（耗电、网络事件不唤醒）；桌面 Caffeine 防睡每次开机要重开，不等于系统级禁用。ath10k 省电断连是论坛反复实测，Ubuntu 默认 wifi.powersave=3（开）是常见元凶。
- 规避：镜像烘焙 `systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target`；sleep.conf.d 设 AllowSuspend=no 等四项；logind 设 HandlePowerKey=ignore、HandleSuspendKey=ignore、IdleAction=ignore；NM conf.d 写 `wifi.powersave=2`，验收 `iw dev wlan0 get power_save` 显示 off；连接 autoconnect-retries=0 无限重试 + 看门狗脚本 ping 网关失败重启 NM/重载 ath10k_pci。

---

## 3. 坑清单（重要级）

### 3.1 上游维护状态：3T 已 archived、pmOS 更名 Nura
- 事实：postmarketOS 已于 2026-09-27 更名为 Nura，wiki/包迁往 nura.eco；一加 3/3T 在 2026-10 wiki 快照明确标记 archived、不再进 pmbootstrap 列表、不构建二进制包、维护者为空，「likely broken」。RESEARCH 里「archived 还是 testing 冲突」已核实：当前是 archived，testing 说法过期。家族内核包已从 6.3.1 升到 6.19.5（小米同族可用 ≠ 3T 可用）。来源：https://moritz.ddns.berlin/kiwix/content/wiki.nura.eco_en_all_maxi_2026-10/OnePlus_3T_(oneplus-oneplus3t) 、https://docs.nura.eco/pmaports/main/device-categorization.html 。
- 规避：不要依赖上游二进制包与设备维护；内核、DTB、config、固件包本地钉版保存；查资料同时搜 postmarketOS 与 Nura；家族页「msm8996 支持 good」的乐观总结与设备页 Partial/Broken 冲突，以设备页和实测为准。

### 3.2 无串口排障：黑屏只能猜
- 坑：msm8996 无 USB debug 串口，唯一调试串口是 USB 口复用的 1.8V UART 需自制 jig；3T 先例首刷卡 splash 时无 USB 网卡、无日志，分不清内核 panic 还是 lk2nd 没交接。
- 规避：调试通道先行（平板 6 Pro 案例同理：initramfs 放 BusyBox+USB NCM 网络 shell、UFS 只读、RAM 临时启动不覆盖原系统）；`fastboot oem log` 看 lk2nd 交接日志；内核开 pstore 保留上次日志；验收判据学 whyred：uname+SSH+`systemctl --failed` 为空；远程 reboot 是否干净单独验证（3T wiki 有 reboot kernel oops 已知问题）。

### 3.3 Docker 三件套：config / 转发 / DNS
- 坑：缺 CONFIG 是自编内核跑 Docker 头号故障（缺 BPF_SYSCALL/CGROUP_BPF 时 runc 报 bpf_prog_query failed）；pmOS 上 containerd unit 指 /usr/local/bin 而包装 /usr/bin 致 dockerd 卡 activating，compose 桥被 nftables forward drop，容器 DNS 继承 Tailscale MagicDNS 100.100.100.100 不可达；红米 Note 7 Pro 安卓底座桥接 NAT 差致容器 apt 卡 0%，被迫 --net=host+privilegedhttps://juejin.cn/post/7610732232634925110 ；Tailscale 与 Docker 都往 FORWARD 链头插规则，谁后启动谁赢，子网路由/容器转发静默丢包；iptables-persistent 快照动态规则致重启后丢包。
- 规避：fragment 按 moby check-config.sh 全量补齐（namespaces/cgroups v2/overlayfs/veth/bridge/netfilter/nftables+NAT/BPF/IP6_NF），CI 跑 check-config 断言 Generally Necessary 零 missing；不装 iptables-persistent/ufw；统一 iptables-nft；验收测容器内出网+端口映射+Tailscale 子网路由三者同时通且重启后仍通，不要只看 docker ps up；预备 host 网络兜底。RESEARCH「Ubuntu 无默认防火墙预计不需要 nft forward 修复」仍须实测，不能免检。

### 3.4 RTC 时钟 → TLS/apt/Tailscale 死锁
- 坑：无持久时钟开机时间在过去，TLS 报 certificate is not yet valid、apt 报 Release file is not valid yet、Tailscale 控制面 x509 时间错误直接连不上。但 3T 与树莓派不同：PM8994 有 RTC 靠主电池供电，电池不拆不断电时间可保持，主线 RTC 驱动自 4.12；电池耗尽/拆卸才回退，3T 主线下走时无公开故障案例。平板 6 Pro 支持表里 RTC 离线保持也是「未验证」。
- 规避：三层——构建时预置 /var/lib/systemd/timesync/clock 与 /etc/fake-hwclock.data 为构建时间；装 fake-hwclock+启用 systemd-timesyncd；tailscaled 加 After=time-sync.target 并启用 systemd-time-wait-sync。NTP 走 UDP 123 不依赖 TLS 是破局点；确保 DNS 不依赖 Tailscale（`tailscale up --accept-dns=false`），否则 DNS→Tailscale→TLS→时钟→NTP→DNS 死锁（Tailscale issue 类案例）。

### 3.5 网络管理器冲突
- 坑：NM 与 systemd-networkd 同管一接口致双重配置、IP/DNS 被反复覆盖，Ubuntu 常见实测故障；原则一接口一管理器。
- 规避：只启用 NetworkManager，disable/mask systemd-networkd，不装 netplan；NM 设 dns=systemd-resolved 统一走 resolved，resolv.conf 软链 stub。

### 3.6 apt 升级边界
- 坑：Mobian 大版本升级官方强烈建议备份后整机重刷再恢复，坚持 dist-upgrade 要改源、处理过期 GPG key、记下被移除的 mobian-* 包再装回https://blog.mobian.org/posts/2025/10/new-stable-rotating-keys/ ；Ubuntu Touch 只读 rootfs+OTA，apt 改动被 OTA 覆盖致损坏，官方明说 apt 等于自维护 fork；Halium 9 GSI 升级须 hold 包否则不开机；小米 6 UT apt upgrade 后进不了系统。
- 规避：Ubuntu 24.04 LTS 长期不动大版本，跨版本预设重刷 rootfs+恢复数据，不承诺 apt 直升；apt pin 封禁 linux-image-*/linux-headers-*/linux-modules-*/linux-generic*（Pin-Priority: -1），`APT::Install-Recommends "false"`，防官方内核包污染（装它会生成无用 initrd、占数百 MB、混淆版本；但没有 grub/flash-kernel，apt 够不着 boot 分区，不会直接刷坏）；内核更新只走重跑 workflow+刷 boot，或借鉴 Mobian zz-qcom-bootimg 系统内重打包（须加校验与回退，写坏 boot 即变砖）；mido 路线更新 initramfs 要手动 loop 挂偏移 512KiB 的 ext2 分区，应做成 update-boot 脚本+extlinux 多 label 回退。

### 3.7 USB gadget 救援通道
- 坑：FUSB301 自主 Type-C 控制器角色判定错则 dwc3 停 host 模式、gadget 网卡不起；同族 capricorn USB 网络 Partial、设备不给主机分配 IP，要主机手动设 172.16.42.2/24；msm8996 QUSB2 PHY autosuspend 可致 PLL 锁定失败，DTS quirk 是禁用 USB2 PHY LPM；一加 6 内核 7.1+ USB OTG 不工作，USB 角色是主线常见坑；平板 6 Pro USB 部分支持（充电后重连有问题、USB3/OTG 不支持）。SMBCharger OTG VBUS 驱动未上游，别指望 OTG 对外供电。
- 规避：DTB 里 dwc3 设 `dr_mode="peripheral"` 强制 device 模式绕开 extcon 协商；configfs gadget 开机无条件拉起绑 UDC，只开一种功能（X620 复合设备 RNDIS+FunctionFS 互相卡死）；静态 IP 不依赖 DHCP，主机侧预置 172.16.42.2/24；关 gadget autosuspend，查 DTS 是否含 QUSB2 PHY quirk；验收拔插 10 次不丢、主机重启后恢复。

### 3.8 日志写满 / 磨损
- 坑：journald 默认上限文件系统 10% 封顶 4GB；Docker json-file 日志默认无上限是经典写爆案例。UFS 耐久远高于 SD/eMMC，磨损本身可忽略，风险是写满分区服务全挂。
- 规避：journald drop-in SystemMaxUse=200M、SystemMaxFileSize=32M、MaxRetentionSec=14day、Compress=yes；daemon.json 设 log-opts max-size=10m max-file=3；rootfs noatime；磁盘水位 >85% 告警。

### 3.9 电量计/BMS 变体
- 坑：一加 6 换电池后 BMS 型号不同（bq27441/bq27411 vs bq27541）电量恒满/恒空，要改 DTB 重打包 boot。
- 规避：3T 老电池守护上线前先验证 capacity/current_now 可信（充放电方向与数值合理），不能盲信；input_current_limit 回读不可靠须闭环 current_now（RESEARCH 2.7）。

### 3.10 其他已核实项（默认安全/可忽略，防呆即可）
- watchdog：msm8996 主线 qcom-wdt 误重启无案例，systemd 默认 RuntimeWatchdogSec=0 不开就没事；3T DTS 是否启用 watchdog 节点未核实，想用先查 /dev/watchdog0 与 wdctl，启用前防 reboot loop；无则用智能插座/另一台主机 ping 做外部看门狗。
- AppArmor/snap：snap 缺 AppArmor 是降级运行非不可用；不装 snapd/cloud-init 即无此项，mmdebstrap 最小 rootfs 默认不装；可开 CONFIG_SECURITY_APPARMOR 让 Docker docker-default profile 生效（加分项）。
- 熵不足：旧内核+VM 历史实测严重，现代内核 jitter 熵源+高通硬件 RNG 下手机真机基本不成立；不装 haveged；真正风险是镜像预生成 SSH host key 致所有刷机者同 key——host key 与 machine-id 首启现场生成。
- DTB 面板变体 s6e3fa3/s6e3fa5 选错后果无公开案例；无头可接受，理论风险是 regulator/pinctrl 差异 probe 失败或多耗电；lk2nd 有 DT fixup 按面板型号改 compatible，extlinux fdtdir 可放多个 DTB 让 lk2nd 选；mido 杂牌面板要改驱动时序是变体真实存在的证据。cmdline 被 lk2nd 追加 androidboot.* 不覆盖 root=，但出现两个 root= 时内核取最后一个；首启查 /proc/cmdline 确认 root= 唯一。cmdline 控制在 boot.img 头 512B 字段内。
- userdata 加密残留：3T 原厂 FDE footer 在分区尾 16KB，dd 整写+resize2fs 扩满自然覆盖，不影响挂载；不要用 fastboot format userdata。
- root= 写法：mido 写死 /dev/mmcblk0p49 能启动，但 3T 是 UFS，草稿 root=PARTLABEL=userdata 仍需实测，不能由 mido 背书；mido 文中 INSTALL_MOD_PATH=<rootfs>/usr/lib/modules/ 按语义会多嵌一层 lib/modules 疑笔误，抄时用 INSTALL_MOD_PATH=<rootfs>/usr 并核对落点，dtbs 里放.dts 亦疑.dtb 笔误——博客不能当参数源。

---

## 4. 高通闭源驱动硬墙（用户强调专节）

### 4.1 子系统翻车/放弃/绕法汇总

| 子系统 | 案例与结局 | 绕法 | 对 3T 无头 |
|---|---|---|---|
| WiFi 校准/固件 | mido 提取 wcnss+NV 并重载 pil；一加 6 droid-juicer 提取、board-2 法规域丢 12/13 信道；gemini WiFi 不稳定 | 原厂分区提取、首启自动提取、自制 board-2 | **致命**：唯一网卡，见 2.1 |
| GPU zap 签名固件 | a530_zap.mbn 设备专属签名、同 SoC 不同机型不互换（820/821 互不兼容）；mido 提取 a506_zap，初期 3D 固件拿不到硬开 DM 可能锁死输入；骁龙 625 freedreno 无 Vulkan turnip | 提取本机 zap、或不用 GPU | 可忽略：不装 GPU 固件，确认 DRM probe 不阻塞启动 |
| Modem/通话/VoLTE | 一加 6 通话不可靠、suspend 不唤醒、q6voiced 要重启；scorpio 短信可但移动数据缺 IPA 驱动 Broken；whyred modem/通话未通；VoLTE 需 IMS 闭源 blob，几乎所有主线机能开机不能打电话 | Halium 复用 RIL HAL、或放弃 | 可忽略（纯 WiFi 服务器）；**若想兼收短信/蜂窝则致命**，原生路线大概率丢通话短信，须保留安卓底座 |
| 相机/ISP | mido 传感器不支持直接放弃；gemini 相机 Broken（IMX298 与 3/3T 同款）；scorpio 后摄 Partial 镜头马达不支持；Droidian 在 OP3/3T 相机不能用；Halium 9 GSI 3T 相机崩 Android 层（OP3 正常，维护者自述超能力）；thor 宣称点亮靠逆向+自研驱动+软 ISP，数月级且未独立复现 | 放弃、等 libcamera、Halium droidmedia | 可忽略：禁用 CAMSS/相机节点省电 |
| 传感器 SLPI/SSC | msm8996 传感器接 SLPI 引脚 AP 无法直达，须 SSC QMI 服务+Sensor Registry 数据（vendor/persist），驱动靠逆向抓事务；一加 5 主线传感器几乎全灭 | 提取 SLPI 固件+hexagonrpc、或放弃 | 可忽略：温度走 PMIC/SoC thermal，别依赖传感器 DSP |
| 指纹/TrustZone | 一加 6 主线指纹 Broken（TrustZone 内）；Goodix 被 QSEE 独占 SPI、无 QSEECOM 用户态 ABI，须逆向签名 TA 协议；scorpio FPC1020 受 libfprint 分辨率限制 Broken | 放弃（Halium 才能通） | 可忽略：SSH 密钥登录 |
| 音频 ADSP | mido 提取 adsp.*；gemini 仅耳机孔且须禁用 SLPI、扬声器 codec 未主线；3T 仅耳机输出（TFA9890） | 提取 ADSP、或放弃音频 | 可忽略：禁用 ADSP/音频，验证不影响功耗 |
| 快充协议 | 一加 5 主线快充不工作需逆向 dashd blob；3T Dash 无主线支持证据，SMBCHG 补丁只做 5V/3A 限流；一加 8T 服务器案例主动限 1.1A 放弃 65W | 逆向、或标准 5V 限流 | 重要：放弃 Dash 正合浮充需求 |
| Venus 视频编解码 | 依赖 venus.mbn，scorpio GStreamer 可用，3T 未测 | 不用转码就禁用 | 可忽略 |
| 远程处理器耦合 | scorpio modem+ADSP 同时上电整机崩溃（MR 修复）；gemini SLPI 与音频耦合；SDM710 remoteproc 疑似 suspend 唤醒源 | DTS/config 层禁用不用远程处理器，而非留节点缺固件 | 重要：禁用后查 dmesg 反复 probe、对比功耗温度；「全部省略固件零副作用」无受控实测 |

### 4.2 Halium 不是解药（对本项目）
- Halium = Android 内核 + LXC 容器精简 Android（vendor HAL）+ libhybris 加载 bionic 驱动库。卖点是相机/指纹/通话/GPU 完整度，正是本项目不要的；代价是整套 Android 用户态常驻、内核被 Android 基线锁死（Poco F1 锁 4.9.2、3T 基线 Android 9/2018 年）、systemd/Docker 最低内核要求逐年抬高先被用户态抛弃。
- Docker 实测失败先例：红米 Note 7 Droidian Docker 不可用、Podman hello-world 跑不起来作者放弃；反例（Pixel 3a XL「甚至能用 Docker」）无命令日志证据弱。结论：Halium 能否跑 Docker 取决于具体机型内核 config 且无保证，XDA 报错集中 ip6tables nat 不支持、runc 失败、cgroup 权限。主线自编译把 config 一次开全+CI 校验，是 Halium 给不了的确定性。
- Ubuntu Touch 名字带 Ubuntu 但只读 rootfs+OTA，apt 会搞坏系统，不是 Ubuntu Server；Droidian 可 apt，但与 Mobian 共享 Debian testing 迁移风险。
- 通用绕法共识：要么保留安卓底座让闭源驱动继续干活（Termux/chroot/Droidspaces），要么主线只用已开源子系统并放弃其余。3T 无头需求恰好全在主线已通区；需求一旦加上相机/指纹/通话/短信，立即切回安卓底座，不要硬啃闭源。V2EX/LINUX DO 回复区「没自由驱动、长时间跑服务基本不可能」的悲观针对全功能需求（手机卡上网+Hub 显示器+键鼠），无头门槛低得多，不要被全功能叙事吓退，也不要反过来宣称全功能。CMF Phone 1 教训：看设备页必须看 broken 项尤其 WiFi；3T 的 WiFi 是已知可控坑（cmdline+board-2），与 CMF 无解不同。

### 4.3 固件提取与再分发合规
- linux-firmware 标准固件（ath10k/qca）有再分发许可，Ubuntu 包可合法分发；设备定制 blob（定制 board-2.bin、a530_zap、modem/ADSP/SLPI 的.mbn）是高通/一加专有、无再分发许可。pmOS nonfree 包元数据 License 标 MIT 是打包脚本许可、易误导，blob 本身仍专有；社区通行做法是仓库只放提取脚本、不放 blob，用户从自己设备提取、生成物不进公开仓。
- 对本项目：公开仓 GitHub Actions 下载 pmOS.apk 提取 board-2.bin 再打包进 Release 镜像，等于二次分发专有 blob，许可站不住。稳妥路线：workflow 只构建无定制 blob 的镜像，board-2.bin 首启从本机 modem 分区现场提取/生成（droid-juicer 模板）或用户本地注入，仓库只提供提取脚本与校验哈希。RESEARCH 草稿的 BOARD2_URL 注入应降级为备选。
- 提取通用链路：备份 modem 分区（NON-HLOS.bin，FAT）→挂载取 /image/*（bdwlan30.bin、adsp.mdt+.bXX 分段）→pil-squasher 合并.mbn；vendor 分区取 firmware/sensors 配置放 /lib/firmware/qcom/<soc>/ 与 /usr/share/qcom/...（hexagonrpcd）；board-2.bin 由 bdwlan30.bin 经 ath10k board 工具封装为 board API v2。固件版本不匹配案例：ath10k firmware API 与 board API 须对应，错配固件超时/拒绝加载；remoteproc 固件 TrustZone 验签，签名/内存区域不匹配 ADSP 起不来（Galaxy Tab S6 实测）。
- 不加载 modem/ADSP/SLPI 的副作用：传感器/音频全灭（不需要）；新平台电量计走 ADSP pmic_glink 会失效，但 msm8996 的 bq27541+SMBCHG 是独立器件，先例不限载 ADSP 也实现限充闭环，本机不受影响；不加载通常省电（核停 reset），「不加载功耗升高」无案例，先例待机 43°C 正是在不跑 modem/GPU 固件前提下达成。

---

## 5. 「AI 编译」特别提醒

### 5.1 AI 能补什么（有案例）
- 经验库+流程执行+改 DTS/脚本/编译循环：平板 6 Pro 移植已产品化为 Agent Skill（yzddmr6/android-mainline-port，九步流程/踩坑库），前提是已有同 SoC 成果和真机反馈。给 AI 喂 3T 的 pmOS 先例+本坑单，比让 AI 从零猜驱动有效。
- 板级适配与逆向转接层：平板 6 Pro 在社区 sm8450-mainline+厂商源码基础上，AI 读代码写代码补板级适配，显示双 bug 掩盖、触控 SPI 帧截短靠反汇编厂商模块逐字节对比修复；红米刷 iOS 案例 Claude 读日志/对比驱动/写触控转接/编译打包，人只按电源键。
- 脚本与排障假设：乐视 X620 作者给 DeepSeek 立四条规矩（不用 fastboot boot/reboot、不信返回码）后 AI 协助推进，WiFi 靠人写 C 小库 LD_PRELOAD 骗原厂属性才通——关键判断靠真机日志，人设铁律和验收判据，否则 AI 重复踩同一坑。

### 5.2 AI 不能补什么（硬墙）
- 驱动不存在时 AI 变不出来：指纹 TA 协议/TEE ABI、IMS/VoLTE blob、ISP 调校、传感器 SSC 协议，都是闭源+无文档，代码量问题之外。iOS 移植媒体结论：「AI 能提高逆向效率，但没法直接把问题解决掉」——蜂窝/蓝牙瘫痪、相机打不开、喇叭哑、开机等 4 分钟。
- 夸大宣称识别：HackiOS 宣称跑 iOS 无公开源码未独立验证；ios-sweet 自承实验性 WiFi/蓝牙/移动数据不通。判断只看三样——公开源码/镜像、未剪辑真机日志、子系统清单（尤其 WiFi/modem/相机）；只有桌面截图/视频按演示不按可用。LINUX DO「adb 连接 Codex 全自动编译内核刷入可用」只有一句宣称、无过程日志，不要按全自动预期排期。未找到中文论坛「AI 解决了闭源驱动被当场拆穿」的实锤帖，拆穿以媒体复盘和回复区集体泼冷水形式出现；没被拆穿 ≠ 已解决。
- 成本预期：平板 6 Pro 全桌面移植 145 亿 token/25 天/近一个月；3T 无头复用现成内核分支与先例，量级应小得多，但真机迭代轮次（刷机、看日志、按键）仍是瓶颈。作者原话：不要让人类的参与成为 AI 的瓶颈——先做自动进 fastboot/自动构建启动检查，人工验收集中安排；本项目无数据线阶段更要把可自动化的构建与校验先做满。

### 5.3 AI 协作纪律（平板 6 Pro 实测教训，直接适用）
- 单设备真机操作必须串行：子任务并行测键盘时另一条把机器重启，测试全白做。代码研究/日志分析可并行，操作真机排顺序。
- 每次改代码用 Git 记录、小步提交；为什么改、如何验证、哪些实验失败过写进文档；新 Agent 接手先确认真机跑的是哪个版本，不能拿刚编译的代码解释旧镜像日志；会话断了先读该线记录再续。
- 回滚先行：有模型第一次没考虑安全回滚直接把机器搞挂需人工恢复。刷机类动作先备恢复镜像与校验，再动手。
- 验证分级：节点出现、程序返回成功、功能正确是不同程度验证（fastboot 返回 OKAY ≠ 写进去了，日志无报错 ≠ 画面/功能对）。一次实验没改善不足以证明改动没用，可能另一个错误还没修好掩盖了效果。
- 设备树节点有副作用：Gunyah 节点触发 systemd 误判 vm-other、桌面走错电源键逻辑——DTB 不只是硬件描述，用户态会据此分支，禁用不用节点要连带考虑。

---

## 6. 与 RESEARCH.md 结论冲突 / 需修正之处

1. **pmOS 维护状态**：RESEARCH 记「archived 与 testing 说法冲突、未核实」→ 已核实 archived，且 postmarketOS 已更名 Nura（2026-09-27）。维护预期改为：上游不构建二进制包、维护者为空，内核/config/固件本地钉版。
2. **board-2.bin 获取方式**：RESEARCH 草稿 BOARD2_URL 注入（下载 pmOS 包提取）有再分发合规问题 → 改首启本机提取（droid-juicer 模板）为主、本地注入为备，公开仓不放 blob。
3. **内核锁定版本**：中文社区「锁 6.3.1」说法与 RESEARCH 核实冲突（6.3.1 WiFi 不通），以 RESEARCH 为准锁 6.12 线；6.19.5 家族可用但 3T 挂死，LVS2 补丁后可启动但 WiFi/功耗未经长期验证。
4. **引导路线多一个选项**：RESEARCH 只有 lk2nd+512KiB 偏移 boot.img；mido 的 lk2nd+MBR+ext2+extlinux 文件式更新已跑通，Mobian 有 zz-qcom-bootimg 内核 postinst 自动重打包。内核更新方式需四方拍板（见第 7 节）。
5. **initramfs 上限口径**：mido「≤16M」与 lk2nd 文档「kernel 解压后+initramfs+DTB ≤50MiB」冲突，RESEARCH 只提 boot 分区容量；定版 lk2nd 后按 boot.md 核对，CI 双断言（单项 ≤16M 精简 + 总和上限）。
6. **GPU/modem/ADSP 固件不装的副作用**：RESEARCH 列为待确认 → 证据倾向不装是对的（省电、先例 43°C 前提），但须 DTS 层禁用节点而非留节点缺固件，且无受控 A/B 实测，首启后对比功耗/温度/dmesg 再定稿。
7. **Docker nftables**：RESEARCH「Ubuntu 无默认防火墙预计不需要 forward 修复」→ 仍须实测 bridge 转发/DNS/Tailscale FORWARD 链三件套，不能免检。
8. **决策点 15 部分有答案**：RTC 有 PM8994 硬件支持、风险在电池耗尽后，fake-hwclock 三层兜底；watchdog 默认关即安全、节点可用性未核实；thermal 阈值偏高要用户态提前降载；suspend 必须 mask；USB 角色强制 peripheral。新增坑：ACD 半频 bug、WiFi 法规域信道、BMS 变体、充电模块热卸载 UAF、日志写满。

---

## 7. 给四方评审的追加问题清单

1. 引导/更新路线三选一：lk2nd+boot.img（草稿）vs lk2nd+extlinux 文件式（mido）vs boot.img+系统内 zz-qcom-bootimg 自动重打包（Mobian）？各自回退机制怎么设计？
2. lk2nd 定版后 boot.md 的确切上限是多少（initramfs 单项 16M 还是总和 50MiB）？CI 断言怎么写？
3. board-2.bin 首启提取脚本：从 modem 分区 NON-HLOS.bin 现场生成 board API v2 的工具链（ath10k-bdencoder 等）在 Ubuntu rootfs 里怎么落地？提取失败时 WiFi 降级策略（只 USB 网卡+告警）？
4. 远程处理器节点在 DTS 里 disabled 的具体清单（modem/ADSP/SLPI/Venus/GPU/CAMSS）与功耗 A/B 验收方法？
5. ACD 半频修复是否在 arttttt op3t/6.12 分支内？验收跑分脚本怎么写？
6. Docker check-config 断言放 CI 哪一步？Tailscale 与 Docker FORWARD 链顺序如何固定（启动顺序/规则重插）？
7. fake-hwclock+time-sync 门控 tailscaled 的具体 unit 写法？NTP 服务器用 IP 兜底清单？
8. 电池守护参数（TARGET=50、ICL_MAX=1.5A）对 2016 年老电池是否保守 enough？温度超限降流曲线？鼓包人工检查提醒怎么做（不做笔记的前提下）？
9. 外部看门狗：watchdog 节点未核实前，是否用智能插座/另一台主机 ping 做断电重启兜底？断电自启（插电自动开机）行为实测项？
10. apt pin 封禁内核包+跨版本重刷的文档与数据备份/恢复脚本（Docker volume、Tailscale 状态）？
11. 验收浸泡标准：待机温度、WiFi 断线重连、USB 拔插、reboot 干净、满载不亏电、连跑一周——每项的量化判据与日志留存？
12. 若将来需求加上短信/蜂窝，是否明确切回安卓底座而非在主线硬啃 modem？（请四方确认这条红线）
