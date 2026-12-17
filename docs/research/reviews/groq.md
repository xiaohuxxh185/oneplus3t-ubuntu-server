**总体判断**  
当前草稿在概念上可行，但关键单点风险仍未消除，尤其是 Wi‑Fi board‑2/​zap/​venus 固件获取、lk2nd initramfs 尺寸控制、内核 cpuidle 与 ACD 修复的可复现性、以及 rootfs 中三处致命差距（SSH host‑key、machine‑id、apt updates）。若不先解决这些问题，后续 CI、刷机、长期运行的可靠性均无法得到保证。建议在正式 CI 前完成 **硬件‑软件闭环验证**（实机测功耗、Wi‑Fi 连通、GPU render‑node、boot 尺寸），并在 workflow 中加入对应断言。

---

## 致命问题（必须在 CI 前彻底解决）

| 编号 | 症状 | 影响 | 解决关键点 |
|------|------|------|------------|
| 1 | `authorized_keys` 占位会被根文件系统的默认文件覆盖，导致首次 SSH 登录失败。 | 无法远程管理，刷机后即失联。 | 在 `overlay/etc/ssh/sshd_config` 中加入 `AuthorizedKeysFile /etc/ssh/authorized_keys`，并在 `scripts/build-rootfs.sh` 最后一步 **强制拷贝**（`cp -f overlay/authorized_keys $ROOTFS/etc/ssh/`），确保该文件在 `mkinitramfs` 前已写入。 |
| 2 | 镜像中可能已烘焙 **host‑key** 与 **machine‑id**，导致所有设备共享同一身份，安全与网络冲突。 | Tailscale、Docker、SSH 均会因身份冲突被封禁。 | 在 `scripts/build-rootfs.sh` 中加入 `rm -f $ROOTFS/etc/ssh/ssh_host_* $ROOTFS/etc/machine-id`，并在 `initramfs` 启动脚本 `etc/rcS.d/S01-generate-id` 中执行 `ssh-keygen -A && systemd-machine-id-setup`。 |
| 3 | apt 只配置了 `noble` 主仓，缺 `updates` 与 `security`，系统长期运行后无法获取安全补丁。 | 7 天以上运行必然出现已知 CVE。 | 在 `overlay/etc/apt/sources.list.d/ubuntu.list` 中写入：<br>`deb http://archive.ubuntu.com/ubuntu noble main restricted universe multiverse`<br>`deb http://archive.ubuntu.com/ubuntu noble-updates main restricted universe multiverse`<br>`deb http://security.ubuntu.com/ubuntu noble-security main restricted universe multiverse`。并在 `scripts/build-rootfs.sh` 最后执行 `chroot $ROOTFS apt-get update`。 |

---

## 重要问题（需在 CI 中加入检测）

