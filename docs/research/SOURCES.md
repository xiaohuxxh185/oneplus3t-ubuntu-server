# 一加 3T Ubuntu Server — 源全定稿（apt / 第三方 / 构建 / 更新闭环）

> 日期：2026-12-17。目标：Ubuntu 24.04 noble arm64 无头服务器，用户在东莞（中国大陆网络），
> 主线 6.12 + lk2nd，GitHub Actions `ubuntu-24.04-arm` 编译。
> 用户口径：「还有最重要的一点就是源，这个不解决的话，所有东西都更新不了」。
> 标注：**实测**=2026-12-17 本次只读 GET/HEAD 索引文件核实（出口非东莞本地网络，
> 大陆可达性仍须真机首启复测）；**转述**=引 LIBRARIES.md / FOUR-PARTY.md 已核实结论；
> **未核实**=机理推断或第三方说法，不写成事实。

## 0. 结论先行

1. **系统源定稿：清华 TUNA `ubuntu-ports` 为主，阿里云为第一备用，腾讯云为第二备用，
   官方 ports 为最后兜底。** 四个 pocket（noble / noble-updates / noble-security /
   noble-backports）全开，组件 main restricted universe multiverse，deb822 格式写
   `/etc/apt/sources.list.d/ubuntu.sources`，全文见 §6.1。
2. **arm64 在 noble 必须用 `ubuntu-ports` 路径，写成 `/ubuntu` 必挂。** 实测
   `archive.ubuntu.com/ubuntu/dists/noble/main/binary-arm64/Packages.gz` 返回 404，
   而 ports 路径 200。注意这是 noble 的规则；将来升 26.04 时 arm64 已迁回主仓库，
   路径要重新核，不能把本文件配置原样套到下一版。
3. **同步新鲜度实测（2026-12-17 05:22 UTC 抓取 Release 的 Date 字段）**：
   TUNA 的 noble-updates 与官方同刻、noble-security 落后约 2 小时，是国内镜像里最快的；
   阿里云/腾讯云落后约 9–14 小时；中科大/南大/华为云/网易落后约 1–2 天。
   所以主源选 TUNA 不是习惯，是实测结果。security pocket 也走 TUNA（落后 2 小时可接受），
   不单独挂官方 security，避免官方站大陆不可达时 `apt update` 整单报错拖死自动更新。
4. **官方内核包必须 pin 死**（§6.2）：`linux-image-*`、`linux-headers-*`、
   `linux-modules-*`、`linux-generic*` 等 Pin-Priority -1，unattended-upgrades 黑名单再拦一层。
   内核只走 CI 重刷 boot，apt 永远不碰内核。
5. **Docker 用 Ubuntu 仓的 `docker.io`，不加 Docker 官方源**（与 LIBRARIES/FOUR-PARTY 一致）。
   真正的源风险在镜像拉取：Docker Hub 大陆直连大概率超时，daemon.json 预置
   registry-mirrors（DaoCloud + 南大），但公共加速站存活不稳定，须真机实测后定序（§2.1）。
6. **Tailscale 官方 apt 源是单点**：`pkgs.tailscale.com` 无国内镜像。构建期在境外 runner
   装好烘焙进镜像，运行期更新靠该源；源挂时用官方静态 arm64 tarball 手工更新兜底（§2.2）。
7. **构建源最大风险已实测暴露**：草稿的 pmaports config URL 现在 308 跳转到
   gitlab.nura.eco 后 404/跳登录页，**当前拉不到**。config 必须 vendor 进仓
   （附来源 commit 与 sha256），不能再依赖构建时现拉（§3）。
8. **双源策略**：构建期 mmdebstrap 在境外 runner 用官方 ports 源（快且新）；
   镜像内落盘的 sources 写 TUNA 主源。两者 pocket/组件一致，只换 URIs。

---

## 1. 系统 apt 源

### 1.1 为什么 arm64 必须用 ports 源

Ubuntu noble 的官方仓库分两套：`archive.ubuntu.com/ubuntu` 只发布 amd64/i386 的
binary 索引；arm64/armhf/ppc64el/s390x/riscv64 在 `ports.ubuntu.com/ubuntu-ports`。
Release 文件里 Architectures 一行两边都写全架构，容易误导，但 binary-arm64 索引
只在 ports 路径下真实存在（实测 archive 路径 404、ports 路径 200，索引 1.78MB）。
国内镜像同理分 `ubuntu` 与 `ubuntu-ports` 两个独立镜像，抄 x86 教程的 `/ubuntu`
路径到 arm64 机器上，`apt update` 必报 404。

