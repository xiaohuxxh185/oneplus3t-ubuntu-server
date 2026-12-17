# 同芯片 msm8996 其他设备 Linux 进度与自编译流程对照

> 2026-12-17。承 `SAME-SOC-PROJECTS.md`（项目盘点）与 `CROSS-PROJECT-AUDIT.md`（跨项目审查），本文件补构建流程层。

## 一、进度总览

| 设备 | mainline DTS | pmOS 等级 | 内核 | WiFi | USB | 充电 | GPU | 相机 | 活跃度 |
|---|---|---|---|---|---|---|---|---|---|
| 小米5 gemini | 有 | testing | 共享包 6.19.5；个人树 7.0 | Works 不稳 | 网络/OTG Works | Partial | 3D Works | Broken | 仍维护，2026 活跃 |
| 小米5s capricorn | 无 | 包未入仓 | 6.2 旧记录 | 未明 | 网络 Partial | 未明 | 未明 | 未明 | 停滞 |
| 小米5sPlus natrium | 有 | archived | 共享包 | 未明 | 未明 | charger 已更新 | 未明 | 未明 | 归档 |
| 小米 Note2 scorpio | 有 | testing 线 | 共享包 | 同 gemini 级 | 同级 | 同级 | 同级 | Broken | 共享包主力之一 |
| 一加3/3T | 有 | archived | 个人 6.12.95 实测 | 需 board-2 自制 | gadget Works | 限流可控 | freedreno | 放弃 | arttttt 个人维护 |
| 索尼 XZ kagura | 有 | not booting，无 pmaports 包 | 名义主线 | Broadcom brcmfmac，非 ath10k | FUSB301 | PMI8996 | zap 路径缺 | 无 | 停滞 |
| 索尼 XP dora | 有 | 共享包成员 | 共享包 | 未明 | 同 tone | PMI8996 | 同级 | 无 | 低活跃 |
| Pixel sailfish/marlin | 无 | not booting | 个人 ACK 6.18 | 双频通（实验树） | ADB/MTP 通 | SMB1351 并联不支持 | FD530 GLES | 不通 | 2026-11 个人实验 |
| LG G5 h850 | 无 | 无页 | 下游 4.4 LOS | — | — | 可拆电池 | — | — | LOS 22.2 活跃 |
| HTC10/努比亚Z11/乐视zl1/Moto Z | 无（zl1 archived downstream） | 无/归档 | 下游 3.18–4.4 | — | — | — | — | — | ROM 线停更或低活跃 |
| 三星 Tab S3 (APQ8096) | 未入主线清单 | 社区 | 7.3.1 | 通 | 网络通 | 通 | Venus 通 | 通 | 2026-11/12 活跃 |

结论：同芯片只有 gemini 还在 pmOS testing 维护线；OP3T 靠 arttttt 个人树实机服务器；其余或归档或无主线 DTS。我们钉 arttttt 6.12 分支是对的，长期补丁源看 msm8996-mainline staging 与 gemini 线。

## 二、逐设备构建流程要点

| 设备/项目 | 内核来源 | boot 打包 | rootfs 方式 | 固件处理 |
|---|---|---|---|---|
| gemini pmOS | linux-postmarketos-qcom-msm8996 共享包 | deviceinfo mkbootimg 参数 + lk2nd 512KiB 偏移 | pmbootstrap apk 依赖闭包，userdata 嵌套 GPT | nonfree-firmware 包；WiFi 用 linux-firmware 通用 board-2 |
| gemini 个人树 | Linux 7.0 自编译 | 原生 LK 直接 boot.img | Ubuntu rootfs 放 userdata | gitignored 自备 |
| natrium/oneplus3t pmOS | 同共享包 | 同上，双面板子包 | 同上，sector-size 4096 | firmware 包打包分发，board-2 自制未上游 |
| kagura/dora | 共享包成员 | 无 lk2nd 上游支持 | pmOS 名义 | tone DTS 无 firmware-name，zap 签名风险 |
| Pixel 实验树 | ACK 6.18 完整仓 | Android boot + GSI/vendor | Android 17 GSI，非 Linux rootfs | vendor bdwlan30 变体 |
| Tab S3 | kernel.org 7.3.1 | lk2nd + extlinux | pmOS/Arch ARM rootfs | 社区包 |
| 我们 OP3T | arttttt op3t/6.12-cluster-idle 钉 commit | vendored mkbootimg + lk2nd 偏移 | mmdebstrap Ubuntu 24.04 单 ext4 直写 userdata | 首启 modem 提取，镜像零 blob |

