# 跨项目对照审查（2026-12-17）

参考对象：postmarketOS/pmbootstrap+pmaports（oneplus3t/msm8996）、
arttttt/oneplus3t-pmos-server（同机实机服务器）、Mobian debos recipes、
Droidian debos rootfs-templates、lk2nd 上游。

## 对照表

| 项 | 别人怎么做 | 我们怎么做 | 差异与风险 | 建议 |
|---|---|---|---|---|
| rootfs 构建 | pmOS: pmbootstrap chroot+apk 包依赖闭包；Mobian/Droidian: debos recipe（debootstrap+apt action+overlay），包清单声明式 | mmdebstrap minbase+手写 PKGS+chroot apt 装 docker/tailscale | minbase 只含 required，apt/oomd/logrotate 这类 important/独立包靠人记，已连爆 3 次 | 保留 mmdebstrap，但 enable 列表与包清单做机器校验（unit→包映射断言，已部分落地）；或改 variant=important 换体积 |
| 服务启用 | pmOS: systemd preset（90-*.preset）+preset-all，wants 链会被 preset 擦除故不用手写链；Mobian: 包 postinst/preset | chroot systemctl enable+is-enabled 断言 | 我们在 chroot 里 enable 是对的（Ubuntu preset 默认 enable 大多服务）；风险是 unit 名/包缺失，已加断言 | 维持；新服务先查 unit 真名与所属包再进列表 |
| boot 打包 | pmaports deviceinfo 声明 mkbootimg 参数，pmbootstrap 自动写 512KiB lk2nd 偏移；lk2nd 上游确认偏移与 fastboot flash boot 语义 | vendored mkbootimg.py（LOS）+dd 拼 combined，magic 校验 | 一致；noble mkbootimg 包坏（gki）已绕开 | 维持；参数与 LOS BoardConfig 对照已做 |
| root 分区 | pmOS: userdata 内嵌 GPT 子分区，须 sector-size 4096，否则内核读不了嵌套 GPT（arttttt 实机踩过）；Mobian qcom 同嵌套 GPT+initramfs subpartitions hook | 单 ext4 直写 userdata，root=PARTLABEL=userdata，首启 resize2fs | 我们避开嵌套 GPT 与 4Kn 分区表问题，更简单；代价无 ESP/boot 分区，内核更新靠重刷 boot | 维持单 ext4 |
| initramfs | pmOS: initramfs hook 挂子分区+USB 网络调试 shell（telnet 172.16.42.1）；Mobian 移植: initramfs USB gadget NCM+ACM 诊断 | initramfs-tools MODULES=list 精简，含 usb_f_* 模块但无 gadget 救援脚本 | root 挂载失败时无网络救援，只能看串口/屏幕 | 待确认改项：加 initramfs hook 起 USB gadget+busybox shell（体积门禁 16MiB 内） |
| 固件 | pmaports: firmware-oneplus-oneplus3t 非自由包打包分发；Mobian/Droidian: droid-juicer 首启从 stock 分区提取 | 首启从 modem 分区提取 board-2/zap/venus，镜像零 blob | 与 droid-juicer 同路线，公开仓合规；提取失败 WiFi/GPU 降级不阻塞 | 维持 |
| host key/machine-id | Mobian/Droidian 镜像不烘焙身份，首启生成 | 删 host key+空 machine-id，ssh drop-in 首启 ssh-keygen -A | 一致；Ubuntu ssh.service 不自生成已修 | 维持 |
| WiFi | arttttt 实机：pcie_aspm=off pci=nomsi 写进 boot header cmdline；NM 关 powersave（90-op3t-wifi-powersave.conf） | cmdline 同参数；NM wifi.powersave=2+关随机 MAC | 一致；凭据首启 nmcli 手工连（无预置 SSID） | 维持；刷机后 USB gadget 先行配 WiFi |
| Docker 网络 | arttttt 实机两坑：nftables forward 只放 docker* 不放 br-<hash>；容器继承 Tailscale MagicDNS 100.100.100.100 不可达，daemon.json 设公共 DNS | nftables 只有 input 链 policy accept，forward 不拦，br 桥无碍；daemon.json 未设 dns | forward 无风险；DNS 风险在：tailscaled 接管 resolv 后容器可能继承 MagicDNS | 待确认改项：daemon.json 加 "dns": ["223.5.5.5","119.29.29.29"] |
| 电池浮充 | arttttt: 20 秒比例环调输入限流，目标约 50% | op3t-battery-guard 闭环约 50% | 一致 | 维持 |
| 时间 | arttttt: 无持久 RTC，preset 启用 timesyncd，UTC | fake-hwclock+timesyncd+time-wait-sync | 我们多 fake-hwclock 兜底 | 维持 |

## 结论

路线与同类自编译一致，单 ext4 与零 blob 首启提取是更稳的选择。
六次失败全是包清单/unit 名/工具包损坏类问题，根源是手写清单无机器校验；
预检断言补齐后同类问题应在构建早期暴露。两项待确认改项：
initramfs USB 救援、Docker daemon DNS，均不阻塞当前构建。
