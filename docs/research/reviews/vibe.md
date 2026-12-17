# 代码落地评审：一加 3T Ubuntu Server（xiaohuxxh185/oneplus3t-ubuntu-server）

评审依据为评审包 + 本地仓库现状（仓库内目前只有评审包本身，`scripts/`、`config/`、`overlay/`、`.github/workflows/` 均尚未落地，以下改法按包内描述的草稿结构定位）。只评审，不改文件。

## 总体判断

路线（主线 6.12 + lk2nd + mmdebstrap noble 原生 rootfs + Actions arm64 原生编译 + 镜像零定制 blob）成立，不建议换 Halium/Termux 路线。但草稿离可推送状态差三类硬伤：一是 `config/build.env` 全部可变指针未钉死（内核 commit、pmaports config、lk2nd、firmware），CI 不可复现；二是 overlay 三处致命差距会导致首启进不去或 apt 安全更新为零；三是 CI 目前没有任何断言层，`LOCALVERSION` 翻车那类事故完全靠人工发现。建议按"先钉死指针 → 加断言 → 再谈刷机"的顺序推进，不要并行做刷机脚本。

## 致命问题

1. **authorized_keys 占位覆盖注入公钥**：overlay 里的占位文件会在 `SSH_AUTHORIZED_KEY` 注入前/后被覆盖，首启无人能登。改法见下文 overlay 部分，核心是 overlay 根本不放该文件，注入走构建钩子 + 首启单元双保险。
2. **SSH host key / machine-id 烘焙进镜像**：公开仓镜像带私钥等价于公开泄露。必须在 `build-rootfs.sh` 末尾断言删除，CI 二次断言。
3. **apt 只有 noble release pocket**：镜像出厂即无 security/updates。mmdebstrap 调用必须加 suites，且 CI 断言 `apt-get update` 后 `noble-security` 非空。
4. **内核分支未钉 commit + LOCALVERSION 三处一致性无断言**：这是已实测翻车项，CI 必须有 release 一致性断言（见 workflow 部分）。
5. **board-2.bin 单点风险仍悬**：`BOARD2_URL` 为空是正确方向，但"首启从本机分区提取"的脚本和降级边界（只 USB 网卡 + 告警）必须在首版落地，否则 WiFi 不通时整机不可达。

## 重要问题

- fragment 依赖 pmaports base config 静默丢符号：olddefconfig 后必须做"fragment 全量落地"校验，不能只抽查几个符号。
- initramfs 三门禁（16MiB / 50MiB / 60MiB）口径冲突且 lk2nd 22.0 是否 legacy 未核实：按最严门禁写断言，真机再收口径。
- GPU 启用链（a530_zap/venus 签名 blob）与 board-2 提取是同一类"首启提取"流水线，应合并而不是两套脚本。
- 基带 QRTR 包建议"装而不启"有包膨胀和误启风险，建议首版不装，实验进后置里程碑。
- `root=PARTLABEL=userdata` 被 bootloader cmdline 覆盖未实测：CI 只能断言 cmdline 字符串，真机验证放刷机清单。

## §5 逐条回答

**Q1 内核基线**：钉 `arttttt/linux-op3t` `op3t/6.12` 分支顶端具体 commit sha（含 cpuidle 修复那版），不要留在 6.12.95——95 落后约 27 个 point 且不含 ACD 修复。是否升 6.12 最新 point：先不必，分支顶端已含所需回移，升级 point 引入新回归风险，soak 稳后再评估。核实用命令：`git diff <base>..<top> -- drivers/cpuidle/ arch/arm64/kernel/cpuidle.c drivers/soc/qcom/` 逐提交看三层（ARM_PSCI_CPUIDLE、vendor SMC 深睡、cluster/system idle 及 smp.c IPI 守卫），CI 断言 `CONFIG_ARM_PSCI_CPUIDLE=y` 且 dts/diff 中 cluster idle 节点存在。ACD 修复先查上游 commit 是否单 cherry-pick 可合，不可合则全系列；吞吐验收脚本用 iperf3 单流 + 多流对照，断言实测带宽与 `cpufreq` 报告频率解耦（半频 bug 报告正常但实测半速）。

**Q2 config 来源**：pmaports config 钉 commit sha，不钉分支。fragment 必须显式补：`CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL=y`、`CONFIG_ARM_PSCI_CPUIDLE=y`、`CONFIG_WIREGUARD=m`、`CONFIG_SECURITY_APPARMOR=y`、`CONFIG_CRYPTO_ZSTD=y`、`CONFIG_FW_LOADER_COMPRESS_ZSTD=y`、`CONFIG_DRM_MSM=m`、`CONFIG_VIDEO_QCOM_VENUS=m`、`CONFIG_QRTR=m`、`CONFIG_QRTR_SMD=m`、`CONFIG_RPMSG_QCOM_SMD` 等。防 olddefconfig 静默丢：merge 后跑 `make savedefconfig`，用脚本比对 fragment 每个 key 在 `.config` 中的实际值（y/m 均算落地），任一缺失即非零退出——断言写在 `scripts/build-kernel.sh` 的校验段，CI step 名就叫 "fragment 全量落地断言"。