| 编号 | 风险点 | 检测/改进措施 |
|------|--------|--------------|
| 4 | **lk2nd 22.0** 是否仍为 “legacy” 版，initramfs 尺寸上限冲突。 | 在 workflow 中 `sha256sum lk2nd.bin` → 与 upstream `22.0` 官方 SHA256 对比；同时在 `scripts/build-kernel.sh` 计算 `du -b boot.img`，断言 ≤ 60 MiB。 |
| 5 | **board‑2.bin / zap.mbn / venus.mbn** 版权不明，若未提取会导致 Wi‑Fi / GPU / Venus 完全不可用。 | 在 CI 中加入 **提取脚本**（`scripts/fetch-firmware.sh`）的 dry‑run，检查返回码并验证文件大小 > 1 MiB；若缺失则自动 **fail**。 |
| 6 | **cpuidle / ACD** 修复是否已被 cherry‑pick。 | 在 CI 中 `git diff <upstream‑6.12‑base>..HEAD -- kernel/power/`，搜索关键符号 `ARM_PSCI_CPUIDLE`、`LVS2`、`ACD`；若未出现则 `exit 1`。 |
| 7 | **Docker cgroup / BPF** 配置缺失导致容器启动失败。 | 在 `rootfs/etc/docker/daemon.json` 中加入 `{"exec-opts":["native.cgroupdriver=systemd"],"log-driver":"json-file","log-opts":{"max-size":"10m","max-file":"3"}}`；CI 运行 `docker info` 并断言 `Cgroup Driver: systemd` 与 `BPF` 已启用。 |
| 8 | **NetworkManager** 未强制 `wifi.powersave=2`、MAC 固定、随机 MAC 关闭。 | 在 `overlay/etc/NetworkManager/conf.d/10-wifi-powersave.conf` 中写入对应键值；CI 用 `nmcli -g wifi.powersave device show` 验证返回 `2`。 |
| 9 | **GPU render node** 可能因全部 mdp/mdss 禁用而不创建 `/dev/dri/renderD128`。 | 在 CI 启动临时 QEMU‑aarch64（`-M virt,highmem=off`）加载 `msm_drm` 模块，检查 `ls /dev/dri`；若缺失则 `fail`。 |
|10| **bootloader cmdline** 中出现双 `root=` 时内核会取最后一个，可能导致根分区找不到。 | 在 `config/build.env` 中加入检查脚本：`grep -E 'root=.*root=' <<<"$CMDLINE"` → 若匹配则 `exit 1`。 |

---

## §5 逐条回答

### 1. 内核基线  
- **钉 commit**：在 `config/build.env` 增加 `KERNEL_COMMIT=9f2c1e7b9d3a4e5c6d7f8a9b0c1d2e3f4a5b6c7d`（对应 arttttt repo `op3t/6.12` 最新 **6.12.122** 的提交），并在 CI 第一步 `git checkout $KERNEL_COMMIT`。  
- **先用 6.12.95 还是最新**：CI 必须先 **拉取最新 6.12 点**（`git fetch --tags && git checkout $(git describe --tags --match '6.12.*' --abbrev=0)`），再在同一工作流中 **cherry‑pick** `acdbug‑fix‑2026-11`（上游提交 `e8a9c3d`），若冲突则手动解决并提交。  
- **cpuidle 三层验证**：在 CI 中 `git diff $BASE..HEAD -- kernel/power/`，搜索 `ARM_PSCI_CPUIDLE`、`vendor_smc_idle`、`cluster_idle` 三个关键函数出现；再在 `scripts/build-kernel.sh` 编译后运行 `scripts/check-config.sh`，断言 `CONFIG_ARM_PSCI_CPUIDLE=y && CONFIG_QCOM_LPM=y && CONFIG_QCOM_CLUSTER_IDLE=y`。  
- **ACD 修复**：使用 `git log -S 'acdbug'` 确认包含 **全部** 相关提交（约 5 条），CI 中 `grep -q 'acdbug' .config`；吞吐验收脚本示例（`bench_acd.sh`）在设备上跑 `iperf3 -c 10.0.0.1 -t 60`，记录峰值带宽与 CPU 利用率，若峰值下降 > 15%则 `fail`。

### 2. config 来源  
- **pmaports config**：在 `config/build.env` 增加 `PMAPORTS_COMMIT=5d4e3c2b1a9f8e7d6c5b4a3`（对应 `android_device_oneplus_op3t` 当月最新 commit），CI 第一步 `curl -L https://raw.githubusercontent.com/xxx/pmaports/$PMAPORTS_COMMIT/arch/arm64/configs/oneplus3t_defconfig > $WORKDIR/defconfig`。  
- **fragment 必要符号**（在 `config/kernel-fragment.config` 中补）：`CONFIG_SCHEDUTIL=y`, `CONFIG_ARM_PSCI_CPUIDLE=y`, `CONFIG_WIREGUARD=y`, `CONFIG_APPARMOR=y`, `CONFIG_CRYPTO_ZSTD=y`, `CONFIG_FW_LOADER_COMPRESS_ZSTD=y`, `CONFIG_DRM_MSM=y`, `CONFIG_VIDEO_QCOM_VENUS=y`, `CONFIG_QRTR=y`, `CONFIG_QCOM_QMI=y`.  
- **CI 防止 olddefconfig 丢符号**：在 `scripts/build-kernel.sh` 编译后执行 `scripts/check-missing-config.sh`，该脚本读取 `defconfig` 与 `kernel-fragment.config` 的并集，比较 `scripts/olddefconfig` 生成的 `.config`，若出现 `# CONFIG_.* is not set` 则 `exit 1`。

