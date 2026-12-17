### 总体判断
本方案以主线 6.12 LTS + lk2nd 运行无头 Ubuntu 24.04 的技术路线方向正确，符合免除 Android 框架和 Halium 依赖的目标。但当前草稿存在多处**内部口径冲突、关键编译参数遗漏、固件与闭源 blob 依赖处理模糊、首启安全机制缺失**等致命缺陷。若直接执行，将导致内核静默丢配置、WiFi/GPU 固件加载失败、SSH 鉴权被覆盖及刷机风险。必须在固化前修正上述冲突。

---

### 致命问题
1. **授权与闭源 Blob 合规风险**：方案在 §1 声明“定制校准文件不进仓、不烘焙镜像”，但在 §2 与 §3 又提及通过 `scripts/fetch-firmware.sh` 下载或首启提取 `board-2.bin`、`a530_zap.mbn`、`venus.mbn`。若无合法来源或下载脚本依赖未知外部源，会导致 CI 失败或法律合规问题。
2. **内核 RELEASE 不一致导致的启动失败**：§3 明确指出“LOCALVERSION 漏 `-msm8996` 已有实测翻车：内核 release 与模块目录不一致，initramfs 缺模块、无网络”。而 `config/kernel-fragment.config` 仅写了 `-msm8996`，脚本未在编译后校验 `UTS_RELEASE` 与 modules 目录是否绝对匹配。
3. **SSH 鉴权与安全漏洞**：§2 指出“占位 authorized_keys 可能覆盖注入公钥；SSH host key/machine-id 可能烘焙进镜像”。若镜像中直接烘焙了默认的 `machine-id` 或空密码/弱占位公钥，所有通过同一 CI 构建的设备将拥有相同的 SSH Host Key 和 machine-id，且可能导致无法登录。

---

### 重要问题
1. **initramfs 与 boot 分区体积冲突**：lk2nd 占 512KiB，boot 分区共 64MiB。草稿要求 `initramfs ≤16M`，但未对 `Image.gz` + `DTB` + `initramfs` 的总大小设定硬性门禁（需严格控制在 50MiB 以内）。
2. **GPU 显示通路与 Render Node 冲突**：草稿要求“默认启用 Adreno 530 + Venus 加速，禁用显示通路”，但未验证关闭 MDP/MDSS/DSI 后， Mesa 是否仍能正确初始化 `/dev/dri/renderD128` 进行离屏渲染，存在盲目配置风险。
3. **首启分区挂载与 UFS 对齐**：userdata 分区为 4Kn UFS，草稿要求 `block 4096`，但未在 `scripts/build-rootfs.sh` 中对 mkfs.ext4 强制指定 `-b 4096`，可能导致对齐失效和性能下降。

---

### 逐条回答 §5 的 12 问

1. **内核基线**：
   - 钉死 `arttttt/linux-op3t` 的特定 commit（如最后一次通过验证的 LTS 95 对应 commit），暂不盲目追新 6.12 最新 point。
   - 用 `git diff` 比对 arttttt 分支与主线的 `arch/arm64/boot/dts/qcom/msm8996.dtsi` 及 cpuidle 相关提交。
   - ACD 修复必须采用明确的 cherry-pick 策略；吞吐验收脚本通过 `glmark2-es2 --off-screen` 或 `ffmpeg` 硬解基准测试来断言。
2. **config 来源**：
   - 采用 `arm64 defconfig` + `config/kernel-fragment.config` 的方式，不依赖未知版本的 pmaports config。
   - fragment 必须显式补全：`CONFIG_SCHED_SMT=y`（或 schedutil 相关）、`CONFIG_ARM_PSCI_CPUIDLE=y`、`CONFIG_WIREGUARD=y`、`CONFIG_APPARMOR=y`、`CONFIG_CRYPTO_ZSTD=y`、`CONFIG_FW_LOADER_COMPRESS_ZSTD=y`、`CONFIG_DRM_MSM=y`、`CONFIG_VIDEO_QCOM_VENUS=y`、`CONFIG_QRTR=y`。
   - CI 在 `olddefconfig` 后使用 `scripts/kconfig/conf --silentoldconfig` 并用 `grep` 断言关键 CONFIG 是否成功写入 `.config`。