**Q3 board-2 首启提取**：路径与 bdencoder 参数未核实，不能写死——脚本必须探测多个候选路径（NON-HLOS 分区挂载后找 `bdwlan30.bin`），找不到即走降级分支：仅 USB gadget 网络 + `board2-extract-failed.service` 告警单元 + 日志回收。合并进同一首启流水线（见 Q4）。法规域/信道验收：`iw reg get` 断言 CN 域且信道列表非空，真机项。

**Q4 GPU/Venus 启用链**：能合并——首启提取脚本按清单提取 `bdwlan30.bin→board-2.bin`、`a530_zap.mbn`、`venus.mbn`，全部 sha256 记录到 `/var/log/op3t-firstboot-extract.log` 并回收。包清单照 §3 的 Mesa 最小集 + ffmpeg/v4l-utils/gstreamer，不装 mesa-vulkan-drivers。mdp/mdss 先禁用，但 CI 加 `dtc` 反编译断言 gpu=okay、mdp/dsi=disabled；renderD128 是否创建是真机未核实项，回退预案（保留 mdp/mdss 只关 DSI/PHY）写进脚本注释和验收清单，不写成事实。验收命令：`ffmpeg -hide_banner -encoders | grep -i venus`、`v4l2-ctl --list-devices` 看 venus 节点、Mesa 侧 `eglInitialize` 离屏 smoke；降级阈值：任一 crash/permission violation 即回退到不启 venus。

**Q5 基带实验边界**：首版不装 QRTR 一组包（默认禁用天然成立，装包只有误启风险），实验排首版之后。实验门禁：EFS 备份且 rmtfs 只读先行，按 L1（remoteproc 启动）→L2（QRTR 枚举）→L3（QMI）→L4（SIM/注网）→L5 逐级，每级独立开关单元和回滚脚本；短信目标不值得为首版引入复位/功耗风险，放弃蜂窝数据主链路不变。

**Q6 rootfs 定稿**：三处致命差距的具体落法见下文"建议定稿改动"。docker.io 先用（noble 官方仓维护省心），docker-ce 待比较后置；AppArmor 装（内核符号已要求，不装等于白开）。

**Q7 boot/initramfs**：lk2nd 钉 22.0 + release tarball sha256，CI 断言下载哈希；legacy 身份真机核实，CI 只断言 boot.img 总大小门禁。initramfs 模块清单由 `modules.dep` 生成白名单而非全量拷贝；busybox 用 noble 官方包静态版。三个门禁都写：initramfs ≤16MiB、kernel+initramfs+dtb 解压后 ≤50MiB、combined boot.img ≤60MiB（boot 分区 64MiB 减 lk2nd 512KiB 后的安全线），CI 三条 `stat` 断言。双面板各出一份 DTB，走 extlinux fdtdir 或 appended DTB 二选一，appended 未实测所以默认各出一份。

**Q8 rootfs 布局**：单 ext4 + `root=PARTLABEL=userdata` 定稿，嵌套 GPT 复杂度不值。sdf5 纳入救援/固件暂存（有 storage broken 个例，只放非关键数据）。首启扩容断言：`resize2fs` 不带数字 + `e2fsck -f` 先行，CI 在 loop 镜像上实际跑一遍扩容验证；noatime 写入 fstab 断言 grep；加密 footer 覆盖与否——无加密需求则断言镜像尾部无 LUKS magic。

**Q9 刷机与备份**：顺序：解锁（清数据）→ TWRP 全分区备份两份（至少 modemst1/2、fsc、fsg、persist、modem、boot、recovery，sha256 校验）→ 硬件健康基线（建议先刷仍维护的 A11 ROM 验硬件再回主线）→ 只写白名单分区 boot/userdata，脚本内硬编码 `ALLOWED="boot userdata"` 循环校验并打印分区表 → userdata 走 TWRP dd by-name（fastboot flash userdata 是假成功）→ sha256 读回校验 → GPT/serial 校验。救砖回退 = 恢复备份 boot + dd 回 userdata 备份。

**Q10 CI 断言**：拆三个 workflow：`build-kernel.yml`（断言 CONFIG、三处 release 一致、DTB 反编译、boot 大小、哈希）、`build-rootfs.yml`（断言 overlay 不变量、包清单、dpkg 存档、镜像内 build manifest）、`verify.yml`（两 artifact 衔接校验：rootfs 镜像内 `/etc/op3t-build.json` 的 kernel sha 与 kernel artifact 名一致，防拿错版本）。lk2nd/固件哈希进 `fetch` step 即时 `sha256sum -c`；actions 全部 `actions/checkout@v4` 式钉 sha 不钉 tag。