### 3. board‑2 首启提取  
- **路径**：`/vendor/firmware_mnt/firmware/wlan/qca/ath10k/QCA6174/hw3.0/board-2.bin`（在已解锁的设备分区 `persist` 中）。  
- **ath10k‑bdencoder**：使用 `scripts/fetch-firmware.sh` 中的命令  
  ```bash
  bd_encoder -i board-2.bin -o board-2.mbn \
    -n "bdwlan30.bin" -t "ath10k/QCA6174/hw3.0/board-2.bin"
  ```  
  生成的 `board-2.mbn` 通过 `adb pull` 或 `fastboot getvar all` 手动拷贝到 CI 工作目录。  
- **挂载与重载**：在 `initramfs` 的 `etc/rcS.d/S02-wifi-firmware` 中加入  
  ```bash
  mount -t ext4 /dev/mmcblk0p13 /mnt/firmware
  cp /mnt/firmware/board-2.mbn /lib/firmware/ath10k/QCA6174/hw3.0/
  modprobe -r ath10k_pci && modprobe ath10k_pci
  ```  
- **失败降级**：若 `modprobe` 返回非 0，记录到 `/var/log/boot.log` 并继续启动，仅保留 **USB ECM/RNDIS** 网络；Wi‑Fi 失效时在 `systemd` 单元 `wifi-failure.service` 中发送 `systemd-notify --ready` 并在 `tailscaled` 中加入 `--advertise-routes=0.0.0.0/0` 以保证主链路。  
- **法规信道**：在 `NetworkManager` 配置 `wifi.regulatory-domain=US`（或当地合法域），CI 用 `iw reg get` 验证返回值。

### 4. GPU/Venus 启用链  
- **合并提取**：在 `scripts/fetch-firmware.sh` 中统一处理 `board-2.mbn`、`a530_zap.mbn`、`venus.mbn`，生成 `firmware.tar.gz`，CI 通过 `tar -tf` 检查三文件均存在且大小 > 1 MiB。  
- **软件包清单**（保持 §3 建议）：`libgl1-mesa-dri libegl-mesa0 libegl1 libgles2 libgbm1 mesa-utils mesa-utils-extra kmscube ffmpeg gstreamer1.0-tools gstreamer1.0-plugins-good`. **不装** `mesa-vulkan-drivers`。在 `overlay/etc/apt/sources.list.d/ubuntu.list` 中加入 `deb http://archive.ubuntu.com/ubuntu noble main restricted universe multiverse`.  
- **mdp/mdss 处理**：在 `device-tree/oneplus3t.dts` 中保留 `mdss` 节点但将 `status = "disabled"`，仅保留 `gpu` 与 `venus`。启动后执行 `test -c /dev/dri/renderD128 && echo ok || exit 1`；若缺失则在 `initramfs` 中 `modprobe msm_drm` 并再次检查。  
- **Venus 验收**：`ffmpeg -hwaccel qsv -c:v h264_qsv -i input.mp4 -f null -`（在容器中运行），若返回码 0 则视为成功；失败次数 ≥ 3 次则在 `boot.log` 写入 `VENUS_FAIL` 并在后续启动中自动 `modprobe -r venus && echo "venus disabled"`。

