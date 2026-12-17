# OnePlus 3T 无头 Ubuntu Server — 调研简报（供四方评审）

> 用途：喂给 Groq / Gemini / Hermes / Vibe 四方评审。请各方针对文末「决策点清单」逐条拍板或挑错，
> 尤其核对标注 TODO / 未核实 的参数。调研日期 2026-12-17。仓库：https://github.com/xiaohuxxh185/oneplus3t-ubuntu-server（Public）

## 1. 目标与约束（已定，不评审）

- 设备：一加 3T（msm8996 / Snapdragon 821，6GB RAM，64/128GB UFS 2.0），屏幕损坏、按无头设计；暂无数据线（刷机阶段再解决）。
- 系统：主线内核 + Ubuntu 24.04 (noble) arm64 rootfs + systemd + apt/glibc + SSH + Docker + Tailscale。
  不要桌面、相机、通话。类 Ubuntu 原生系统，不是 Ubuntu Touch、不是 Termux/proot。
- 编译：GitHub Actions 原生 arm64 runner `ubuntu-24.04-arm`（公开仓 4 核 16GB 免费）。
- 安全边界：公开仓只放脚本/配置；密码、WiFi 密码、Tailscale 密钥、设备校准固件不进仓、不烘焙进镜像；
  SSH 公钥可经 workflow 变量注入；首次登录走 USB gadget 网卡（172.16.42.1）。
- 验收：重启自动联网、SSH 通、Docker 通、待机温度约 45°C、连跑一周不掉线；电池浮充约 50%。

## 2. 已核实事实（附来源）

### 2.1 先例：arttttt 的 3T postmarketOS 服务器（实机跑通）
- 仓库：https://github.com/arttttt/oneplus3t-pmos-server （master，README 自述 2026-06-27 验证）
  与内核仓 https://github.com/arttttt/linux-op3t
- 文章：https://hackernoon.com/how-i-turned-a-oneplus-3t-into-a-postmarketos-home-server
- 关键结论（README + build/install.sh 原文核实）：
  - 内核 6.12.10（msm8996-mainline fork）：6.3.1 能开机但 WiFi 不通；6.19.5 在 initramfs 前挂起。
  - userdata 是 4Kn UFS，pmbootstrap 镜像须 `--sector-size 4096`，否则嵌套 GPT 读不出。
  - 原厂 `fastboot flash userdata` 在该机是 no-op（假成功）；须 TWRP 里 adb + dd 写 by-name/userdata，
    并做 sha256 上传校验 + 写后读回校验；boot 分区 fastboot 刷正常。
  - WiFi QCA6174（PCIe）须内核 cmdline 加 `pcie_aspm=off pci=nomsi`，否则链路训练失败
    （`Phy link never came up`）；该参数被直接写进 boot.img 头 cmdline 字段（偏移 64、512B）。
  - lk2nd 占 boot 分区前 512KiB，主线 boot image 放在 512KiB 偏移；合并镜像 =
    lk2nd 填充到 512KiB + boot.img，整体刷 boot 分区。
  - 解锁：`fastboot flashing unlock`，无厂商码；解锁清数据，作者先全分区备份（56 分区 3.4GB）。
  - 面板变体：其机器是 s6e3fa5；pmOS 设备包有 kernel-s6e3fa3 / kernel-s6e3fa5 两个子包
    （https://pkgs.nura.eco/package/v25.06/postmarketos/aarch64/device-oneplus-oneplus3t-nonfree-firmware ）。
  - USB-net 固定 172.16.42.1，SSH 直达；Docker 需修 containerd ExecStart、容器 DNS、
    nftables 对 docker bridge 的 forward 放行（pmOS 特有，Ubuntu 无默认防火墙预计不需要，待评审确认）。