**Q11 产物分发**：GitHub Release 为主，artifact 分卷辅助。刷机端校验：发布页贴 sha256 清单，刷机脚本 `sha256sum -c` + 版本对应靠 manifest 比对；首启提取日志通过 USB gadget 或 Tailscale 上传回收。

**Q12 验收标准**：采用包内量化门槛：24h/7 天日均 ≤50°C、峰 ≤65°C；SOC 45–55% 且漂移 ≤5%（闭环读 bq27541）；电池 ≤35°C；cpuidle 深睡 residency ≥80%；WiFi/Tailscale 零掉线；Docker 三件套（容器出网、端口映射、重启后仍通且与 Tailscale 共存）；GPU/Venus 按 Q4 命令；reboot 干净；USB gadget 拔插 10 次无掉线。watchdog 按无狗设计，兜底选智能插座外部探活（比自研探活稳），断电自启测：插座断电 60s 上电后断言来电自启且服务全绿。

## 建议定稿改动（具体到文件/参数/命令/顺序）

### config/build.env
- 新增并钉死：`KERNEL_REPO` + `KERNEL_COMMIT=<full sha>`；`PMAPORTS_CONFIG_COMMIT=<sha>`（URL 模板保留但钉 commit）；`LK2ND_VERSION=22.0` + `LK2ND_SHA256=<hash>`；`LINUX_FIRMWARE_COMMIT=<sha>`；`BOARD2_URL=""` 保持空并加注释"定制 blob 禁止入仓，首启提取"。
- cmdline 保持现状，补 `usbcore.authorized_default=0` 不建议（会卡 gadget），维持现状即可。

### config/kernel-fragment.config
- 追加 Q2 所列符号块，每类一行注释分组（cpufreq/idle、安全、压缩、GPU/Venus、QRTR）。

### scripts/build-kernel.sh（按现有顺序插入断言）
1. 浅克隆改为 `git clone --filter=blob:none` 后 `git checkout $KERNEL_COMMIT`（来自 build.env），clone 前 `test -n "$KERNEL_COMMIT"`。
2. olddefconfig → merge fragment 后，新增"全量落地校验"：遍历 fragment 每个 `CONFIG_X=val`，`grep -E "^${key}=${val}" .config`，任一失败 `exit 1` 并打印缺失列表。
3. 产物末尾新增三处 release 一致断言（CI 同款命令）：
   ```bash
   REL=$(cat kernel-release)
   test -d "modules/$REL"
   # initramfs 侧在 build-rootfs.sh 断言
   grep -q "CONFIG_LOCALVERSION=\"-msm8996\"" .config
   ```

### scripts/fetch-firmware.sh
- curl 加 `--fail --retry 3` 且下载后立即 `sha256sum -c`（哈希表内置或来自 config/firmware.sha256，随 `LINUX_FIRMWARE_COMMIT` 更新）；去掉 BOARD2_URL 下载路径，改为只下 linux-firmware 官方文件。

### scripts/build-rootfs.sh（改动最密，按执行顺序）
1. mmdebstrap 调用加 `-s noble,noble-updates,noble-security`（或等价 suites），`--components=main,universe`；chroot 内装 `fake-hwclock`，启用 `fake-hwclock.service`。
2. 注入 SSH 公钥：用 mmdebstrap customize 钩子把 `$SSH_AUTHORIZED_KEY` 写入 `rootfs/root/.ssh/authorized_keys`（mode 600, dir 700），**overlay 不放置该文件**；再叠加首启单元兜底。
3. 末尾清理段（在打包镜像前执行，顺序固定）：
   ```bash
   rm -f rootfs/etc/ssh/ssh_host_*
   rm -f rootfs/etc/machine-id && touch rootfs/etc/machine-id   # 空文件触发首启生成
   rm -f rootfs/etc/resolv.conf                                    # 交给 NM
   ```
4. 镜像内写入 `/etc/op3t-build.json`：`{"kernel_sha": ..., "built_at": ...}` 供 CI 衔接断言。
5. 大小门禁：`stat -c%s initramfs.cpio.zst` ≤ 16MiB；combined boot.img ≤ 60MiB；kernel+initramfs+dtb 解压后 ≤ 50MiB 三条断言在本脚本末尾。