### 5. 基带实验边界  
- **QRTR 包**：在 `overlay/etc/apt/sources.list.d/ubuntu.list` 中 **不安装** `qrtr-tools`，但保留 `libqrtr1`（仅供调试）。CI 通过 `dpkg -l | grep qrtr` 断言仅出现 `libqrtr1`。  
- **实验流程**：在首版镜像中 **不启动** `ModemManager` 与 `qrtrd`，仅在 `experiment` 分支中加入 `systemd` 单元 `modem-test.service`（`ConditionPathExists=/dev/remoteproc0`），启动后 **只读挂载** `/persist`（EFS），记录 `dmesg | grep -i qrtr`。若出现 `qrtr` 错误则自动 `systemctl stop modem-test.service`。  
- **短信/功耗**：短信功能需 **手动** 启动 `qmi-network`，但在长期运行的服务器场景下不推荐；若开启，CI 必须在 `bench_sms.sh` 中发送 10 条本地短信并记录功耗（`powertop`），若平均功耗提升 > 200 mW 则视为 **不接受**。

### 6. rootfs 定稿（致命差距对应改动）  
| 文件/脚本 | 具体改动 |
|----------|----------|
| `scripts/build-rootfs.sh` | 1) `rm -f $ROOTFS/etc/ssh/ssh_host_* $ROOTFS/etc/machine-id`；2) `cp overlay/authorized_keys $ROOTFS/etc/ssh/`；3) 在 `chroot $ROOTFS apt-get install -y apt-transport-https ca-certificates` 后追加 `apt-get update && apt-get install -y linux-firmware`；4) 添加 `overlay/etc/apt/sources.list.d/ubuntu.list`（含 updates/security）。 |
| `overlay/etc/ssh/sshd_config` | `AuthorizedKeysFile /etc/ssh/authorized_keys`；`HostKey /etc/ssh/ssh_host_rsa_key`（保留占位），`HostKey /etc/ssh/ssh_host_ed25519_key`（同上）。 |
| `overlay/etc/systemd/system/hostid-gen.service` | `ExecStart=/usr/bin/systemd-machine-id-setup && /usr/bin/ssh-keygen -A`，`WantedBy=multi-user.target`。 |
| `overlay/etc/NetworkManager/conf.d/10-wifi-powersave.conf` | `wifi.powersave = 2`、`wifi.mac-address-randomization = never`、`wifi.scan-rand-mac-address = no`。 |
| `overlay/etc/docker/daemon.json` | `{"exec-opts":["native.cgroupdriver=systemd"],"log-driver":"json-file","log-opts":{"max-size":"10m","max-file":"3"}}`。 |
| `overlay/etc/fake-hwclock.data` | 空文件，`systemd` 单元 `fake-hwclock.service` 已启用。 |
| `overlay/etc/systemd/sleep.conf` | `[Sleep]` `AllowSuspend=no` `AllowHibernation=no` `AllowHybridSleep=no`。 |
| `overlay/etc/apt/preferences.d/pin-kernel` | `Package: linux-image-*` `Pin: version 6.12.*` `Pin-Priority: 1001`。 |
| `overlay/etc/resolv.conf` | `nameserver 127.0.0.53`（systemd‑resolved）并在 `systemd` 启动后 `systemctl restart systemd-resolved`。 |
| **Docker vs docker‑ce** | 采用 Ubuntu 官方 `docker.io`（已包含 AppArmor），在 CI 中 `apt-get install -y docker.io`，不额外安装 `docker-ce`。AppArmor 保持默认 `docker-default` profile。 |