### 1.2 国内镜像实测（2026-12-17 05:22 UTC）

方法：GET 各镜像 `dists/<suite>/Release` 读 Date 字段，与官方 ports 对照；
HEAD `dists/noble/main/binary-arm64/Packages.gz`。官方基准：
noble-updates 12-17 00:18 UTC、noble-security 12-17 04:05 UTC、
noble-backports 12-16 05:30 UTC。

| 镜像 | ubuntu-ports URL | updates Date | security Date | 判定 |
|---|---|---|---|---|
| 官方 ports | `https://ports.ubuntu.com/ubuntu-ports` | 12-17 00:18 | 12-17 04:05 | 基准；大陆速度未实测 |
| 官方中国站 | `https://cn.ports.ubuntu.com/ubuntu-ports` | 12-17 00:18 | 12-17 04:05 | 与官方同刻；大陆可达性未实测，列兜底候选 |
| **清华 TUNA** | `https://mirrors.tuna.tsinghua.edu.cn/ubuntu-ports` | **12-17 00:18（同刻）** | 12-17 02:01（落后约 2h） | **主源** |
| 阿里云 | `https://mirrors.aliyun.com/ubuntu-ports` | 12-16 15:39（落后约 9h） | 12-16 18:55（落后约 9h） | 第一备用 |
| 腾讯云 | `https://mirrors.cloud.tencent.com/ubuntu-ports` | 12-16 15:39 | 12-16 15:19（落后约 13h） | 第二备用 |
| 中科大 USTC | `https://mirrors.ustc.edu.cn/ubuntu-ports` | 12-16 05:29（落后约 19h） | 12-16 13:29（落后约 15h） | 可用，同步偏慢 |
| 南方科技大学 | `https://mirrors.sustech.edu.cn/ubuntu-ports` | 12-16 05:29 | 12-16 13:29 | 可用；与 USTC 同刻，疑似同源同步 |
| 华为云 | `https://repo.huaweicloud.com/ubuntu-ports`（`mirrors.huaweicloud.com` 同内容） | 12-15 03:44（落后约 2 天） | 12-15 20:19 | 只作末位备用 |
| 南京大学 | `https://mirrors.nju.edu.cn/ubuntu-ports` | 12-15 03:44 | 12-15 20:19 | 只作末位备用 |
| 网易 163 | `https://mirrors.163.com/ubuntu-ports` | 12-15 03:44 | 12-15 20:19 | 只作末位备用；本次抓取曾超时 |

说明：

- 各镜像 noble release pocket 的 Release Date 均为 2024-04-25（发布日快照，不再变），
  判断同步新鲜度只看 updates/security 两个 pocket。
- 同步频率官方说法各站不一，本次只以实测 Date 差为准；单次快照不代表长期水平，
  首启后建议连测一周 `apt update` 耗时与失败率再定序是否调整。
- USTC 帮助页明确建议不替换 security 源（同步延迟）；本项目 security 走 TUNA
  落后约 2 小时，换取大陆可达与 `apt update` 整单成功，取舍成立。
  若真机实测官方 ports 在东莞可达且速度可接受，可把 security 段单独切回官方。

### 1.3 推荐组合与切换

- **默认**：§6.1 的 ubuntu.sources（TUNA 四 pocket 全开）。
- **手动切换**：只改 URIs 一行域名，Suites/Components/Signed-By 不动。
  备用顺序：TUNA → 阿里云 → 腾讯云 → cn.ports.ubuntu.com → ports.ubuntu.com。
  建议定稿时把切换做成小脚本 `op3t-apt-mirror <tuna|aliyun|tencent|official>`：
  备份现文件、sed 换 URIs、跑 `apt-get update` 验证、失败自动还原。
- **自动切换（可选，二期）**：apt 自带 mirror transport。把镜像列表写本地文件
  `/etc/apt/ubuntu-ports-mirrors.txt`（每行一个 URI，Tab 后 `priority:N` 定序），
  sources 里 URIs 写 `mirror+file:/etc/apt/ubuntu-ports-mirrors.txt`，
  单个镜像失败时 apt 自动试下一个。机制有官方 manpage 背书，但本项目未实测，
  且不同镜像同步差会造成索引与包版本对不上（apt 会换镜像重试，最终一致）。
  首版用简单单源 + 手动脚本，mirror transport 待真机验证后再启用。