### 2.2 arttttt/linux-op3t 分支现状（2026-12-17 查）
- 分支：master、op3t/6.12、op3t/6.12-cluster-idle（https://github.com/arttttt/linux-op3t/branches/all ）
- op3t/6.12 与 op3t/6.12-cluster-idle 的 Makefile 均为 6.12.95（SUBLEVEL=95）。
- op3t/6.12 顶端提交（2026-07-19）：`cpuidle: psci: msm8996: reach deeper idle through the Qualcomm vendor SMC`
  ——即功耗修复（待机约 65–68°C/2.3W → 约 43°C）的 cpuidle 补丁在此分支。
  其下是整套 op3t 移植系列：per-panel DTS、SMBCHG 使能、PMIC fuel gauge、FUSB301 extcon、
  QRTR/sensors、Gerhold clk-smd-rpm 关未用时钟、6.12 API fixup 等
  （https://github.com/arttttt/linux-op3t/commits/op3t/6.12/ ）。
- op3t/6.12-cluster-idle 顶端（2026-07-25）是 refresh series，未在首屏看到 cpuidle 提交，
  与 op3t/6.12 的确切差异未核实 → 草稿选 op3t/6.12，cluster-idle 列为待评审项。
- 注意：作者实机长期跑的是 6.12.10-msm8996（pmOS 包）与后来的 6.12.95-msm8996（自编，含功耗修复）；
  模块目录与 CONFIG_LOCALVERSION="-msm8996" 必须一致，否则模块全加载不了（作者踩过）。

### 2.3 6.19.5 开机挂起的根因（LVS2）
- 内核邮件 2026-10-29：msm8996-oneplus-common.dtsi 里 LVS2 的 1.8V 电压约束导致
  PM8994 RPM regulator probe 失败（-EINVAL），UFS/USB/显示全不来；删两行约束后
  在 3T + msm8996-mainline v6.19.5 实测可启动。
  来源：https://lists.openwall.net/linux-kernel/2026/10/29/2278
- 推论：6.19 路线不是死路，但要带这个 DTS 补丁，且 WiFi/功耗未经该作者长期验证；
  6.12.95 是已被实机长期验证的线。草稿选 6.12.95，6.19 列为后续升级候选。

### 2.4 postmarketOS pmaports 设备/内核包
- 设备包 device-oneplus-oneplus3t，内核包 linux-postmarketos-qcom-msm8996
  （msm8996 家族共用，patch-free，版本 bump 只改 pkgver + olddefconfig 适配 config，
  见 arttttt build/bump-kernel.sh）。
- 内核 config 文件名：device/community/linux-postmarketos-qcom-msm8996/config-postmarketos-qcom-msm8996.aarch64
  （含 CONFIG_LOCALVERSION="-msm8996"；旧版为 6.3.1 生成，须 olddefconfig 迁移）。
  镜像源：https://ayakael.net/forge/pmaports/raw/commit/9731827819dfbe8ffbf6ec6bcbf896b241115762/device/community/linux-postmarketos-qcom-msm8996/config-postmarketos-qcom-msm8996.aarch64
- 非自由固件依赖链（pkgs.nura.eco v25.06 核实）：device-oneplus-oneplus3t-nonfree-firmware 依赖
  firmware-oneplus-oneplus3t + linux-firmware-ath10k + linux-firmware-qca + soc-qcom-msm8996-nonfree-firmware。
- 未核实：pmaports 当前 deviceinfo 原文（mkbootimg base/pagesize/offsets、cmdline、dtb 名、
  flash 方式）——GitLab 本环境打不开，未能直读。草稿中 mkbootimg 参数为 TODO，
  暂用同 SoC marlin 的 BoardConfig 值（base 0x80000000、pagesize 4096、ramdisk_offset 0x02200000、
  tags_offset 0x02000000，https://android.googlesource.com/device/google/marlin/+/b527961265c8e6064456548239a6c88f476b3bec/marlin/BoardConfig.mk ），
  刷机前必须与原厂 boot.img / pmaports deviceinfo 对照。