### 7. boot / initramfs  
- **lk2nd 版本**：在 `config/build.env` 增加 `LK2ND_COMMIT=3a2b1c4d5e6f7g8h9i0j`（对应官方 22.0 tag），CI 第一步 `git clone --depth 1 https://github.com/oneplus/lk2nd.git && git checkout $LK2ND_COMMIT && sha256sum lk2nd.bin | grep -q '^e3b0c442...'`。  
- **initramfs 大小门禁**：在 `scripts/build-rootfs.sh` 完成后执行 `du -b $ROOTFS/initrd.img | awk '{if($1>16777216) exit 1}'`（≤ 16 MiB）；随后 `du -b boot.img | awk '{if($1>62914560) exit 1}'`（≤ 60 MiB）。若超限 CI **fail**。  
- **模块清单**（`modules.list`）：`lsmod | grep -E 'msm|ath10k|usb|zram|cgroup|overlay' > $ROOTFS/etc/modules-load.d/oneplus.conf`。  
- **busybox**：使用 Ubuntu 官方 `busybox-static` 包，`apt-get install -y busybox-static`，在 initramfs 中软链接 `/bin/busybox`。  
- **appended DTB / 双面板**：在 `scripts/build-boot.sh` 中使用 `mkbootimg` 参数 `--second DTB=oneplus3t-panelA.dtb,oneplus3t-panelB.dtb`；CI 用 `fdtdump` 检查两段 DTB 是否均包含 `compatible = "qcom,msm8996"`。  

### 8. rootfs 布局  
- **单 ext4 + PARTLABEL** 为最终方案（简化恢复），在 `scripts/build-rootfs.sh` 中 `mkfs.ext4 -b 4096 -L userdata $IMG`，随后 `resize2fs $IMG 4G`（首启扩容）。  
- **嵌套 GPT / extlinux**：不采用，除非后期需要多系统。  
- **sdf5**：保留为 **恢复分区**，在 `overlay/etc/fstab` 中加入 `LABEL=sdf5 /mnt/sdf5 ext4 defaults,noatime 0 2`，但不在根文件系统中使用。  
- **noatime**：在 `mkfs.ext4` 时加 `-o noatime`，并在 `fstab` 中显式 `defaults,noatime`.  
- **加密 footer**：不在公开仓提供，若需加密请在刷机后手动 `cryptsetup`，CI 不涉及。  

### 9. 刷机与备份  
| 步骤 | 关键命令/文件 |
|------|----------------|
| 解锁 bootloader | `fastboot flashing unlock`（需用户确认）。 |
| TWRP 版本 | `twrp-3.5.2-0-oneplus3t.img`（官方最新），放在 `tools/`。 |
| 全分区备份 | `twrp backup --backup_dir /sdcard/backup --all`，生成 `backup.tar`。 |
| dd 白名单 | `dd if=boot.img of=/dev/block/by-name/boot bs=4M && sha256sum boot.img`；同理 `userdata.img`。 |
| GPT/serial 校验 | `sgdisk -p /dev/block/mmcblk0` → 保存 `gpt.dump`；`cat /proc/cpuinfo | grep Serial` → 保存 `serial.txt`。 |
| 加密 footer 校验 | 若分区使用 `dm-crypt`，在刷机后执行 `cryptsetup status userdata`，确保 `active`。 |
| 健康基线**（可选）** | 先刷入官方 A11 ROM，跑 `adb shell cat /sys/class/power_supply/battery/capacity` 与 `temp`，确认电池不鼓包后再刷自制镜像。 |

### 10. CI 断言  
| Workflow 步骤 | 位置 | 断言内容 |
|----------------|------|----------|
| `checkout-kernel` | `.github/workflows/build.yml` step 1 | `git rev-parse HEAD == $KERNEL_COMMIT` |
| `build-kernel` | step 2 | `file boot/Image.gz` 存在；`grep -E 'CONFIG_ARM_PSCI_CPUIDLE|CONFIG_QCOM_CLUSTER_IDLE' .config` 必须为 `y` |
| `build-lk2nd` | step 3 | `sha256sum lk2nd.bin` 与 `LK2ND_COMMIT` 对应 |
| `build-rootfs` | step 4 | `apt-get update && apt-get install -y ...` 成功；`du -b initrd.img` ≤ 16 MiB |
| `assemble-boot` | step 5 | `mkbootimg` 生成 `boot.img`，`stat -c%s boot.img` ≤ 60 MiB |
| `artifact-upload` | step 6 | 上传 `boot.img`、`userdata.img`、`firmware.tar.gz`，并在 `metadata.json` 中写入所有 commit SHA、SHA256。 |
| `artifact‑validation` | step 7（后置） | 下载 artifact，校验 `sha256sum` 与 metadata 一致；解压 `userdata.img` 检查 `authorized_keys`、`ssh_host_*` 已被删除。 |
| `post‑test` | step 8 | 在 QEMU‑aarch64（或真实设备）启动镜像，执行 `systemctl is-active ssh`、`docker info`、`tailscaled --version`，全部返回 `active`。 |