- **https 与签名**：全部用 https（防运营商缓存劫持）；镜像复制的是官方签名的索引，
  Signed-By 仍用 `/usr/share/keyrings/ubuntu-archive-keyring.gpg`，换镜像不换钥匙。
  前置条件是镜像内已有 ca-certificates（草稿 include 已含）；若将来做极简镜像
  砍掉 ca-certificates，https 源会全挂，必须保留。
- **backports**：开，但保持默认低优先级（apt 默认 100，不会自动装 backports 包，
  需 `apt install -t noble-backports <pkg>` 显式指定）。unattended-upgrades 只允许
  security pocket，backports 永不自动装。

### 1.4 封禁官方内核包（pin）

自编内核不在 apt 管理内，官方 `linux-image-*` 一旦被依赖链或手滑装上，
占数百 MB、生成无用 initramfs、还可能改 /boot 软链。双层封禁：

1. apt preferences Pin-Priority -1（全文 §6.2）：封 `linux-image-*`、
   `linux-headers-*`、`linux-modules-*`、`linux-modules-extra-*`、
   `linux-generic*`、`linux-tools-*`、`linux-buildinfo-*`。
   **不封** `linux-firmware*`（ath10k 固件靠它更新）、`linux-base`、
   `linux-libc-dev`（用户态头文件，编译软件可能需要）、`initramfs-tools`
   （自编内核的 initramfs 靠它生成）。
2. unattended-upgrades 的 Package-Blacklist 再拦 `linux-.*` 与
   docker/containerd/runc/tailscale（守护进程升级要人工盯，见 §4）。

验收：`apt-cache policy linux-image-generic` 应显示候选被 pin 压制；
`apt-get -s upgrade` 模拟输出里不得出现任何 linux-image 包。

### 1.5 时间 / RTC 对源的影响

3T 的 PM8994 RTC 靠主电池保持；电池耗尽或长期断电后开机时间可能回到过去。
后果链：TLS 证书校验失败 → https 源全挂；apt 认为 Release 索引时间异常
（`Release file ... is not valid yet`）→ update 失败；Tailscale 同样死锁。
解法三层（与 LIBRARIES §3.5 一致）：

1. `fake-hwclock`：关机/定时保存时间，开机先恢复到上次保存点，至少不回到 1970。
2. `systemd-timesyncd` 校时：NTP 不依赖 TLS，是破局点。默认 NTP 服务器在境外，
   建议 overlay 写 `/etc/systemd/timesyncd.conf.d/` 指定大陆 NTP：
   `NTP=ntp.aliyun.com ntp.tencent.com cn.pool.ntp.org`（可达性未实测，首启验证）。
3. tailscaled 与 apt 自动更新排在 time-sync 之后：
   `systemctl enable systemd-time-wait-sync.service`，tailscaled 加
   After/Wants=time-sync.target（FOUR-PARTY 已列）。

**不要**把 `Acquire::Check-Valid-Until "false"` / `Acquire::Check-Date "false"`
烘焙进镜像——那是绕过签名时效检查，长期开等于拆掉一层防重放。
仅作断源应急时手工临时使用（§4.3），用完即撤。

### 1.6 构建期源与运行期源（双源策略）

| 阶段 | 源 | 理由 |
|---|---|---|
| GitHub runner 上 mmdebstrap + chroot apt | 官方 `https://ports.ubuntu.com/ubuntu-ports`，四 pocket 全写 | runner 在境外，官方最快最新；构建产物版本以 CI 的 dpkg -l 存档为准 |
| 镜像内落盘 sources | TUNA 主源（§6.1） | 机器在东莞，运行期更新走大陆镜像 |
| chroot 装 Tailscale | pkgs.tailscale.com 官方仓 | 无国内镜像，境外构建期装好 |

关键点：mmdebstrap 传源时必须把 noble / noble-updates / noble-security
（建议加 backports）**全部写进**，否则构建期装到的就是 release pocket 旧版
（草稿现状：只有 noble 一行，docker.io 只装到 24.0.7，见 §7）。
落盘 sources 与构建源只差 URIs，pocket/组件必须一致，避免首启 apt update
后出现大批「构建时没有、运行期突然出现」的版本跳变。

---

## 2. 第三方软件源

### 2.1 Docker：包源与镜像源是两件事