### 2.5 lk2nd
- 官方仓 msm8916-mainline/lk2nd，Releases 有 lk2nd-msm8996.img（支持 OnePlus 3T）：
  https://github.com/msm8916-mainline/lk2nd/releases
- 已知 tag 22.0 含 lk2nd-msm8996.img 资产；但 releases 页同时有新 codebase 的 pre-release
  （extlinux 为主、boot.img 方式被弱化）。arttttt 用的具体版本未注明。
  草稿钉 22.0 并标 TODO：确认 22.0 是否为 legacy codebase 最后一版、512KiB 偏移 boot.img 方式是否仍支持。
- 诊断：`fastboot oem log` 可看 lk2nd 交接日志；注意 `fastboot boot` 绕过 lk2nd 的 fixup，
  不能用它测主线内核（作者实测）。

### 2.6 固件（WiFi/蓝牙/GPU/modem）
- ath10k QCA6174 hw3.0 标准文件在 linux-firmware：ath10k/QCA6174/hw3.0/{board-2.bin,board.bin,firmware-6.bin}
  （Ubuntu 包 linux-firmware-qualcomm-wireless，文件带 .zst 后缀；
  https://packages.ubuntu.com/resolute/all/linux-firmware-qualcomm-wireless/filelist ）。
- 但 3T 需要定制 board-2.bin：pmOS firmware-oneplus-oneplus3t 包把自制 board-2.bin 覆盖到
  /lib/firmware/ath10k/QCA6174/hw3.0/board-2.bin（由 modem 固件 NON-HLOS.bin 里的 bdwlan30.bin 生成，
  未上游化；https://pkgs.nura.eco/contents?name=firmware-oneplus-oneplus3t&repo=postmarketos&branch=v25.06&arch=aarch64 ）。
  只用 linux-firmware 的 board-2.bin，WiFi 大概率起不来或校准不对 → 草稿 fetch-firmware.sh
  预留 BOARD2_URL 注入点，来源与再分发方式待拍板（见决策点）。
- GPU a530_zap.mbn、modem、ADSP/SLPI 等在 soc-qcom-msm8996-nonfree-firmware；
  无头服务器不需要 GPU/modem，草稿默认不装，待评审确认是否影响电源管理/远程处理器。
- 蓝牙 QCA6174 固件在 linux-firmware-qca（qca/rampatch_*.bin 等），草稿默认不装。

### 2.7 电池与充电限流（sysfs 节点已核实）
- arttttt op3t-battery-guard 原文：比例控制，每 20 秒调 USB 输入限流使电池净电流趋近目标。
  节点：/sys/class/power_supply/qcom-smbchg-usb/input_current_limit（写，uA）、
  /sys/class/power_supply/bq27541-0/capacity（读 %）、/sys/class/power_supply/bq27541-0/current_now（读 uA，+充/−放）。
  默认 TARGET=50、ICL_MAX=1500000uA。无硬件充电阈值，input_current_limit 回读不可靠，须闭环 current_now。
  来源：https://raw.githubusercontent.com/arttttt/oneplus3t-pmos-server/master/build/aports/op3t-helpers/op3t-battery-guard
- 草稿 overlay 已按此节点重写服务（逻辑同构、独立实现）。

### 2.8 Ubuntu 侧已知项
- arm64 包源 ports.ubuntu.com/ubuntu-ports；mmdebstrap noble arm64 在 arm64 runner 上原生构建。
- Tailscale 不在 Ubuntu 官方仓，须加 pkgs.tailscale.com 的 noble 仓库
  （keyring + list 两文件，https://pkgs.tailscale.com/stable/ubuntu/noble.noarmor.gpg ）。
- Docker 用 Ubuntu docker.io + docker-compose-v2（非 Docker 官方仓），版本随 noble。
- initramfs：Ubuntu initramfs-tools；boot 分区容量有限（3T boot 分区大小未核实，疑 64MiB），
  initramfs 必须精简（MODULES=list + 手工模块清单），不能 MODULES=most。

