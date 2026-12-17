# 刷机步骤（定稿，未实机验证）

> 前置：能传数据的数据线、能跑 fastboot/adb 的电脑、TWRP recovery 镜像、
> 已下载并校验 sha256 的 combined-boot-*.img 与 rootfs.ext4.zst 完整文件。
> 面板变体 s6e3fa3/s6e3fa5 未确认前，两个面板的 boot 镜像都备好；
> 每面板有 display-off（默认，无头）与 display-on（回退）两变体，
> 先刷 display-off，GPU renderD128 不出现再刷 display-on。
> 注意：panel 驱动（DRM_PANEL_SAMSUNG_S6E3FA3/FA5）当前未启用，
> display-on 变体点不亮本地屏，只能救 GPU render 节点；无头运行
> 不受影响，不要指望本地屏输出排障。
> 先读 docs/research/FOUR-PARTY.md 与 PRIORITY-WIFI-USB-CHARGING.md。

## 0. 硬件基线与备份（不可跳过）

- 当前系统先测：电池鼓包目检（后盖缝隙/屏幕翘起，已鼓包换电芯不上线）、
  充电、WiFi、USB、UFS 健康。
- 全分区备份**两份**并校验 sha256，至少：boot、recovery、
  **EFS（modemst1/modemst2/fsg/fsc）**、**modem**、**persist**。
  备份放电脑并确认可读。解锁会清数据。

## 1. 解锁 bootloader

```
adb reboot bootloader
fastboot flashing unlock   # 屏幕确认；清数据
```

本机屏幕损坏，解锁确认的按键操作方式需先演练/确认。

## 2. 刷 TWRP 并验证救砖路

```
fastboot flash recovery twrp.img
fastboot reboot recovery
adb devices   # 应显示 recovery
```

TWRP 分区之后不再动，它是刷机/救砖的 adb 通道。

## 3. 写 userdata（rootfs）——只写白名单分区

只允许写 **boot** 与 **userdata**。原厂 `fastboot flash userdata`
在 3T 上是 no-op 假成功，不要用。TWRP 内 dd：

```
sha256sum -c sha256sums
zstd -d rootfs.ext4.zst
adb push rootfs.ext4 /tmp/r.img
adb shell 'sha256sum /tmp/r.img'   # 与本地比对，防推送损坏
adb shell 'umount /data 2>/dev/null; dd if=/tmp/r.img of=/dev/block/bootdevice/by-name/userdata bs=1048576; sync'
# 写后读回校验：读回同等字节数比 sha256
adb shell 'dd if=/dev/block/bootdevice/by-name/userdata bs=1048576 count=<镜像MiB数> | sha256sum'
```

USB 大写入可能掉线：写操作放设备端后台执行（nohup），轮询完成标记；
先例脚本见 arttttt/oneplus3t-pmos-server build/install.sh flash()。
不用 `fastboot boot` 测主线内核：它绕过 lk2nd 的设备 fixup。

## 4. 刷 boot（lk2nd + 主线 boot image 合并镜像）

```
adb reboot bootloader
fastboot flash boot combined-boot-<panel>-display-off.img
fastboot reboot
```

boot 参数（已烘焙，2026-12-17 与 LOS 官方/Droidian/pmOS 成品
交叉对比）：base 0x80000000、pagesize 4096、kernel offset 0x8000、
header v0；lk2nd 占前 512KiB。ramdisk/tags offset 出 A/B 双变体：
默认镜像 ramdisk 0x01000000 / tags 0x100（全部实证成品一致，
先刷这个）；`-alt-offset` 后缀镜像为 LOS 22.2 BoardConfig 文本值
0x02200000 / 0x02000000（无成品实证），默认版首启无输出再换它。
cmdline 含 `root=PARTLABEL=userdata pcie_aspm=off pci=nomsi
usbcore.autosuspend=-1 apparmor=1 security=apparmor`。

## 5. 首次联网与验收（顺序：充电 → WiFi → USB gadget → OTG → 其余）

1. **充电先验**：`ls /sys/class/power_supply/` 应有 qcom-smbchg-usb、
   bq27541-0；插电 online=1；capacity/current_now/voltage_now/temp
   读数合理；限流三档手动验证后恢复守护，SOC 向 50% 收敛。
2. **USB gadget 救援**：USB 连电脑，电脑侧网卡设 172.16.42.2/24，
   `ssh ubuntu@172.16.42.1`（构建时注入的公钥）；ACM 串口
   （Linux ttyACM0 / Windows COM）serial-getty 可登录。
   若 root 分区挂载失败，initramfs 会自动起同地址 USB gadget
   救援（电脑侧 172.16.42.2/24 后 `telnet 172.16.42.1` 进 shell，
   修好重启）；也可 cmdline 加 `op3t.rescue=1` 强制进入。
   正常启动不开启 telnet。
3. **WiFi**：首启提取日志 `cat /var/log/op3t-firmware-extract.log` 与
   `/var/lib/op3t-firmware/*.status`；连 WiFi：
   `sudo nmcli dev wifi connect "<SSID>" password "<密码>"`
   （密码只在设备上输入，不进仓）；`iw dev wlan0 get power_save` 为 off。
4. **Tailscale**：`sudo tailscale up --accept-dns=false --accept-routes=false`
   按提示浏览器登录（不预置密钥）。
5. **OTG 扩展**：角色判定 → U 盘/网卡/Hub 逐类枚举 → 供电实测。
   host 模式与充电互斥，扩展时段用带电 Hub，SOC 低电量告警。
6. **其余**：`uname -a`（6.12.x-msm8996）、`docker run --rm hello-world`、
   GPU `ls /dev/dri/renderD128`、Venus `v4l2-ctl --list-devices`、
   重启后自动联网；最后 24h 浸泡 → 7 天常开 + 断电恢复实测。
7. **长睡深度**：首刷 cmdline 带
   `cpuidle_msm8996.msm8996_system_depth=1`（retention），因 depth 2
   的 system power collapse 需要 RPM/MPM 唤醒握手、主线没有，
   长睡可能不醒。验收顺序：先在 depth 1 下确认长待机可唤醒
   （SSH 断开重连、WiFi 不掉）；再运行时放开试 depth 2：
   `echo 2 | sudo tee /sys/module/cpuidle_msm8996/parameters/msm8996_system_depth`，
   观察数小时唤醒与温度；确认无长睡不醒后，下一轮构建去掉
   cmdline 参数固化。试 depth 2 期间确保能物理接触手机。

## 救砖

- 进 fastboot 重刷原厂 boot/recovery；userdata 写坏不影响 fastboot/TWRP。
- lk2nd 诊断：`fastboot oem log`。
- 恢复备份 boot + dd 回 userdata 备份；persist/EFS 永不覆盖。