**包源（装 docker 本身）**：用 Ubuntu 仓 `docker.io` + `docker-compose-v2`，
不加 Docker 官方源。理由与 LIBRARIES/FOUR-PARTY 一致：noble universe 有包、
随系统源一起更新、少一个第三方单点。docker-ce 官方源
`https://download.docker.com/linux/ubuntu`（noble，arm64 已实测 Release 含 arm64）
在大陆有镜像（阿里云/腾讯云 docker-ce 镜像与官方同刻，TUNA/USTC 落后约 5 小时，
华为云落后约 2.5 个月已不可用），但首版不用，列作 docker.io 版本不够新时的后路。

**镜像源（拉容器镜像）**：这才是大陆真正的坑。Docker Hub
（registry-1.docker.io）大陆直连大概率超时/失败（转述多方实测，本次出口非大陆未复测）。
daemon.json 预置 registry-mirrors（全文 §6.3）：

- `https://docker.m.daocloud.io`（DaoCloud 公共加速，多方转述 2026 年仍可用、
  有限流；本次从境外出口抓取超时，符合其面向大陆的定位，未核实大陆实速）
- `https://docker.nju.edu.cn`（南京大学；本次抓取 /v2/ 返回 403，
  可能是对非大陆 IP 或 HEAD 请求的限制，未核实）

风险与纪律：

- registry-mirrors 只对 Docker Hub 生效；ghcr.io、quay.io、registry.k8s.io 等
  要手动改写前缀（如 `m.daocloud.io/ghcr.io/...`，转述 DaoCloud 规则）。
- 公共加速站随时可能关停/限流/被污染。镜像内容有 digest 校验兜底，
  但可用性没有保证；重要镜像拉下来后本地保留，不要 `docker system prune -a` 清光。
- 顺序按真机实测速度定；两个都挂时回退直连或走 Tailscale 出口节点拉取。
- 阿里云个人专属加速地址需登录阿里云控制台获取（`https://<id>.mirror.aliyuncs.com`），
  若用户有阿里云账号，这是更稳的选项，但地址属个人配置，不进公开仓。

### 2.2 Tailscale：官方源单点

- apt 源：`deb [signed-by=/usr/share/keyrings/tailscale-archive-keyring.gpg] https://pkgs.tailscale.com/stable/ubuntu noble main`
  （实测 list 文件与 Release 均 200；草稿 build-rootfs.sh 已按此装，keyring 文件名
  草稿写 tailscale-archive-keyring.gpg 与官方 list 一致）。
- arm64 包：官方仓含 arm64（转述 RESEARCH；构建期装包成功即验证）。
- 大陆可达性：无国内镜像，运行期 `apt update` 时该源若超时会拖慢/报错。
  缓解：构建期已装好，运行期更新不频繁；apt 对单源失败只报错不阻塞其他源索引，
  但 unattended-upgrades 可能因此跳过整轮——黑名单已含 tailscale，
  且建议给该源设短超时（`Acquire::https::Timeout` 全局 15 秒级）避免 update 卡死。
- 替代安装/更新：官方静态 tarball
  `https://pkgs.tailscale.com/stable/tailscale_<version>_arm64.tgz`
  （含 tailscale/tailscaled 与 systemd unit，转述官方静态包说明）。
  源挂时手工下载、校验、替换二进制更新；版本号以官网 stable 页为准，不写死。
- 更新策略：tailscale 不进自动更新，人工 `apt install --only-upgrade tailscale`
  或静态包替换，更新后查 `tailscale version` 与连接状态再离开。

### 2.3 其他语言源（按需，不预装）

只在真要装对应运行时时启用，配置写用户级，不改系统源：

| 生态 | 大陆镜像（本次实测） | 配置 |
|---|---|---|
| pip | `https://pypi.tuna.tsinghua.edu.cn/simple`（200）、`https://mirrors.aliyun.com/pypi/simple`（200） | `pip config set global.index-url <url>` |
| npm | `https://registry.npmmirror.com`（200） | `npm config set registry https://registry.npmmirror.com` |
| Go | `https://goproxy.cn`（200）；阿里云 goproxy 路径本次 404，不用 | `go env -w GOPROXY=https://goproxy.cn,direct` |
| Node.js 本体 | NodeSource 官方 `https://deb.nodesource.com/node_22.x`（Release 200）；无可靠大陆 apt 镜像核实 | 优先用 noble 仓 nodejs 或官方 tarball 手工装，不加 NodeSource 源 |

---

## 3. 构建源（GitHub Actions 拉取）