lk2nd 上游 msm8996 支持 9 台：LG G5/V20、一加3/3T、小米5/5s/5sPlus/Note2、Axon7。kagura/Pixel 不在列。extlinux 模式内核+initramfs+DTB 上限 50MiB，我们 boot.img 偏移方案更合适。

固件路径约定 `qcom/msm8996/<codename>/a530_zap.mbn` 与 `venus.mbn`，设备签名不可混用；gemini WiFi 靠 linux-firmware 通用条目，OP3T 必须自制 board-2（bdwlan30.bin 源 NON-HLOS.bin）。

## 三、与我们流程差异与可借鉴项

已一致：lk2nd 偏移、固件首启提取、WiFi cmdline、50% 浮充、host key 首启生成、initramfs USB 救援、Docker DNS。

本轮落地：**WiFi 开机竞态自愈**（gemini pmOS 实测 PCIe 链路迟到 76–86 秒靠 rescan 服务自愈）——新增 `op3t-wifi-rescan.service`：等 wlan 出现，30/60 秒 PCI rescan，90 秒重载 ath10k_pci，120 秒告警不阻塞。

待真机验证：USB PHY PLL 锁定失败重探测（gemini 60 秒后重探测 6a00000.usb）——我们 gadget 服务已有，首启观察再决定是否加。

不借鉴：嵌套 GPT（4Kn 坑）、extlinux（50MiB 上限）、打包分发非自由固件（公开仓合规）、Android GSI 路线。

## 四、证据链接

- https://github.com/msm8916-mainline/lk2nd/blob/main/Documentation/devices.md
- https://wireless.docs.kernel.org/en/latest/en/users/drivers/ath10k/boardfiles.html
- https://github.com/huabin1010/gemini-mainline-linux
- https://hackernoon.com/how-i-turned-a-oneplus-3t-into-a-postmarketos-home-server
- https://blog.ponder.work/2026/11/02/postmarketos-on-xiaomi-mi5/
- https://pkgs.nura.eco/package/v25.06/postmarketos/aarch64/device-oneplus-oneplus3t-nonfree-firmware

## 五、三路深挖补充（2026-12-17）

- pmaports：capricorn、kagura、dora 无已合入 device 包；zl1 是 downstream 3.18.140 例外；经典 pmaports 不依赖 lk2nd，lk2nd 是后来上游新增。已实测 boot 参数 base 0x80000000、pagesize 4096、append_dtb（一加3）。
- kagura WiFi 是 Broadcom brcmfmac PCIe，与 ath10k 路线完全不同，无 board-2 概念。
- 个人树：gemini 原生 LK 直启 boot v0、ramdisk +64MiB、boot-only 更新；Pixel ACK 6.18.66 + Android 17 GSI，非 Linux rootfs；Tab S3 固件提取清单最完整（a530_zap/venus/slpi/adsp + bdwlan30→board.bin + sns.reg，国家码工具），但 cpuidle 只有 WFI+cpu-sleep-0、高负载硬复位 issue 未闭环。
- 共同短板：四项目无一给出 cpuidle+thermal+待机电流+高负载防复位闭环；我们 arttttt cluster-idle 分支仍是唯一深睡实测。