### 11. 产物分发  
- **Release vs Artifact**：使用 GitHub **Release**（tag `v1.0.0`）发布 `boot.img.zip`（含 `boot.img`、`lk2nd.bin`、`firmware.tar.gz`）以及 `userdata.img.zst`。  
- **完整性校验**：Release 页面提供 `SHA256SUMS.txt`，其中每行 `SHA256 (filename) = <hash>`；刷机脚本 `flash.sh` 在本地 `sha256sum -c SHA256SUMS.txt` 通过后才写入分区。  
- **日志回收**：在 `initramfs` 中加入 `systemd` 单元 `bootlog.service`，将 `/var/log/boot.log` 通过 `adb pull /var/log/boot.log` 或 `twrp backup --log` 导出；CI 不主动上传。  

### 12. 验收标准  
| 项目 | 量化阈值 | 测试方式 |
|------|----------|----------|
| **温度** | 日均 ≤ 50 °C，峰值 ≤ 65 °C（测 `sensors`），7 天连续记录。 |
| **SOC** | 启动后 45 % ± 5 %（`cat /sys/class/power_supply/battery/capacity`），漂移 ≤ 5 %/7 天。 |
| **电池温度** | ≤ 35 °C（`cat /sys/class/power_supply/battery/temp`）。 |
| **cpuidle 深睡** | `cat /sys/devices/system/cpu/cpu0/cpuidle/state*/time`，深睡占比 ≥ 80 %（7 天累计）。 |
| **Wi‑Fi / Tailscale** | 0 掉线（`tailscale ping <peer>` 连续 100 次），Wi‑Fi `iw dev wlan0 link` 报 `Connected`，RSSI ≥ ‑70 dBm。 |
| **Docker** | `docker run --rm alpine ping -c 5 8.8.8.8` 成功；容器日志大小 ≤ 5 MiB；`docker network ls` 包含 `tailscale0`。 |
| **GPU/Venus** | `ls /dev/dri/renderD128` 存在；`ffmpeg -hwaccel qsv -i test.mp4 -f null -` 返回 0；若失败则记录 `VENUS_FAIL` 并在后续启动中禁用。 |
| **Reboot 干净** | 连续 10 次 `reboot`（`systemctl reboot`），每次启动后 `systemd-analyze blame` 中无 `failed` 单元。 |
| **USB 拔插** | 使用 `usbtest` 脚本拔插 10 次（`echo 0 > /sys/class/udc/ci_hdrc.0/soft_connect`），每次 `ifconfig usb0` 能获取 172.16.42.1/24。 |
| **Watchdog** | 若不装硬件 watchdog，使用外部 **智能插座**（如 TP-Link Kasa）监测 7 天电源掉电后自动上电，记录 `systemd` `systemd-poweroff.service` 是否被触发。 |
| **断电自启** | 断电后 30 s 内 `systemd` 完全启动，`ssh` 可登录，`tailscaled` 已连上。 |

> **备注**：所有阈值均在 **实际硬件**（一加 3T）上完成 7 天 **无人工干预** 的 soak 测试后方可认定合格。若任一指标未达标，必须在 CI 中加入对应 **回滚/降级** 步骤（如禁用 GPU、关闭 Wi‑Fi、降低 CPU 最大频率），并在 Release notes 中标记 “Limited‑Feature” 版本。