| 构建输入 | 源 URL | 钉版方法 | 拉取失败回退 |
|---|---|---|---|
| 内核源码 | `https://github.com/arttttt/linux-op3t.git` 分支 op3t/6.12（实测仓 200） | 钉完整 commit sha（build.env KERNEL_COMMIT，CI 断言 HEAD 一致） | fork/镜像到自有仓 `xiaohuxxh185/linux-op3t` 并定期同步；GPLv2 源码镜像合规。单人仓删仓/强推是真实风险，镜像要做 |
| pmaports config | 草稿 URL `gitlab.postmarketos.org/.../config-postmarketos-qcom-msm8996.aarch64` **实测已失效**：308→gitlab.nura.eco→404/登录页 | **vendor 进仓**：把核实过的 config 文件放 `config/pmaports-msm8996.config`，附来源 commit、抓取日期、sha256 | 仓内文件即回退；更新 config 走人工 PR 式提交，不在 CI 现拉。FOUR-PARTY「拉不到就 CI 失败」在源已失效下等于永远失败，vendor 是正解 |
| lk2nd | `https://github.com/msm8916-mainline/lk2nd/releases/download/22.0/lk2nd-msm8996.img`（releases 页实测 200） | 钉版本 + sha256 断言（草稿未做，定稿补） | 二进制小（512KiB 级），可 vendor 进仓或存自有 Release；注意先核实 22.0 是 legacy 线（RESEARCH 决策点 7） |
| linux-firmware 标准固件 | 改装 noble 包 `linux-firmware-qualcomm-wireless`（转述 LIBRARIES §2.1），或 git.kernel.org plain 文件钉 commit（firmware-6.bin 实测 200，706360 字节） | apt 包版本随 pocket，CI 存 dpkg -l；直拉则钉 commit+sha256 | 二选一删另一条路径（FOUR-PARTY 已定）；定制 board-2/zap/venus 永不进仓，首启本机提取 |
| mkbootimg / mmdebstrap 等构建工具 | runner apt（Ubuntu 官方源，境外） | 记录版本进 manifest，不逐个钉 | runner 预装兜底；apt 失败重试 step |
| actions/checkout、cache、upload-artifact、action-gh-release | GitHub Marketplace | 钉 commit sha（草稿只钉 major，定稿改） | gh CLI 替代 release action；artifact 衔接失败可改走 Release 资产 |
| Tailscale 包 | pkgs.tailscale.com noble 仓 | 记录实际版本 | 静态 tarball 钉版本+sha256 兜底 |

Actions 自身：

- runner 的 apt 源是境外官方源，不需要也不应该换大陆镜像。
- ccache 走 actions/cache（草稿已用，key 含 config 哈希）；cache 失效只是变慢，
  不是失败。内核源码 clone 建议 `--depth 1` + 钉 commit fetch（草稿已做），
  并把 clone 结果纳入 cache 或自有镜像仓，防上游仓消失。
- artifact 免费存储与保留期有限（草稿 retention 14 天），只作 job 衔接；
  正式产物走 Release（分卷 400MB + sha256sums，草稿已做）。

产物下载到大陆：

- GitHub Release 直连大陆速度未实测，大概率慢/断。分卷设计正为断点续传：
  用 `aria2c -c` 或 `curl -C -` 逐卷下，`sha256sum -c sha256sums` 全校验后合并。
- 不推荐来路不明的 GitHub 加速站（注入/篡改风险，sha256 能验完整性但验不了可用性）。
- 稳妥路径：境外机器（用户已有 VPS/云电脑）先下好校验，再经 Tailscale/USB 拷到刷机主机；
  或 USB 直拷。刷机前校验 sha256 是硬门禁，任何路径都一样。

---

## 4. 运行时更新闭环

### 4.1 日常更新

| 对象 | 频率/方式 | 边界 |
|---|---|---|
| apt 索引 | unattended-upgrades 每日自动 update（20auto-upgrades） | 源失败只记日志，不重试风暴 |
| 安全更新 | 自动装 noble-security pocket | 黑名单：linux-*、docker.io、containerd、runc、tailscale |
| updates pocket | 人工周更：`apt update && apt upgrade` 前看清单 | 涉及 systemd/NetworkManager/openssh 的升级挑人在场时做 |
| backports | 永不自动；需要时显式 `-t noble-backports` | 装过的 backports 包自己记账 |
| Docker 引擎 | 人工升级，升级后查容器与 FORWARD 链 | 不与系统大升级同日 |
| Tailscale | 人工升级（apt 或静态包） | 升级后查连接再离开 |
| 容器镜像 | 按需 pull，重要镜像本地保留 digest | 不自动 prune |
| 内核 | CI 出新 boot → 备份旧 boot → 刷 boot 分区 → 验收（cpuidle 计数、WiFi、温度）→ 失败刷回旧 boot | apt 永不碰内核（§1.4）；模块目录与 release 字符串必须同步换 |

