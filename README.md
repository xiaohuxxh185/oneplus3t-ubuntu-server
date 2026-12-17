# OnePlus 3T 原生 Ubuntu Linux 服务器

把一加 3T（msm8996 / Snapdragon 821，6GB RAM）改成 24/7 无头服务器：
**主线内核 6.12 + lk2nd + Ubuntu 24.04 arm64 原生 Linux** + systemd + SSH +
Docker + Tailscale。开机进的是真 Linux，没有安卓底座、没有 Termux/proot。
无桌面/相机/通话；GPU（freedreno）与 Venus 硬编解码启用加速；
基带默认禁用、实验启用。

> 状态：调研与四方评审完成，构建定稿中，尚未实机刷入。
> 调研文档在 [docs/research/](docs/research/)，刷机步骤见
> [docs/flashing.md](docs/flashing.md)。

## 优先级

1. **WiFi**（QCA6174/ath10k，主链路）— 定制 `board-2.bin` 首启从本机
   modem 分区提取，公开仓与镜像零定制 blob。
2. **USB OTG 扩展** — gadget 网卡救援（172.16.42.1）+ host 扩展
   （存储/网卡/Hub）；host 与充电物理互斥，常态为充电+WiFi+gadget。
3. **充电** — SMBCHG 限流闭环浮充约 50%，老电池上线前必须目检鼓包。

其余：CPU cpuidle 三层修复（待机约 43°C）、zram 2GiB zstd、
apt 源清华 TUNA ubuntu-ports 四 pocket、官方内核包 pin 死。

## 构建（GitHub Actions，arm64 runner）

1. 仓库变量 `SSH_PUBLIC_KEY` 填你的 SSH 公钥（公钥不是秘密；
   密码/WiFi/Tailscale 密钥永不进仓）。未设置时 rootfs 构建直接失败，
   不产出无首启登录的镜像。
2. 手动运行 workflow **build-kernel**：钉 commit 编 arttttt/linux-op3t
   `op3t/6.12-cluster-idle`（含 cluster/system 三层 idle），产物 artifact `kernel-op3t`
   （Image.gz、DTB 双面板×显示开关变体、modules.tar.zst、manifest）。
   panel 驱动（DRM_PANEL_SAMSUNG_S6E3FA3/FA5）当前未启用，
   display-on 变体点不亮本地屏、只救 GPU render 节点；无头运行不受影响。
3. 手动运行 workflow **build-rootfs**：下载最近一次成功的 kernel
   artifact，mmdebstrap 组 Ubuntu rootfs，产物 artifact `image-op3t`
   （combined-boot-*.img、rootfs.ext4.zst 分卷、sha256sums）。
   打 `v*` tag 时同时发 Release。

本地构建（arm64 Linux，root）：
`bash scripts/build-kernel.sh && sudo SSH_PUBLIC_KEY="$(cat ~/.ssh/id_ed25519.pub)" bash scripts/build-rootfs.sh`

## 设计要点

- lk2nd 占 boot 分区前 512KiB，主线 boot image 在 512KiB 偏移
  （combined-boot 镜像已合并）。boot offset 与 LOS 官方/Droidian/pmOS
  成品交叉对比后出 A/B 双变体：默认 ramdisk 0x01000000 / tags 0x100
  （实证值，先刷），`-alt-offset` 为 BoardConfig 文本值回退。
- WiFi 需 cmdline `pcie_aspm=off pci=nomsi`（已烘焙）。
- rootfs 单 ext4（block 4096，匹配 4Kn UFS）直接占 userdata，首启扩容。
- 首启救援：USB gadget 双配置（RNDIS+NCM）+ ACM 串口，
  固定 172.16.42.1，`ssh ubuntu@172.16.42.1`（仅密钥）。
- 首启提取：board-2/a530_zap/venus 从本机 modem 分区只读提取，
  独立记状态，失败只告警不阻塞 USB SSH。
- 电池浮充约 50%（op3t-battery-guard，含 online 门控/温度降流/漂移告警）；
  journal/Docker 日志限量；zram；mask sleep 三件套防息屏断网。
- apt 运行期源 TUNA ubuntu-ports（noble/updates/security/backports），
  换源用 `op3t-apt-mirror <tuna|aliyun|tencent|official>`；
  内核不能靠 apt 更新，升级 = 重跑 workflow 重刷 boot。

## 刷机前置与验收顺序

前置：能传数据的数据线、能跑 fastboot/adb 的电脑、全分区备份两份
（尤其 EFS/modem/persist）、电池目检无鼓包。详见 docs/flashing.md。

验收顺序：**充电 → WiFi → USB gadget 救援 → OTG 扩展 → 其余**
（Docker/Tailscale/GPU/Venus/基带实验，最后 24h 浸泡与 7 天常开）。

## 警告

- 解锁 bootloader 清空全部数据。刷机前全分区备份，尤其
  **EFS / modem / persist**（丢了无信号且难恢复）。
- 原厂 `fastboot flash userdata` 在该机是 no-op，必须 TWRP 内 dd 写并校验。
- 电池是 2016 年老电芯：先查鼓包；常开浮充 50%，不要满电发热长期插电；
  无电池不能跑。电池耗尽关机后来电自启大概率不成立，须实测。
- 只写 boot/userdata 白名单分区；不动 recovery（TWRP 是救砖通道）、
  不动 persist/EFS、首版不动 sdf5。