## 3. 草稿方案（本地已起草，未推送）

目录 ~/workspace/oneplus3t-ubuntu-server/：
- config/build.env：全部可调参数（内核仓/分支、cmdline、mkbootimg 参数、镜像大小等），TODO 项集中在此。
- config/kernel-fragment.config：Docker（cgroups/netfilter/bridge/veth/overlayfs/nftables）、zram、
  USB configfs gadget ethernet、ath10k、systemd 必需项；LOCALVERSION=-msm8996。
- scripts/build-kernel.sh：clone arttttt/linux-op3t op3t/6.12（浅克隆）→ 拉 pmaports config →
  olddefconfig → merge fragment → 校验必需配置 → 编 Image.gz + dtbs + modules →
  产物 Image.gz、全部 *oneplus3t*.dtb、modules.tar.zst、config、kernel-release.txt。
- scripts/fetch-firmware.sh：拉 ath10k 标准固件 + 可选定制 board-2.bin 注入。
- scripts/build-rootfs.sh：mmdebstrap noble → chroot 装 systemd/openssh/NetworkManager/docker.io/
  tailscale/zram → 注入模块+固件+overlay → 生成精简 initramfs → mkbootimg 组 boot.img
  （kernel=Image.gz+dtb 拼接，cmdline 含 pcie_aspm=off pci=nomsi root=PARTLABEL=userdata）→
  合并 lk2nd 512KiB 偏移出 combined-boot.img → ext4 镜像（block 4096，单文件系统无嵌套 GPT，
  写 userdata 分区，首启 resize2fs 扩容）→ zstd 压缩 + 分卷 + sha256。
- .github/workflows/build-kernel.yml / build-rootfs.yml：ubuntu-24.04-arm；
  rootfs workflow 用 gh CLI 下载最近一次成功的 kernel artifact 衔接；ccache 缓存；
  产物走 artifact 分卷，tag 时走 Release。
- overlay/：USB gadget ethernet 服务（172.16.42.1）、电池限充服务（50%）、journal 限量、
  zram-generator 配置、首启扩容、sshd 仅密钥登录、authorized_keys 注释占位。
- docs/flashing.md：备份 EFS/modem/persist → 解锁 → TWRP → 写 userdata（dd+校验）→ 刷 combined boot → 首启联网。

与 pmOS 先例的关键差异（请评审重点看）：
1. rootfs 不做嵌套 GPT，单 ext4 直接占 userdata，root=PARTLABEL=userdata。
   理由：绕开 4Kn sector-size 坑、首启扩容简单。风险：initramfs 里 PARTLABEL 解析依赖 udev 规则，
   lk2nd/原厂 bootloader 追加的 cmdline（androidboot.*）是否干扰 root=，未实测。
2. 内核直接编 arttttt 分支而非 pmOS aport bump 6.12.10：拿到 cpuidle 功耗修复 + 6.12.95。
   风险：该分支 config 未经作者以 Ubuntu rootfs 验证；分支可能 force-push，须钉 commit。
3. boot.img 自行 mkbootimg 组装（pmOS 是 mkinitfs 生成）：参数未核实（见 2.4）。

## 4. 风险与未核实项汇总

- [未核实] pmaports deviceinfo 原文：mkbootimg base/pagesize/offsets、deviceinfo_dtb 命名、
  cmdline、boot 分区大小。GitLab 打不开，需 hu 或评审方补读：
  gitlab.postmarketos.org/postmarketOS/pmaports device/testing 或 community 下 device-oneplus-oneplus3t。