unattended-upgrades 配置要点（定稿落 overlay）：

```ini
// /etc/apt/apt.conf.d/20auto-upgrades
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
```

```ini
// /etc/apt/apt.conf.d/50unattended-upgrades（节选）
Unattended-Upgrade::Allowed-Origins {
        "${distro_id}:${distro_codename}-security";
};
Unattended-Upgrade::Package-Blacklist {
        "linux-.*";
        "docker.io";
        "containerd";
        "runc";
        "tailscale";
};
Unattended-Upgrade::Automatic-Reboot "false";
```

注意 Allowed-Origins 匹配的是 Release 的 Origin/Suite 字段，镜像站复制官方索引，
字段不变，换镜像不影响自动更新判定。前提是 unattended-upgrades 包已装
（草稿 include 未含，定稿补）。

### 4.2 内核更新闭环

1. 改 build.env 的 KERNEL_COMMIT（或 fragment）→ push 触发 CI。
2. CI 断言：commit 一致、fragment 全落地、release 后缀 -msm8996、三门禁大小。
3. 下载 Release 产物到刷机主机，sha256 全校验。
4. 备份当前 boot 分区镜像；只刷 boot（双面板/回退变体选对），userdata 不动
   ——但 modules 在 rootfs 里，新内核模块必须同步进 rootfs：
   要么整刷新 rootfs（数据另备份），要么把 modules.tar 解进现 rootfs 对应
   `/usr/lib/modules/<release>/` 并 depmod。首版建议整刷，模块手工同步列二期。
5. 重启验收：SSH、WiFi、cpuidle usage 增长、温度、Docker hello-world。
   不过关刷回旧 boot + 旧 modules。

### 4.3 断源应急

| 场景 | 处置 |
|---|---|
| TUNA 挂/慢 | `op3t-apt-mirror aliyun` 切备用（§1.3），恢复后切回 |
| 大陆镜像全挂 | 切 cn.ports / 官方 ports；再不行等镜像恢复，系统本身不受影响 |
| apt 报 Release 时间异常 | 先查 `date` 与校时（§1.5），不要先关 Check-Valid-Until；确属时钟问题修时钟 |
| 索引损坏/Hash Sum mismatch | `apt clean` + 删 `/var/lib/apt/lists/*` 后 update；仍坏换镜像（多为同步中途） |
| 完全离线要装包 | 本地缓存兜底：保留 `/var/cache/apt/archives/*.deb` 不自动清（Autoclean 只清旧版）；或在境外/电脑上 `apt-get download` 备 deb，USB 拷入 `apt install ./xxx.deb`（依赖需一并备齐） |
| Docker 拉不到镜像 | 换 registry-mirrors 顺序、改写前缀拉 ghcr 等、走 Tailscale 出口、或 `docker save/load` 经 USB 搬运 |
| Tailscale 源挂 | 静态 tarball 手工更新（§2.2）；已装版本不受影响 |

离线缓存策略：镜像构建期装包的 deb 不进镜像（体积）；运行期 apt 缓存保留，
磁盘紧张时 `apt-get autoclean` 只清已被新版取代的旧包，不 `apt clean` 全清。

### 4.4 验收命令（首启与每次改源后）

```bash
dpkg --print-architecture            # 必须 arm64
grep -R '^URIs' /etc/apt/sources.list.d/   # 确认全是 ubuntu-ports 路径
sudo apt-get update                  # 四 pocket 全成功，无 404/签名错误
apt-cache policy docker.io systemd openssh-server tailscale
apt-cache policy linux-image-generic # 应被 pin 压制，无可装候选
apt-get -s upgrade | grep -E 'linux-image|linux-generic'   # 应无输出
date; timedatectl                    # 时间正确、NTP synchronized
docker info | grep -A3 'Registry Mirrors'
docker pull hello-world && docker run --rm hello-world   # arm64 镜像拉取验证
tailscale version && tailscale status
```

---

## 5. 与现有草稿的差距清单