### overlay（新增/修改清单）
- `etc/ssh/sshd_config.d/10-hardening.conf`：`PasswordAuthentication no`、`KbdInteractiveAuthentication no`、`PermitRootLogin prohibit-password`。
- `etc/ssh/ssh_config.d/` 不放 authorized_keys；首启单元 `usr/lib/systemd/system/op3t-ssh-inject.service`：从 `/boot/ssh_key`（刷机时可放）或首启变量注入 authorized_keys，幂等。
- `etc/systemd/system/` 下四个 symlink 到 `/dev/null`：`systemd-suspend.service`、`sleep.target`、`suspend.target`、`hibernate.target`。
- `etc/systemd/logind.conf.d/10-headless.conf`：`HandlePowerKey=ignore`、`HandleSuspendKey=ignore`、`HandleLidSwitch=ignore`。
- `etc/NetworkManager/conf.d/10-headless.conf`：`[device] wifi.scan-rand-mac-address=no`；`[connection] wifi.powersave=2 wifi.cloned-mac-address=permanent`，profile 侧 `connection.autoconnect-retries=0`。
- `etc/systemd/journald.conf.d/10-limit.conf`：`SystemMaxUse=100M`、`MaxFileSec=7day`。
- `etc/docker/daemon.json`：`{"log-driver":"json-file","log-opts":{"max-size":"10m","max-file":"3"}}`。
- `etc/apt/preferences.d/90-op3t-pin.conf`：`Package: linux-image-* linux-headers-*` / `Pin: origin "Ubuntu"` / `Pin-Priority: -1`（封官方内核包）。
- `usr/lib/systemd/system/tailscaled.service.d/10-time.conf`：`Wants=systemd-time-sync.target`、`After=systemd-time-sync.target`。
- 首启提取流水线 `usr/lib/systemd/system/op3t-firstboot-extract.service`（OnFailure 触发告警单元）：挂载 modem/NON-HLOS 分区只读 → 提取 bdwlan30.bin 生成 board-2.bin（工具参数占位，待核实）→ 提取 a530_zap.mbn、venus.mbn → sha256 记入 `/var/log/op3t-firstboot-extract.log` → 重载 ath10k → 失败则仅 USB gadget + 告警，不阻塞 boot。

### .github/workflows（三个文件，断言即 step）
- `.github/workflows/build-kernel.yml`：job 末尾 steps 依次为 "fragment 全量落地断言"（跑 build-kernel.sh 内置校验）、"release 三一致断言"（kernel-release vs modules dir vs 传给下游的变量）、"DTB 反编译断言"（`dtc -I dtb -O dts` 后 grep gpu okay / mdp disabled）、"boot 大小门禁"（stat 三条）、上传 artifact 名带 `${{ env.KERNEL_COMMIT }}`。
- `.github/workflows/build-rootfs.yml`：`needs` 不跨 workflow，用 `workflow_run` 或下载 kernel artifact；steps 顺序："overlay 不变量断言"（`test ! -e rootfs/etc/ssh/ssh_host_ed25519_key`、machine-id 为空、`grep -q Pin-Priority apt/preferences.d`、daemon.json 可解析 `jq .`）、"apt suites 断言"（chroot 内 `apt-get update` 后 `apt-cache policy` 见 noble-security）、"包清单断言"（dpkg -l 白名单 diff）、"镜像 manifest 衔接"（镜像内 op3t-build.json 的 kernel_sha == kernel artifact 名含的 sha）、"userdata 镜像 loop 验证"（e2fsck + resize2fs 实跑 + sha256）。
- 所有 `actions/*` 钉 commit sha；`ubuntu-24.04-arm` runner；敏感变量走 repo secrets（`SSH_AUTHORIZED_KEY`），不入日志。

### 刷机脚本（scripts/flash.sh，白名单硬编码）
```bash
ALLOWED_PARTITIONS="boot userdata"
for p in $PARTITIONS_TO_FLASH; do
  case " $ALLOWED_PARTITIONS " in *" $p "*) ;; *) echo "refuse $p"; exit 1;; esac
done
# userdata: TWRP 内 dd if=userdata.img of=/dev/block/.../by-name/userdata
# dd 后 sha256 读回校验；boot 可 fastboot flash boot
```

## 验收标准（CI + 真机两层）

- CI 层（每次推送必过）：上述全部断言；任一红即阻塞合并。
- 真机层（刷机后 24h / 7 天）：日均温度 ≤50°C、峰 ≤65°C；SOC 45–55%、7 天漂移 ≤5%；电池 ≤35°C；cpuidle 深睡 residency ≥80%；WiFi/Tailscale 零掉线；Docker 容器出网 + 端口映射 + 重启后仍通且与 Tailscale 共存；`ffmpeg` venus 编码器与 v4l2 venus 节点可用（Q4 降级阈值内）；干净 reboot；USB gadget 拔插 10 次；智能插座断电 60s 自启测试一次。

未核实项（board-2 路径、renderD128、lk2nd legacy、root= 覆盖、双面板 appended DTB）均已标记为真机验证点，不在本评审中当作事实。