- [未核实] 本机面板变体 s6e3fa3 还是 s6e3fa5（屏幕已坏；无头是否可忽略面板 DTB 差异？）。
- [未核实] lk2nd 钉版：22.0 是否 legacy 最后一版、512KiB 偏移方式在新版是否保留；arttttt 实际版本。
- [未核实] 定制 board-2.bin 的合法获取与再分发方式（pmOS .apk 直链？从本机 NON-HLOS 提取？）。
- [未核实] initramfs 精简模块清单完整性（UFS phy、dwc3、configfs、ath10k 依赖链）。
- [未核实] root=PARTLABEL=userdata 在 lk2nd 交接下是否被 androidboot cmdline 覆盖。
- [风险] 电池 2016 年老化：鼓包检查、浮充 50%、温度监控；无电池不能跑（PMIC 需电芯缓冲）。
- [风险] 解锁清数据 + 刷机变砖：全分区备份（EFS/modem/persist 必备）+ TWRP 救砖路先行验证。
- [风险] 内核升级须手动重刷 boot，apt 不能更新内核；安全更新靠重跑 workflow。
- [估计] kernel job 冷编约 25–45 分钟（4 核 arm64，pmOS config 规模），ccache 命中后约 8–15 分钟；
  产物 modules.tar.zst 约 30–80MB、Image.gz 约 12–18MB。rootfs job 约 10–20 分钟；
  ext4 镜像 4GiB 稀疏、zstd 后约 0.7–1.2GB，分卷 400MB。均为估计，首跑后修正。

## 5. 决策点清单（请四方逐条拍板/挑错）

1. 内核路线：arttttt/linux-op3t op3t/6.12（6.12.95+cpuidle） vs pmOS aport 6.12.10（作者长期实机）
   vs 主线 6.19.5+LVS2 补丁。草稿选第一项，是否同意？钉 commit 还是跟分支？
2. op3t/6.12-cluster-idle 与 op3t/6.12 差异谁来核实？是否值得用 cluster-idle？
3. kernel config 来源：拉 pmaports config-postmarketos-qcom-msm8996.aarch64 + olddefconfig + fragment，
   还是 arm64 defconfig + fragment？pmaports config 钉哪个 commit/分支（master/v25.12）？
4. rootfs 布局：单 ext4 占 userdata + root=PARTLABEL=userdata，是否同意？还是复刻 pmOS 嵌套 GPT
   （sector-size 4096）以降低未知风险？
5. mkbootimg 参数：谁能补读 pmaports deviceinfo 或原厂 boot.img 头，给出确切 base/pagesize/offsets/dtb 名？
6. DTB 拼接方式：Image.gz 后直接 cat dtb（appended DTB）是否被 lk2nd 正确识别？
   两个面板 DTB 是否各出一份 boot.img？
7. lk2nd 版本钉 22.0 是否正确？新 codebase pre-release 是否已可用/应避开？
8. 定制 board-2.bin：从 pmOS 仓库下载 .apk 提取、从本机固件提取、还是先用 linux-firmware 版试？
   公开仓 workflow 里下载再分发是否可接受？
9. GPU/modem/ADSP 固件不装，对功耗与稳定性有无副作用？蓝牙固件装不装？
10. initramfs 精简清单是否完整？boot 分区到底多大、boot.img 上限多少？
11. Docker 用 Ubuntu docker.io 还是 Docker 官方仓 docker-ce？nftables/iptables 模式与
    Tailscale 共存有无坑（pmOS 的 nft forward 修复在 Ubuntu 是否需要）？
12. 首启登录：USB gadget 172.16.42.1 + SSH 公钥注入（workflow 变量）是否足够？
    是否需要预置 WiFi（涉及密码进镜像，草稿反对）？
13. 电池限充逻辑照搬 arttttt 比例控制参数（TARGET=50、ICL_MAX=1.5A）是否合适本机老电池？
14. 产物分发：artifact 分卷 vs Release 附件，哪个更方便刷机端下载校验？
15. 还有哪些本简报没覆盖的坑（时钟 RTC、watchdog、thermal、suspend 禁用、USB 角色切换等）？