按翻车概率排序（只列不改，定稿时逐项落）：

1. **mmdebstrap 只给 noble 一个 pocket**（build-rootfs.sh + build.env UBUNTU_MIRROR
   单行）：构建期装旧版、无安全更新；落盘 sources 同样缺 updates/security。
   修法：构建源写四 pocket 官方 ports，落盘写 §6.1 TUNA 版。
2. **pmaports config URL 已失效**（实测 404/登录页）：build-kernel.sh 现拉必失败，
   且草稿 fallback defconfig 与 FOUR-PARTY 裁决冲突。修法：config vendor 进仓
   + sha256，删现拉与静默 fallback。
3. **overlay 无 sources 文件、无 apt pin、无 unattended-upgrades 配置**：
   源、内核封禁、自动安全更新全靠默认。修法：落 §6.1/§6.2/§4.1 三组文件，
   include 补 unattended-upgrades、fake-hwclock。
4. **Docker 无 daemon.json**：无 registry-mirrors 大陆拉镜像大概率超时，
   无日志限量。修法：落 §6.3。
5. **Tailscale 源无超时与兜底**：运行期 update 可能被单源拖住。
   修法：apt 全局超时配置 + 静态包更新流程写进 docs。
6. **lk2nd 下载无 sha256 断言、actions 未钉 sha、内核仓无镜像**：
   构建源单点。修法见 §3 表。
7. **fetch-firmware.sh 直拉 linux-firmware master 未钉版**：
   改 apt 包或钉 commit+sha256（与 FOUR-PARTY 一致）。
8. **timesyncd 无大陆 NTP、无 fake-hwclock**：断电久置后 https 源与 apt 时间校验
   可能死锁。修法见 §1.5。

---

## 6. 可直接落 overlay 的文件全文

### 6.1 `/etc/apt/sources.list.d/ubuntu.sources`（运行期，TUNA 主源）

```ini
Types: deb
URIs: https://mirrors.tuna.tsinghua.edu.cn/ubuntu-ports
Suites: noble noble-updates noble-backports
Components: main restricted universe multiverse
Architectures: arm64
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

Types: deb
URIs: https://mirrors.tuna.tsinghua.edu.cn/ubuntu-ports
Suites: noble-security
Components: main restricted universe multiverse
Architectures: arm64
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
```

备用源只换 URIs 域名：阿里云 `https://mirrors.aliyun.com/ubuntu-ports`、
腾讯云 `https://mirrors.cloud.tencent.com/ubuntu-ports`、
官方 `https://ports.ubuntu.com/ubuntu-ports`（或 cn.ports 同路径）。

构建期 mmdebstrap 等价写法（境外官方源，四 pocket）：

```bash
mmdebstrap --architectures=arm64 --variant=minbase \
  --components=main,restricted,universe,multiverse \
  --include=<包清单> noble "$ROOTFS" \
  "deb https://ports.ubuntu.com/ubuntu-ports noble main restricted universe multiverse" \
  "deb https://ports.ubuntu.com/ubuntu-ports noble-updates main restricted universe multiverse" \
  "deb https://ports.ubuntu.com/ubuntu-ports noble-security main restricted universe multiverse" \
  "deb https://ports.ubuntu.com/ubuntu-ports noble-backports main restricted universe multiverse"
```

（mmdebstrap 多源参数形式定稿时以其 manpage/实跑为准；要点是四 pocket 全进。）

### 6.2 `/etc/apt/preferences.d/10-op3t-no-official-kernel`

```ini
Package: linux-image-* linux-headers-* linux-modules-* linux-modules-extra-*
Pin: release o=Ubuntu
Pin-Priority: -1

Package: linux-generic linux-generic-* linux-image-generic linux-headers-generic
Pin: release o=Ubuntu
Pin-Priority: -1

Package: linux-tools-* linux-buildinfo-*
Pin: release o=Ubuntu
Pin-Priority: -1
```

### 6.3 `/etc/docker/daemon.json`

```json
{
  "registry-mirrors": [
    "https://docker.m.daocloud.io",
    "https://docker.nju.edu.cn"
  ],
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  }
}
```

### 6.4 apt 超时（`/etc/apt/apt.conf.d/99-op3t-timeouts`）

```ini
Acquire::Retries "2";
Acquire::http::Timeout "15";
Acquire::https::Timeout "15";
```

---

## 7. 源故障排查顺序表