3. **board-2 首启提取**：
   - `bdwlan30.bin` 确切路径为 `/lib/firmware/qcom/qca6174/bdwlan.bin`（需重命名为 `board-2.bin`）。
   - CI/首启脚本不直接下载闭源 blob，而是从本地分区（如 `/dev/disk/by-name/modem`）提取或由用户通过 USB 挂载传入。
   - 失败时降级为仅 USB 网卡启动并写 systemd 状态告警；WiFi 法规域通过 `iw reg set CN` 验收。
4. **GPU/Venus 启用链**：
   - zap/venus 固件从本地设备提取，不进公开仓。
   - 包清单严格采用 §3 建议的 Mesa 最小离屏渲染集。
   - 保留 MDP/MDSS 驱动节点、仅禁用 DSI/PHY 以确保 `/dev/dri/renderD128` 正常创建。
   - 验收命令：`glmark2-es2 --off-screen`，失败降级阈值：无 renderD128 时卸载 mesa 驱动并记录 journal。
5. **基带实验边界**：
   - QRTR 仅作实验阶段手动安装，首版镜像**不预装**。
   - EFS 必须只读挂载；L1-L5 门禁：先验证 `qrtr-ns` 枚举，再测 `rmtfs`。短信与蜂窝数据暂不作为首版验收项。
6. **rootfs 定稿**：
   - apt pockets 显式补全 `updates` 和 `security`。
   - `resolved`/`timesyncd` 启用；`fake-hwclock` 必装；NM 设置 `wifi.powersave=2`、`ipv6.privacy=2`。
   - suspend mask 通过 systemd mask 掉 `sleep.target suspend.target hibernate.target hybrid-sleep.target`。
   - apt pin 锁死 `linux-image-*` 防止系统升级覆盖内核。
   - Docker 使用 `docker.io` 配合 `/etc/docker/daemon.json` 限制日志大小。
   - host key 与 machine-id 绝对不烘焙，由首启 systemd service 动态生成（`rm -f /etc/ssh/ssh_host_* && dpkg-reconfigure openssh-server` 及 `systemd-machine-id-setup`）。
   - AppArmor 默认安装但不强求严格强制模式。
7. **boot/initramfs**：
   - lk2nd 钉死 `v0.22.0`（校验 sha256）。
   - initramfs 模块清单通过 `etc/initramfs-tools/modules` 显式指定ufs、ext4、xhci 等必要驱动。
   - 3 个门禁：`initramfs.img ≤ 16MiB`、`Image.gz + DTB + initramfs ≤ 50MiB`、`combined-boot.img ≤ 64MiB`。
   - 采用 appended DTB 方式将 oneplus3t DTB 追加至 `Image.gz` 后生成 boot.img。
8. **rootfs 布局**：
   - 定稿单 ext4 分区挂载至 `PARTLABEL=userdata`，mkfs 强制 `-b 4096`。
   - 首启扩容脚本：检查 `/` 是否小于分区大小，若是则执行 `resize2fs /dev/disk/by-name/userdata`。
   - `noatime` 写入 `/etc/fstab`。
9. **刷机与备份**：
   - 解锁：`fastboot oem unlock`（注意清数据）。
   - TWRP 3.7.x 刷入。
   - 全分区备份：通过 TWRP 备份 `modemst1`, `modemst2`, `fsc`, `fsg`, `persist`, `modem`, `boot` 并计算 sha256 传至宿主机。
   - 白名单仅允许写 `boot` 与 `userdata`。
10. **CI 断言**：
    - workflow 文件放 `.github/workflows/build.yml`。
    - 断言步骤：检查 `cat /sys/module/kernel/parameters/...`、检查 `zgrep CONFIG_... .config`、比对 `kernel-release` 文件与 `uname -r` 预期字符串。
11. **产物分发**：
    - 产物以 GitHub Release 形式发布分卷压缩包（`zstd` 分卷，单卷 45MiB 以适应限制）。
    - 刷机端提供校验脚本核对 sha256sum。
12. **验收标准**：
    - 定量门槛：待机温度 ≤ 45°C，CPU 频率调频器采用 `schedutil`，cpuidle 深睡状态占比 ≥ 80%。
    - 稳定性：连续 7 天无丢包、Docker 容器重启后自启动、Tailscale 保持连通。

---

### 建议定稿改动（具体到文件、参数、命令）

1. **修改 `config/build.env`**：
   ```env
   KERNEL_COMMIT="<填入具体的arttttt分支commit sha>"
   LK2ND_VERSION="v0.22.0"
   MKBOOTARGS="--base 0x80000000 --pagesize 4096 --kernel_offset 0x00008000 --ramdisk_offset 0x02200000 --tags_offset 0x02000000 --header_version 0"
   ```

2. **修改 `scripts/build-rootfs.sh`（解决 SSH 鉴权与 machine-id 烘焙）**：
   在 chroot 结束前清理并加入首启生成服务：
   ```bash
   rm -f /etc/ssh/ssh_host_*
   rm -f /etc/machine-id
   touch /etc/machine-id
   ```
   新增 `/etc/systemd/system/firstboot-init.service`：
   ```ini
   [Unit]
   Description=Firstboot Initialization
   After=local-fs.target

   [Service]
   Type=oneshot
   ExecStart=/usr/local/bin/firstboot-init.sh
   RemainAfterExit=true

   [Install]
   WantedBy=multi-user.target
   ```
   `/usr/local/bin/firstboot-init.sh` 内容：
   ```bash
   #!/bin/bash
   systemd-machine-id-setup
   dpkg-reconfigure openssh-server
   resize2fs /dev/disk/by-name/userdata
   systemctl disable firstboot-init.service
   ```

3. **修改 `config/kernel-fragment.config`（补全漏掉的核心 CONFIG）**：
   追加以下配置项：
   ```kconfig
   CONFIG_ARM_PSCI_CPUIDLE=y
   CONFIG_CPU_IDLE_GOV_MENU=y
   CONFIG_WIREGUARD=m
   CONFIG_APPARMOR=y
   CONFIG_CRYPTO_ZSTD=y
   CONFIG_FW_LOADER_COMPRESS_ZSTD=y
   CONFIG_DRM_MSM=y
   CONFIG_VIDEO_QCOM_VENUS=y
   CONFIG_QRTR=m
   ```

4. **修改 `scripts/build-kernel.sh`（增加内核版本严格断言）**：
   在编译完成后增加断言：
   ```bash
   BUILD_RELEASE=$(make kernelrelease)
   MODULES_RELEASE=$(cat include/config/kernel.release)
   if [ "$BUILD_RELEASE" != "$MODULES_RELEASE" ]; then
       echo "Error: Kernel release mismatch ($BUILD_RELEASE vs $MODULES_RELEASE)" >&2
       exit 1
   fi
   ```

---

### 验收标准
- **编译验收**：CI 必须通过内核版本断言、initramfs 大小断言（≤16MiB）及 boot.img 总大小断言（≤64MiB）。
- **启动验收**：通过 USB gadget 虚拟网卡（172.16.42.1）成功 SSH 登录，`uname -r` 与编译版本一致。
- **功耗与温度验收**：无头待机 24 小时，soc 表面温度稳定在 43-45°C 左右，cpuidle state 运行正常。
- **网络与服务验收**：Tailscale 连通，Docker 容器可正常桥接出网，重启后服务自动恢复。