| 顺序 | 检查 | 命令/动作 | 结论指向 |
|---|---|---|---|
| 1 | 时间对不对 | `date; timedatectl` | 时间错先修校时，其余报错多为连带 |
| 2 | 网络通不通 | `ping` 网关、`curl -I https://mirrors.tuna.tsinghua.edu.cn/ubuntu-ports/dists/noble/Release` | 不通是 WiFi/路由问题，不是源问题 |
| 3 | 路径对不对 | `grep -R '^URIs' /etc/apt/sources.list.d/` | arm64 必须是 ubuntu-ports，出现 /ubuntu 即写错 |
| 4 | pocket 全不全 | 看 ubuntu.sources Suites | 缺 updates/security 就是草稿旧问题 |
| 5 | 单源还是全挂 | `apt-get update` 看哪行报错 | 只有 tailscale 行错=第三方单点；全错=主源/网络 |
| 6 | 签名/哈希错误 | `apt clean`、清 lists、换镜像重试 | 同步中途或索引损坏 |
| 7 | 404 | 核 suite 名与路径；查镜像是否已删 noble | 版本代号写错或镜像停同步 |
| 8 | Docker 拉不到 | `docker info` 看 mirrors；换序/改写前缀 | registry 加速站问题，与 apt 源无关 |
| 9 | 构建拉不到输入 | 看 CI 日志哪步 curl/clone 失败 | 对照 §3 表走回退（vendor/镜像仓） |

---

## 8. 来源 URL

实测对象（2026-12-17 只读抓取）：

- 官方 ports 与各镜像 Release/索引：`https://ports.ubuntu.com/ubuntu-ports`、
  `https://cn.ports.ubuntu.com/ubuntu-ports`、
  `https://mirrors.tuna.tsinghua.edu.cn/ubuntu-ports`、
  `https://mirrors.aliyun.com/ubuntu-ports`、
  `https://mirrors.cloud.tencent.com/ubuntu-ports`、
  `https://mirrors.ustc.edu.cn/ubuntu-ports`、
  `https://mirrors.sustech.edu.cn/ubuntu-ports`、
  `https://repo.huaweicloud.com/ubuntu-ports`、
  `https://mirrors.nju.edu.cn/ubuntu-ports`、
  `https://mirrors.163.com/ubuntu-ports`（均为 `/dists/noble*/Release` 路径）
- archive 路径 arm64 404 对照：`https://archive.ubuntu.com/ubuntu/dists/noble/main/binary-arm64/Packages.gz`
- USTC ubuntu-ports 帮助（含不建议替换 security 源）：
  https://mirrors.ustc.edu.cn/help/ubuntu-ports.html
- 阿里云 Ubuntu Ports 镜像页：http://developer.aliyun.com/mirror/ubuntu-ports
- Docker CE 官方与镜像 Release：`https://download.docker.com/linux/ubuntu/dists/noble/Release`、
  `https://mirrors.aliyun.com/docker-ce/linux/ubuntu/dists/noble/Release` 等（§2.1）
- Tailscale 源：`https://pkgs.tailscale.com/stable/ubuntu/noble.tailscale-keyring.list`、
  `https://pkgs.tailscale.com/stable/ubuntu/dists/noble/Release`
- apt mirror transport manpage：
  https://manpages.ubuntu.com/manpages/tenacious/man1/apt-transport-mirror.1.html
- pmaports config 草稿 URL 失效实测：308→gitlab.nura.eco→404/登录页（§3）
- 内核仓/lk2nd/linux-firmware 文件实测 200：`https://github.com/arttttt/linux-op3t`、
  `https://github.com/msm8916-mainline/lk2nd/releases`、
  `https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain/ath10k/QCA6174/hw3.0/firmware-6.bin`
- pip/npm/Go 镜像实测 200：`https://pypi.tuna.tsinghua.edu.cn/simple/`、
  `https://registry.npmmirror.com/`、`https://goproxy.cn/`

转述出处：LIBRARIES.md（docker.io 取舍、linux-firmware 拆分包、timesyncd/fake-hwclock）、
FOUR-PARTY.md（钉版、断言、Release 分发、config 拉不到就失败的原裁决）。

未核实项：各镜像在东莞本地网络的实际速度与可达性（本次出口非大陆）；
DaoCloud/南大 registry-mirrors 大陆实速与存活；官方 ports 与 cn.ports 大陆可达性；
大陆 NTP 服务器可达性；mmdebstrap 多源参数的确切形式；mirror+file 自动切换真机行为。
