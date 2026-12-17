# 一加 3T Ubuntu 原生 Linux：第一优先级三项深挖（WiFi / USB OTG 扩展 / 充电）

> 背景：msm8996 主线 6.12（arttttt `op3t/6.12`）+ lk2nd + Ubuntu 24.04 arm64 无头服务器。
> 用户定版优先级：「首先所有里面最重要的就是 WIFI USB OTG扩展等等 还有充电」。
> 证据分级：**实测**=同机型真机记录；**源码核实**=查过源码/DTS/提交/包清单原文；**转述**=社区/同族经验；**未核实**=无证据，不编造；**建议**=本文件给出的设计与门禁。
> 本机（用户这台 3T）尚无真机数据，下文数值均非本机实测。

## 0. 结论先行

| 优先级 | 状态 | 一句话结论 | 最大单点风险 |
|---|---|---|---|
| **WiFi** | 可用（待量化验收） | QCA6174/ath10k 在 arttttt 实机 6.12 上以 `pcie_aspm=off pci=nomsi` 训练成功并长期联网（Docker/Tailscale）；但无任何 OP3T 吞吐/掉线量化数据，「能连」已证、「稳定高速」未证 | 定制 `board-2.bin` 首启提取：bdwlan 确切路径与 board name 三要素均未核实，提取失败 WiFi 不通 |
| **USB OTG 扩展** | 降级可用（host 待实测） | gadget 网卡有同机长期实测；host 链路在 arttttt 分支源码层完整（FUSB301 extcon + SMBCHG OTG boost VBUS + dwc3 切 host），但主线下实际枚举外设无实测记录；整机 USB2.0 HS 480Mbps 上限，单口共享 | host 枚举未实测 + OTG 与充电物理互斥，host 常开 = 纯电池供电，不能 24/7 |
| **充电** | 可用（待本机验收） | SMBCHG 限流 + bq27541 反馈的 50% 闭环浮充同机先例跑通；普通 5V 输入上限 3A，Dash 放弃无损失 | 电池耗尽关机后来电自启大概率不成立（停充电模式），无人值守最大未决风险；老电芯鼓包须上线前目检 |

三项相互关系一句话：**WiFi 是主链路命门，充电是常开命门，USB 是救援与扩展通道；USB host 与充电互斥，所以常态拓扑只能是「充电 + WiFi 主链路 + gadget 救援」，OTG host 是有界时长的扩展形态。**

对既有文档的三处更正（本轮源码核实）：

1. PITFALLS §3.7「SMBCharger OTG VBUS 未上游、别指望 OTG 对外供电」对 arttttt 分支不成立：qcom-smbchg 驱动含 OTG boost regulator + extcon，分支 DTS 已给 DWC3 接 `vbus-supply = <&chg_otg>`。只是无枚举实测。
2. CORE-SOC「FUSB301 主线无驱动、Linux 拿不到角色事件」主线属实，但 arttttt 分支已补 `extcon-usbc-fusb301.c` 并在 DTS 挂 `fusb301@21`，双角色自动切换链路完整。
3. PITFALLS §3.7 建议 DT 强制 `dr_mode="peripheral"` 与用户 OTG 优先冲突，**不采纳**：保持 dr_mode 缺省（otg）靠 FUSB301 extcon 切换，gadget 服务做成 host 角色时自动跳过。

---

## 1. WiFi（第一命门）

### 1.1 硬件与 PCIe 链路

| 项 | 事实 | 等级 |
|---|---|---|
| 芯片 | QCA6174A-5，802.11 a/b/g/n/ac 双频，2x2，11ac Wave2 MU-MIMO client，PCIe 2.1，5GHz PHY 上限 867Mbps（芯片值，非整机实测） | 厂商资料核实 |
| PCI ID | `168c:003e`，OP3T 枚举为 `0000:01:00.0` | 实测（arttttt） |
| DTS | `wlan_en` 1.8V regulator（PM8994 GPIO8，startup-delay 70ms）；`&pcie0` vddpe-3v3 取 wlan_en、PERST=TLMM GPIO35；pcie_phy 供电 vreg_l28a_0p925/vreg_l12a_1p8，均 okay | 源码核实 |
| 无参数故障 | `qcom-pcie 600000.pcie: Phy link never came up`；regulator/PERST/19.2MHz 参考时钟均正常，原厂内核可枚举；6.3.1 与 6.12.10 同样失败 | 实测（arttttt） |
| cmdline | `pcie_aspm=off pci=nomsi` 组合后链路训练成功、wlan0 可扫描连接、蓝牙随之恢复。作者未做单参数消融，**不能断言各自必需**；上游已有 MSM8996 ASPM L0s 损坏移除补丁，分支是否含未核实。真机消融前保留双参数 | 实测（组合）/未核实（单项） |
| 依赖 | WiFi 是 PCIe 独立芯片，不依赖 modem/rmtfs（rmtfs 误删致 WiFi 不起是 WCNSS 集成方案案例）；蓝牙同 combo 共电源走 UART，WiFi 电源没起蓝牙也超时 | 本地文档/推断，首启 dmesg 验证 |
| 未核实 | 整机天线数、实际空间流、5GHz 协商速率；芯片 2x2 ≠ 整机必协商 867Mbps | 未核实 |

### 1.2 驱动 CONFIG（构建必须断言）

pmaports 6.3.1 config 原文核实（该版本 WiFi 不通，仅作取值参照）；arttttt 6.12 逐项值未核实，CI 必须断言：

```
CONFIG_PCI=y
CONFIG_PCIE_QCOM=y
CONFIG_PHY_QCOM_QMP=y / QMP_COMBO / QMP_PCIE / QMP_PCIE_8996=y
CONFIG_CFG80211=m
CONFIG_MAC80211=m
CONFIG_ATH10K=m
CONFIG_ATH10K_CE=y
CONFIG_ATH10K_PCI=m
CONFIG_LOCALVERSION="-msm8996" # 与模块目录一致，否则模块加载失败
```

- ath10k 保持 `=m` 与首启提取后重载模块的设计匹配；改内建则固件须一并内建。
- `CONFIG_FW_LOADER_COMPRESS_ZSTD` 分支是否开启未核实——直接决定 Ubuntu `.zst` 固件能否加载（见 1.3）。

### 1.3 标准固件与定制 board-2.bin

驱动请求路径（相对固件根）：

```
ath10k/QCA6174/hw3.0/board-2.bin # board API v2，优先（须定制版覆盖）
ath10k/QCA6174/hw3.0/board.bin # board API v1，回退
ath10k/QCA6174/hw3.0/firmware-6.bin # 固件 API 6，首选（含 board-id 为零 workaround）
ath10k/QCA6174/hw3.0/firmware-4.bin # 固件 API 4，备选
```

| 项 | 事实 | 等级 |
|---|---|---|
| 来源包 | Ubuntu `linux-firmware-qualcomm-wireless`（noble 已拆分，版本记录 20240318.git3b128b60-0ubuntu3.1）；resolute 清单实查含全部文件且带 `.zst` 后缀；**noble 清单未直接打开核实**，构建须 `dpkg -L` 断言 | 包清单核实（resolute）/未核实（noble） |
| `.zst` 风险 | 内核未开 FW_LOADER_COMPRESS_ZSTD 时 `.zst` 固件全部加载失败。最稳：构建期解压为明文 `.bin` 并断言存在；定制 board-2.bin（明文）与通用 `board-2.bin.zst` 并存时优先级未核实，**移走通用 board 文件只留定制版**，以 dmesg board crc32 验证实际加载份 | 建议 |
| 定制 board-2 来源 | pmaports 提交原文：由 `bdwlan30.bin` 创建、从 modem 固件镜像 `NON-HLOS.bin` 提取、未上游化；oneplus3t 对应 MR 3313（2022-07-28） | 提交核实 |
| bdwlan 路径 | 旧 APKBUILD 证明 NON-HLOS FAT 镜像内有 `image/` 目录（modem/adsp 等分段在其下），但该文件列表不含 bdwlan30.bin。`image/bdwlan30.bin` 只是高度可能、**未被实物证明**；其他机型有 system/vendor 分区及 `.b80/.b82` 变体先例。脚本必须递归探测，不得写死 | 未核实 |
| 通用 board-2 | 是否含 OP3T 条目未核实，本地判断大概率固件超时/校准不对，不能指望 | 未核实 |
| 合规 | 标准固件可再分发；定制 board 为专有 blob 无再分发许可。公开仓/镜像零定制 blob，只放提取脚本首启本机生成；不从 pmOS.apk 提取打包；`BOARD2_URL` 默认关闭、仅本地注入备选 | 本地共识 |

### 1.4 ath10k-bdencoder 与 JSON names

工具为 qca-swiss-army-knife 的 Python3 脚本：

```bash
ath10k-bdencoder -c board-2.json -o board-2.bin # 创建（board API 2）
ath10k-bdencoder -e board-2.bin # 提取
ath10k-bdencoder -i board-2.bin # 查看 names/长度/CRC
```

JSON 为数组：`[{"names": [...], "data": "bdwlan30.bin"}]`，同一 data 可挂多个 names。

驱动 board name 生成逻辑：OTP BMI IDs 有效时 `bus=pci,bmi-chip-id=<>,bmi-board-id=<>`（可带 variant）；无效（含 board_id=0）时改用 `bus=pci,vendor=168c,device=003e,subsystem-vendor=<>,subsystem-device=<>`。**OP3T 的 subsystem vendor/device、OTP chip-id/board-id、variant 全部未核实，禁止写死。**

首启脚本设计：

1. 前置：刷机前全分区备份（modem/persist/EFS）；modem 分区刷机后保留；rootfs 显式装 `python3` + `mtools`，bdencoder vendor 进仓或钉 commit，不在线下载。
2. 探测：定位 modem 分区（by-partlabel 命名真机确认），只读用 mtools 递归列 FAT 目录找 `bdwlan30.bin`（含 `image/` 与根目录两种位置），记录实际命中路径；发现 `.b80/.b82` 变体只记录默认不用。
3. 动态 names：PCI IDs 从 `/sys/bus/pci/devices/0000:01:00.0/{vendor,device,subsystem_vendor,subsystem_device}` 运行时读取拼名（去 `0x` 前缀、小写四位十六进制，格式以 dmesg 请求名为准校准）；首次加载失败则解析 dmesg 实际请求名原样补进 names 重生成。
4. 安装：原子写入 `/usr/lib/firmware/ath10k/QCA6174/hw3.0/board-2.bin`，移走通用 `board-2.bin.zst`，重载 `ath10k_pci` 或重启；以 dmesg board_file 行 + wlan0 出现验证；`ath10k-bdencoder -i` 回读校验并记录 sha256。
5. 状态与失败：状态标记防重复、脚本幂等可手动重跑；与 a530_zap/venus 同流水线但独立记状态；提取失败只告警不阻塞 USB gadget SSH（172.16.42.1），降级仅 USB 网络。modem 分区全程只读，生成物只落本机不进仓。
6. 回退备选：原始 bdwlan30.bin 直接作 API1 `board.bin`；走此路须同时移走通用 board-2.bin 防先命中通用校准。

### 1.5 模式、速率、漫游、NM 配置

| 项 | 事实 | 等级 |
|---|---|---|
| 模式 | ath10k 驱动层支持 AP/IBSS/mesh/monitor，QCA6174 他机 `iw list` 含 P2P-client/GO/device；**OP3T 本机 AP/monitor/P2P/STA+AP 并发/hostapd 全部未实测**，无头以 STA 为主，AP/monitor 只列可选验收不作承诺 | 驱动核实/未核实 |
| 速率预期 | 同 SoC 小米5 pmOS 明文「WiFi works, but is unstable and reception is bad」；社区 Armbian 短传输仅 0.588–0.652 MB/s。**不能拿 867Mbps PHY 当预期**，验收必须吞吐+浸泡 | 转述 |
| WPA3 坑 | QCA6174 他机报告 WPA2/WPA3 混合模式 SAE 连接吞吐仅 20–30Mbps，限 WPA2-PSK 后 500–600Mbps，指向 PMF 软件加密路径。服务器 AP 侧优先 WPA2-PSK(AES)，PMF 设 optional，验收记录协商 key mgmt 与吞吐 | 转述（非 OP3T） |
| 法规域 | board 带美国法规域时 2.4GHz 12/13 信道被忽略（一加6转述），`iw reg set CN` 不保证解锁（信道表受 board/固件封顶）；OP3T board 国家码/DFS/功率未核实。扫不到自家 AP 先改 AP 信道 1/6/11 或 5GHz，不要先动 board 数据 | 转述/未核实 |
| MAC | 校准含 MAC，来源 OTP/board/persist 未核实；无 MAC 时驱动随机回退。首启记录永久 MAC 多次冷启动比对；NM 固定 cloned-mac permanent、scan-rand-mac no、dhcp-client-id=mac | 机制核实/未核实 |
| NM 配置 | 只用 NetworkManager+wpasupplicant（不用 iwd、不用 networkd/netplan），USB gadget 接口 unmanaged；drop-in 烘焙 `wifi.powersave=2`（关省电，arttttt 实机同做法）、cloned-mac permanent、scan-rand-mac no、dhcp-client-id=mac；连接级 autoconnect=true、autoconnect-retries=0，可固定 `wifi.band=a`/BSSID 减漫游抖动（代价 AP 变更自愈下降，故障注入验证） | 本地共识+源码核实语义 |
| powersave 与功耗 | 默认省电（=3）与断线/入站不可达多例相关，关省电是共识；单独关 powersave 的功耗增量未量化。cpuidle 是待机功耗命门：未修日均 65.2–68.1°C/约2.3W，per-core 后 46.0–47.9°C/约1.32W，cluster/system 后日均 43.3°C（WiFi 在线、Docker 空载、无风扇）。禁 suspend 与保留 cpuidle 不冲突 | 实测（arttttt）/未量化 |

### 1.6 WiFi 验收门禁

构建期：`dpkg -L linux-firmware-qualcomm-wireless` 含 QCA6174/hw3.0 三件套；镜像内明文 `.bin` 存在（非仅 `.zst`）；CONFIG 断言 §1.2 全项。

冷启动 10 次：`cat /proc/cmdline` 含双参数；`lspci -nn` 见 168c:003e；dmesg 无 `Phy link never came up`/firmware timeout/board fetch failure；10/10 自动联网，上电到 SSH ≤180s（首启含提取单独记录）；`iw dev wlan0 get power_save` 为 off；MAC 10 次不变；记录 `iw reg get` 与 12/13 信道状态。

吞吐延迟（局域网 iperf3，2.4/5GHz 分测，记录 AP 信道/带宽/信号）：最低可用 5GHz 单流上下行 ≥20Mbps、2.4GHz ≥10Mbps；目标 5GHz ≥100Mbps；优秀 ≥200Mbps。网关 ping 1000 包丢包 <0.1%、avg <10ms、mdev <10ms（空载）。WPA 混合模式异常低速时切 WPA2-PSK 复测对比。

浸泡：24h WiFi/Tailscale 零掉线（NM 日志无 disconnect/deauth）、日均温 ≤50°C 峰 ≤65°C、cpuidle 最深驻留 ≥80%；7 天同上加 SOC 45–55% 漂移 ≤5%、电池 ≤35°C、零复位。故障注入：AP 重启/信道变更/DHCP 续租/NM 重启/reboot/断电恢复，AP 恢复后 ≤120s 自动重连且 SSH/Tailscale 自愈。

---

## 2. USB OTG 扩展

### 2.1 控制器、PHY、角色判定

| 项 | 事实 | 等级 |
|---|---|---|
| 整机口 | USB 2.0 Type-C，支持 OTG（原厂系统 host 可用）；SoC 内 DWC3 是 USB3 IP 但整机只引出 USB2 数据线，**上限 HS 480Mbps，无 SuperSpeed、无 DP Alt Mode** | 规格核实/转述 |
| DTS | `&usb3` okay；`&usb3_dwc3` 只挂 `hsusb_phy1`、`maximum-speed="high-speed"`；第二个 DWC3 未 enable 控制器。整机一个口一条总线，所有扩展共享 480Mbps | 源码核实 |
| PHY | QUSB2（phy-qcom-qusb2）；SoC dtsi 带 DWC3 quirk（dis_u2_susphy、dis_enblslpm、utmi-l1-suspend 等）；arttttt 分支另加 `qcom,select-utmi-as-pipe-clk` 与 `snps,usb2-gadget-lpm-disable`，正是 QUSB2 autosuspend/PLL 坑的现成修法，不要自己乱加 DTS | 源码核实 |
| 角色判定 | Type-C 无 ID pin，靠 FUSB301（onsemi 全自主 CC 控制器，<15W、**无 USB PD BMC**）DRP 状态机判定。arttttt 分支含 `extcon-usbc-fusb301.c`（CONFIG_EXTCON_USBC_FUSB301），DTS 挂 `fusb301@21`（中断 PMI8994 GPIO5），usb3 胶水与 dwc3 子节点均接 `extcon = <&fusb301>`；probe 设 DRP、读初始状态、IRQ 上报 EXTCON_USB/USB_HOST + 极性 | 源码核实 |
| 切换机制 | dwc3-qcom 注册 extcon notifier：EXTCON_USB→peripheral 并开 VBUS override（qscratch UTMI_OTG_VBUS_VALID），EXTCON_USB_HOST→host。peripheral 必须靠 qscratch 编程，这是必须用 dwc3-qcom 而非 dwc3-of-simple 的原因 | 源码核实 |
| 无 typec 类 | DTS 无 usb-role-switch/connector 节点，`/sys/class/typec/`、`/sys/class/usb_role/` 不会出现，别按 sdm845 套路找。手动切角色唯一入口 dwc3 debugfs `mode`（通用机制，本机未测） | 源码核实/未核实 |
| 开机默认角色 | 由 FUSB301 当前 CC 状态决定，probe 主动读初始状态：插电脑→peripheral，插 OTG 设备/带电 Hub→host，不插→无事件 dwc3 停初始态，gadget 绑 UDC 也不枚举，等插入事件 | 源码核实 |
| VBUS 供电 | qcom-smbchg 含 OTG boost regulator + extcon；arttttt DTS 已接 `vbus-supply = <&chg_otg>`、`usb-psy-name = "qcom-smbchg-usb"`，`&pmi8996_smbchg` 已 enable。host 对外供电源码层接通，**实际插 U 盘枚举成功无实测记录** | 源码核实/未核实 |

### 2.2 CONFIG 缺口（fragment 必须补断言）

现 fragment 只写 gadget 侧（USB_GADGET/CONFIGFS/ECM/RNDIS/NCM/LIBCOMPOSITE），build 脚本只断言 CONFIGFS+ECM。OTG 优先以下必须逐项断言，现靠 pmaports 基础 config 兜底未核实，基础 config 一变静默丢功能：

- 控制器/PHY：`USB_DWC3`、`USB_DWC3_QCOM`、`PHY_QCOM_QUSB2`、`EXTCON`、`EXTCON_USBC_FUSB301`（分支新增符号，基础 config 大概率没有，**最可能漏**）、`CHARGER_QCOM_SMBCHG`（已有）。
- host 栈：`USB`、`USB_XHCI_HCD`、`USB_XHCI_PLATFORM`（dwc3 host 走 xhci-plat）、`USB_STORAGE`、`USB_UAS`、`USB_HID`、`USB_ACM`、`USB_SERIAL`+CH341/CP210X/FTDI、`USB_VIDEO_CLASS`、`SND_USB_AUDIO`。
- host 网卡：`USB_NET_CDCETHER`、`USB_NET_CDC_NCM`、`USB_NET_RNDIS_HOST`、`USB_RTL8152`、`USB_NET_AX88179_178A`。
- gadget 补充：`USB_CONFIGFS_ACM`、`USB_CONFIGFS_MASS_STORAGE`（现 fragment 没有）。

### 2.3 Gadget 角色（手机做设备）

arttttt 3T pmOS 服务器 USB 网卡 172.16.42.1、SSH 直达长期运行；gadget 网卡是全项目最硬证据。

网卡功能取舍（改掉现 overlay 纯 ECM，Windows 无内置 ECM 驱动会瞎）：

| 功能 | Linux | macOS | Win10 | Win11 | 结论 |
|---|---|---|---|---|---|
| ECM | ✓ | ✓ | ✗ | ✗ | 现 overlay 用的，Windows 救援主机连不上 |
| NCM | ✓ | ✓ | ✗ | ✓ | pmOS 2023-10 起默认 |
| RNDIS | ✓（弱化） | ✗ | ✓ | ✓（需 MS OS 描述符） | 只为老 Windows 留 |

推荐**双 configuration**：c.1 放 RNDIS（Windows 只认第一个，配 os_desc MSFT100 + compatible_id=RNDIS 自动绑驱动免 INF），c.2 放 NCM（Linux/macOS 跳过 RNDIS 选这个）。确认救援主机非 Win10 则单 NCM 更简单。RNDIS+NCM 不要塞同一 configuration。

configfs 要点（对照现 overlay 缺项）：

- 固定 `dev_addr`/`host_addr` 本地管理 MAC（如 02:xx）与 `serialnumber`，否则每次枚举 MAC 随机、主机侧配置失效。
- 复合设备（网卡+ACM）设 `bDeviceClass=0xEF, SubClass=0x02, Protocol=0x01`（IAD），否则 Windows composite 拆接口绑不上类驱动。
- VID/PID 不用现脚本 Google 0x18d1:0x4ee2 占位（Nexus ID，Windows 会按它找驱动）；用 Linux Foundation 0x1d6b 段或 pmOS 0525:a4a2 一类已登记 gadget ID。
- `MaxPower` 写 500mA 量级；绑 UDC 是最后一步，改配置前先解绑。
- 静态 IP 172.16.42.1/24 + 主机预置 172.16.42.2/24 不依赖 DHCP（已定）；NM unmanaged usb0（已配）。
- **服务须感知角色**：现脚本无条件绑 UDC 等 usb0，host 角色开机 usb0 不存在→服务失败。改法：绑前查 extcon/UDC state，host 时 exit 0 跳过；udev 监听 extcon/UDC change，切回 peripheral 时重拉 gadget 服务。

串口 ACM：`functions/acm.GS0`→手机 `/dev/ttyGS0`，主机 Linux ttyACM0/Windows COM 口（类驱动内置）；`serial-getty@ttyGS0` 得不依赖网络的登录控制台，cmdline 加 `console=ttyGS0,115200` 看 gadget 起来后的启动日志。建议与网卡同 configuration 复合，是除 SSH 外最值的第二救援通道。它不是硬件 UART，panic 前/早期日志看不到；真串口需自制 jig 不做。

Mass Storage gadget：`mass_storage.0/lun.0/file` 指镜像/块设备，`ro=1` 只读导出最安全（导日志/备份）；**绝不把正在挂载的 rootfs 分区 rw 导出**。价值低于网卡+ACM，列可选，CONFIG 先开。

ADB：原生 Ubuntu 无 adbd，须 FunctionFS+自备二进制，本机无先例；SSH+ACM 已覆盖，**不做 ADB**。fastboot 救援在 lk2nd 层（音量下开机、`fastboot oem log`），与内核 USB 角色无关天然保留；`fastboot flash userdata` 是 no-op 假成功，userdata 走 TWRP adb+dd，**TWRP 分区不能动**，它是刷机/救砖 ADB 通道。

### 2.4 Host OTG（手机做主机）

证据状态：原厂 OTG host 可用；分支源码链路完整（FUSB301 extcon→dwc3-qcom 切 host→vbus-supply 开 SMBCHG boost→xhci 枚举）；**主线下实际枚举外设无实测记录，这是验收第一关。**

| 外设 | 驱动/预期 | 注意 |
|---|---|---|
| U 盘/移动硬盘/SSD 盒 | usb-storage/UAS，HS 实际推算 25–40MB/s | 机械硬盘启动电流大 + SMBCHG inrush OCP 硬件 bug 记录，必须外接供电/带电 Hub；U 盘/SSD 盒大概率可直供待实测 |
| USB 网卡 | RTL8153(r8152)/AX88179/CDC-NCM，千兆口被 HS 压到推算 200–320Mbps，仍胜 WiFi 稳定性 | 做主链路见 2.5，与充电冲突先想拓扑 |
| 键鼠 | USB HID 零配置 | 救砖接键盘配 simplefb |
| 串口 | CP210x/CH340/FTDI/CDC-ACM，ttyUSB/ttyACM | 当跳板机接其他设备控制台 |
| 摄像头 | UVC，MJPEG 720p 在 HS 带宽内 | 原始 YUYV 高分辨率吃满总线 |
| USB 声卡 | SND_USB_AUDIO 类驱动 | 本机音频已放弃，这是唯一出声路径 |
| Hub | USB2 Hub 可用，多设备共享 480Mbps | **必须带独立供电**，无源 Hub+多外设必超 VBUS 预算 |

双角色切换：插拔触发 FUSB301 中断→extcon→dwc3 切模式，gadget 网卡与 host 外设互斥（同控制器同口），切 host 时 usb0 消失、SSH over USB 断，靠 WiFi/Tailscale 保持管理面。切换时延与反复插拔稳定性未实测，列门禁。

### 2.5 扩展场景与供电拓扑

场景落地：

- **USB 以太网**两形态二选一不能同时：(a) gadget 接电脑（救援/首启 172.16.42.1）；(b) host 插 USB 网卡接路由器（常开主链路替代 WiFi）。(b) 是 OTG 扩展核心收益，但与充电冲突。
- **USB 存储/Docker 数据盘**：ext4 + systemd mount（`nofail,x-systemd.device-timeout=10s` 防拔盘卡开机），fstab 用 UUID。Docker data-root 迁 USB 只建议带电 Hub+SSD 盒，且 overlay2 在 HS USB 上明显慢于 UFS；稳妥分工 UFS 放系统+Docker、USB 盘放备份/媒体/下载。
- **Hub 多设备**：带电 USB2 Hub 一拖网卡+SSD+串口，单口变扩展坞，总带宽共享属预期。
- **串口控制台**双向通：gadget ACM 登录本机，host 串口线登录别的设备。
- **救援保留**：lk2nd fastboot + TWRP adb 在内核外，前提只刷 boot/userdata 不动 recovery。

供电硬约束：

- **OTG VBUS 输出上限确切数值未核实**（PMI8996 OTG 限流档位未查到 3T 配置，PMI8998/PM8150B 的 0.5–1.5A 是另一代 PMIC 不能套用）。规划按保守值：直供只接单个低功耗设备（U 盘/网卡/键鼠/串口），硬盘/多设备一律带电 Hub。验收用 USB 电流表实测 VBUS 跌落与限流点回填。
- **OTG 与充电同时基本判死**：USB PD 不支持（FUSB301 无 PD BMC，PD Hub pass-through 不协商）；ACA/Y 线有 OP3T 本机求助帖无成功结论；带电 Hub 回灌 VBUS 与 SMBCHG boost 对顶有回灌风险未核实前不试。
- 推论：**host 模式 = 纯电池供电 + 给外设供电**，续航以小时计不能 24/7；50% 浮充只在 peripheral/充电角色成立。
- autosuspend：cmdline 加 `usbcore.autosuspend=-1` 或 udev 对 hub/存储/网卡写 `power/control=on`；gadget 侧分支 DTS 已带 lpm-disable；系统 suspend 必须 mask。
- 插拔事件驱动三件套：extcon/UDC change 按角色拉停 gadget；host 网卡出现 NM 自动 DHCP（按 MAC/接口名匹配连接）；存储按 UUID 触发 systemd mount。不轮询。

推荐拓扑**双形态按需切换**（不 host 常开）：

- **形态 A（默认常开 peripheral）**：Type-C 接 5V 充电器（或电脑），浮充 50%，WiFi+Tailscale 主链路；接电脑时 gadget 网卡+ACM 双救援。可无限期运行，是服务器的家。
- **形态 B（扩展时段 host）**：拔充电插带电 USB2 Hub（Hub 电源供外设，手机只出数据+少量 VBUS），挂 USB 网卡+SSD 盒+串口线；SOC 从 50% 起算，低电量告警（如 <25% Tailscale 推送、<15% 自动卸载 USB 存储提示切回 A）。适合大文件传输/有线跑批/外设调试等有界任务。
- 坚持有线常开只有两条路：形态 B + 每日切回 A 充电窗口接受中断；或接受电池深循环损耗（与浮充保电池既定策略冲突，须用户拍板）。
- 接线清单：能触发 host 的 USB-C 转 USB-A OTG 转接头（靠 CC 电阻判定，劣质头可能不切角色）、带独立供电 USB2 Hub、RTL8153 网卡、SSD 盒/U 盘、CP2102 串口线。全部 USB2 规格即可，USB3 配件也只跑 HS，别为速率多花钱，Hub 电源规格才是关键。

### 2.6 USB 验收门禁（顺序过，前关不过不进后关）

1. **角色判定**：`/sys/class/extcon/` 有 fusb301 节点；插电脑/OTG+U 盘状态正确翻转；dmesg 无 dwc3/fusb301/extcon 报错。插拔各 10 次判定 10/10、单次切换 <5s。
2. **Gadget 网卡**：Windows 11 与 Linux 主机各一台免驱出网卡，主机 172.16.42.2/24 ping 172.16.42.1 零丢包、SSH 成功；iperf3 双向 ≥150Mbps（HS+NCM 保守门槛，实测回填）。ACM 主机见 COM/ttyACM，serial-getty 登录成功。
3. **Host 枚举**：U 盘/网卡/键鼠/串口/Hub+双设备逐个插，`lsusb -t` 全枚举速率 480M；U 盘 dd 顺序读 ≥20MB/s；网卡 DHCP+iperf3 ≥150Mbps。每类插拔 5 次零失败、dmesg 无 error -71/-110 风暴。
4. **供电实测**：电流表测直供 U 盘/网卡 VBUS ≥4.75V；带电 Hub 形态记录 bq27541 current_now 基线；SOC 50% 跑形态 B 典型负载测续航小时数回填，低电量告警/自动卸载触发正确。
5. **长稳**：形态 A 7 天内 gadget 拔插 10 次 SSH 均恢复；形态 B 24h（Hub+网卡+SSD）dmesg 无 disconnect/reset、存储无 IO error、网卡 ping 网关丢包 <0.1%。
6. **配置断言**：CI grep §2.2 全部符号 =y/=m 且模块进 initramfs/rootfs，缺一构建失败。

---

## 3. 充电与供电

### 3.1 充电链、驱动、CONFIG、sysfs

硬件链：PM8994 主 PMIC，**PMI8994** 含 SMBCHG 充电块（compatible `qcom,pmi8994-smbchg`），不要混写。电量计 TI bq27541（I2C 0x55，DTS `fuel-gauge@55`），库仑计积分电芯净电流；插电时充电器直供系统，电量计只看进出电芯净电流看不到整机功耗——这是闭环成立原因，也是不能用 current_now 推算整机功耗的原因（拔电时才等于整机电流）。充电不依赖 ADSP/SLPI/modem；AP 挂死时 PMIC 按最后 input_current_limit 继续供电，浮充回路失效危险是悄悄充满或放空，守护须有外部存活/SOC 漂移监控。

驱动来源：2022-08 Yassine Oudjana 8 补丁系列新增 `qcom-smbchg.c`，cover letter 明说只支持 USB 输入 5V、input current limit 上限 3A，支持 OTG regulator 与 extcon。**是否合入上游主线/6.12 stable 未找到确证**，充电靠 arttttt 分支带的使能补丁，不是纯上游自带；构建必须断言源码与 CONFIG 落地，刷机后第一验收项就是充电+限流节点。pmOS wiki 旧文「无充电驱动须 recovery 充电」与补丁投递矛盾未解，以 arttttt battery-guard 节点存在为强证据，本机必须实测。

CONFIG：`CHARGER_QCOM_SMBCHG`（depends MFD_SPMI_PMIC/OF/EXTCON/REGULATOR，select QCOM_PMIC_SEC_WRITE）；`BATTERY_BQ27XXX` + `BATTERY_BQ27XXX_I2C`（后者 default y，fragment 只写前者，断言一并查）；不开 `BATTERY_BQ27XXX_DT_UPDATES_NVM`。

DT 缺口：binding 必填 monitored-battery、otg-vbus 子节点，battery 侧 constant-charge-current-max-microamp 与 voltage-max-design-microvolt 缺一 probe -EINVAL。上游 common dtsi battery 只有 simple-battery、恒流上限 3000000、voltage-min 3400000，**未见 voltage-max**；arttttt 分支必然另有补丁补此值，确切数值未核实不得编造。刷机前反编译 DTB 查四项齐全。

sysfs 单位通则：电压 uV、电流 uA、电量 uAh、温度 0.1°C、capacity 百分比。

充电器侧 `/sys/class/power_supply/qcom-smbchg-usb/`（属性仅十项，无 capacity/current_now/temp）：

| 属性 | 读写 | 说明 |
|---|---|---|
| `status` | 只读 | Charging/Discharging/Full/Not charging/Unknown；termination/inhibit→Full，浮充限流可能误报 Full/Not charging，**不能用 status 判 SOC** |
| `charge_type` | 只读 | None/Trickle/Fast/Unknown |
| `health` | 只读 | Good/Warm/Overheat/Cool/Cold/No battery/Unknown；温度阈值由 PMIC NTC 决定未核实 |
| `present` | 只读 | 0/1 |
| `online` | 可写 | 写 0/1 启停 USB charge path |
| `constant_charge_current` | 可写 | uA，不超 DTS 上限 3000000 |
| `constant_charge_current_max` | 只读 | uA，来自 DTS |
| `input_current_limit` | 可写 | uA，档位见 3.2；回读不可靠不用作验收 |
| `usb_type` | 只读 | Unknown/SDP/DCP/CDP |
| `charge_term_current` | 只读 | uA |

电量计侧 `/sys/class/power_supply/bq27541-0/`（节点名实测，属性清单以真机 `ls` 为准）：`capacity` %、`current_now` uA（+充/−放，实为 Average Current 寄存器平均值非瞬时尖峰）、`voltage_now` uV、`temp` 0.1°C、`charge_now/full/full_design` uAh（老化看 full/design 比值）、`cycle_count`、`power_avg` uW、`status/health/present`。

初始化行为：启用 charger inhibition、automatic recharge、current termination；recharge threshold 100mV 是硬件满充复充阈值与 50% 浮充无关；float voltage 取 DTS voltage-max（3.60V 起 20mV 步进至 4.50V 向下取整）。改 DTS 降浮充电压理论可硬件限充，OP3T 未验证且与 SOC 标定脱节，只列未核实备选不推荐。temp-shutdown 中断禁用 charging 与 USB path（触发温度未核实）；remove 时禁用两者，印证**充电驱动绝不热卸载**。

### 3.2 Dash 放弃、5V 上限、限流档位

Dash Charge 5V/4A 20W 是 OPPO VOOC 专有协议，需专用充电器+线缆通信针脚，专有部分二进制 dashd blob；qcom-smbchg 只做标准 5V、ICL 上限 3A 无 Dash 握手，插 Dash 头只按普通 DCP 充（usb_type 识别结果未核实）。放弃无损失：常开不需要快充，20W/4A 对 2016 老电芯是热与老化负担，浮充净电流≈0 时 1.5–2A 输入足够，移植 dashd 到主线/glibc 无先例收益为零。原装 Dash 头可当普通 5V 头用，普通模式输出能力未核实以实测为准。

`input_current_limit` 档位，写值 uA **向下取最接近档位**：

- 写 <100000（含 0）→ 禁用 USB charge path，系统纯电池放电（闭环 bleed down 靠此）。
- Low-current 四档 100/150/500/900mA。
- High-current PMI8994 表（mA）：300,400,450,475,500,550,600,650,700,900,950,1000,1100,1200,1400,1450,1500,1600,1800,1850,1880,1910,1930,1950,1970,2000,2050,2100,2300,2400,2500,3000。死区：无 800/1300/1700/2200 档，2500–3000 无中间档；守护 STEP=80mA 与档位不对齐，跨死区实际限流停滞数 tick 后跳变，闭环靠 current_now 自愈，验收不期待写入=生效。
- 写 >3000mA→3000mA。**普通 5V 充电电流上限即 3A 输入（15W）**，电池恒流上限 DTS 亦 3A；实际受充电器/线缆压降/AICL/温度/负载分流限制。
- HC 模式写限流 override 并禁用 AICL（AICL 只在初始化/插入检测时对 DCP/CDP 启用，守护第一次写 ICL 后接管）：弱充电器/细线时防塌压保护被闭环接管，闭环只看电池净电流不看 VBUS 塌陷，供不出设定 ICL 时表现为 ICL 顶格 SOC 仍下跌。验收须足额充电器并监控 SOC 漂移告警。

### 3.3 50% 闭环浮充算法

arttttt `op3t-battery-guard` 原文，比例控制+积分步进，无 bang-bang 停充/复充阈值：

- 周期 20 秒读 `capacity` 与 `current_now`。
- 期望电池电流 `sp = clamp(40000*(50-SoC), -900000, +900000)` uA（偏离 1% 期望 40mA 净充/放）。
- `diff = current_now - sp`，死区 ±50mA：diff<−50mA 则 ICL+=80mA，diff>+50mA 则 ICL−=80mA，死区内不动。
- ICL 初值 300mA，clamp [0, 1500mA]（2A 电源可设 2000mA），每 tick 写 input_current_limit。
- SOC=50 时 sp=0 输入=系统消耗净电流≈0；SOC<50 缓慢补电（净充上限 900mA）；SOC>50 时 ICL 降至 0 靠负载放电回落。响应慢：ICL 每 20 秒动 80mA，0→1.5A 约 6.3 分钟，满载突增电池先补差额 SOC 短时下跌正常，验收看长时均值。

脚本缺陷：无温度降流；无 online 检查（拔电仍写 ICL 顶到 ICL_MAX，重插瞬间最大限流充数分钟对老电池不友好，补 online 门控）；无 SOC 漂移告警；无守护存活监控；读不到 capacity 默认 soc=TARGET（传感器失效假装在目标）。

实测效果（arttttt 转述）：净电流近零系统靠墙电；SOC 50%→46% 漂移（自放电+闭环放任，偏低是想要方向）；电池温度 24.7°C；拔电单点 −610mA@3806mV=2.3W（cpuidle 未修时）。capacity 按化学模型估算，老电芯+长期 50% 不做满充满放学习漂移不可避免，验收看趋势+voltage_now 交叉（50% 静置约 3.7–3.8V）。

### 3.4 电池老化、鼓包、温度保护

- 50% 浮充+电池低温是低应力工况（100% SoC+高温老化显著快于 40–60%，温度每 +10°C 约翻倍），但 2016 电芯已有不可逆老化，浮充只减速不逆转。拆电池不可行：PMIC 无电芯缓冲，电流尖峰拉垮电源轨重启，电池必须保留作缓冲。
- 鼓包检查：上线前目检后盖缝隙/屏幕翘起/机身不平，已鼓包换电芯不上线；放不燃平面远离可燃物；每月查缝隙厚度；鼓包/异味/异常发热/嘶嘶声立即停充断电隔离不挤压不刺破。24/7 插电手机数月鼓包是常见案例。
- 软件老化指标：charge_full/design 比值、cycle_count、50% 静置 voltage_now、满载电压跌落（内阻）；比值过低（如 <60% 建议阈值非标准）或电压异常换电芯。换电池 BMS 变体（bq27441 等）电量恒满/恒空有同族案例，上线前验证 capacity/current_now 可信。
- 温度保护分层：硬件 health warm/hot 位+temp-shutdown 中断（阈值未核实）；软件守护当前无温度降流，补：电池 >35°C 告警、>45°C 降 ICL/降载（建议阈值非硬件阈值）。

### 3.5 供电拓扑、满载掉电、断电自启

功耗锚点：待机 WiFi 在线 Docker 空载 cpuidle 修好放电均值约 1.32W；cpuidle 未修 2.3W 单点；满载编译估计 4–6W。输入预算推算（效率未实测）：5V/1.5A ICL=7.5W 待机绰绰有余满载勉强；5V/2A=10W 满载余量更稳。建议正规 5V/2A 以上（或 5V/3A）充电器+短粗线，ICL_MAX 1.5A 起步满载验收不过再升 2A；不用电脑 USB 口（SDP 500mA）或弱充电宝长期供电。

边充边满载：系统功耗 > 输入×效率时差额电池补，SOC 持续下跌至低电关机；闭环只能顶 ICL 不能创造功率。判据长时净电流均值 ≥−50mA 且 SOC 不持续下跌。充电发热与 SoC 发热叠加撞 thermal 降频后功耗自限，掉电与降频是同一热预算两面。

OTG 预算：单口物理互斥（gadget/充电 VBUS 输入 vs host VBUS 输出），带 PD 充电 Hub 因无 USB-PD 兼容未核实不推荐；OTG 输出上限未核实按 §2.5 保守规划，扩展存储优先走网络。

断电自启分两层：

1. **电池未耗尽**：市电中断电池无缝接管，恢复后闭环自动拉回 50%，先例支持。50% SOC 待机续航以真机 charge_full 实测为准不编造。
2. **电池耗尽关机后来电**：默认大概率停充电模式不自动进 Linux。原厂关机插电进 charger boot mode；lk2nd 充电模式逻辑为冷启动+无硬复位+无电源键+充电器 present→充电模式；`fastboot oem off-mode-charge 0` 官方语义禁用离线充电插电直接开机，但 OP3T 原厂 bootloader 是否支持/持久、lk2nd 是否接管均未核实；`lk2nd,auto-boot-charger` 是 msm8916 板子说法对 msm8996 未找到源码证据不得当结论。智能插座+外部探活只能断电重启解决不了停充电模式。**必须真机实测**，失败即部署约束（UPS/电量告警/人工开机）。

### 3.6 与 WiFi/USB 相互影响、thermal

充电不干扰 WiFi 射频，干扰链是热：充电+满载+WiFi 流量叠加推高 SoC 温度撞 thermal trip 降频吞吐下降但功耗自限。thermal-zones cpu 绑 tsens 通道，trip 75°C passive/90°C warn/110°C critical（分支一致性未核实，刷机后读 trip_point 核实）；75°C 才降频对密封无风扇太高，设保守 cpufreq 上限+用户态热看门狗读 cpu thermal zone 与 bq27541 temp 提前降载。电池温度与 SoC 温度解耦（实测电池 24.7°C 时 SoC 65–68°C）两个都要监控。ath10k 省电断连独立坑一并查。USB gadget 救援与充电同口共存（peripheral），OTG host 与充电互斥。

### 3.7 充电验收门禁

1. **节点与构建断言（刷机后第一项）**：`ls /sys/class/power_supply/` 应有 qcom-smbchg-usb、bq27541-0；CONFIG 四项 y（或 m 已加载）；插电 online=1；capacity/current_now/voltage_now/temp 读数合理（voltage 3.4–4.4V 量级、temp 室温量级）。构建机反编译 DTB 查 voltage-max、恒流上限、monitored-battery、otg-vbus 四项。
2. **限流功能**：停守护手动写 ICL 500mA→1A→0，每档等 60s 看 current_now：ICL 增大净电流向正移动量级可辨，写 0 转负；恢复守护 SOC 向 50% 收敛；记录 usb_type。不用 ICL 回读判生效。
3. **浮充 24h**：每 5 分钟采样 capacity/current_now/voltage_now/temp/online 落盘；SOC 全程 45–55%，净电流 |均值| ≤50mA，电池 temp 峰 ≤35.0°C，health 恒 Good，dmesg 无 batt-hot/temp-shutdown。
4. **满载不掉电 1–2h**：stress-ng/Docker 满载+采样+CPU 温度频率；SOC 不持续下跌，净电流均值 ≥−50mA，无 thermal trip/复位；不过则 ICL_MAX 1.5A→2A 或降 cpufreq 上限重测。
5. **7 天常开**：待机日均 ≤50°C 峰 ≤65°C，电池 ≤35°C，SOC 漂移 ≤5%，uptime 零复位，容器零异常重启，守护存活，日志无新增 smbchg/bq27541/thermal 错误。
6. **断电恢复单独实测（预期可能失败）**：拔电 10 分钟续跑 SOC 缓降、插回自动回充 SSH 不断；关机插电观察自动进 Linux 还是停充电模式；`fastboot getvar all` 记录 off-mode-charge，试 `fastboot oem off-mode-charge 0` 后重复。失败记录为部署约束不假定可用。
7. **老化基线**：上线前后盖缝隙/屏幕翘起照片存档，记录 charge_full/design/cycle_count，7 天后复查，此后每月目检。

---

## 4. 三项优先级总表

| 项 | 状态 | 单点风险 | 定稿必须改的文件与参数 |
|---|---|---|---|
| WiFi | 可用（待量化） | board-2 首启提取路径/names 未核实；同族不稳定先例 | cmdline 双参数烘焙；首启提取服务（探测 bdwlan+动态 names+失败降级）；固件明文三件套断言+移走通用 board；NM drop-in（powersave=2/MAC 固定/无限重试）；CONFIG 断言 §1.2 |
| USB OTG | 降级可用（host 待实测） | host 枚举无实测；VBUS 上限未核实；与充电互斥 | fragment 补 host CONFIG 断言 §2.2；overlay gadget 改 NCM/RNDIS 双配置+固定 MAC+VID/PID+角色感知服务；udev 三件套（角色拉停/NM 网卡/UUID mount）；cmdline `usbcore.autosuspend=-1`；dr_mode 保持 otg 不强制 peripheral |
| 充电 | 可用（待本机验收） | 耗尽后来电自启大概率不成立；老电芯鼓包；SMBCHG 靠分支补丁非纯上游 | 守护脚本补 online 门控+温度降流+SOC 漂移告警+存活监控；CONFIG 四项断言；DTB 四项核查；ICL_MAX 1.5A 起步；断电自启实测列入验收 |

## 5. 首版镜像必须烘焙的配置清单

**WiFi**：cmdline `pcie_aspm=off pci=nomsi`；ath10k 明文固件三件套（firmware-6/board/board-2 通用版移走或覆盖策略明确）；首启 board-2 提取服务+python3+mtools+bdencoder（钉版）；NM drop-in powersave=2/cloned-mac permanent/scan-rand-mac no/dhcp-client-id=mac，连接 autoconnect 无限重试，USB gadget 接口 unmanaged；mask suspend targets+logind ignore（保 cpuidle）。

**USB gadget**：configfs 双 configuration（c.1 RNDIS+os_desc、c.2 NCM）+ACM 复合（IAD 类码）、固定 MAC/serial、合规 VID/PID、静态 IP 172.16.42.1/24、serial-getty@ttyGS0、角色感知服务+udev 角色事件重拉。

**OTG host**：fragment host CONFIG 全断言（§2.2）；`usbcore.autosuspend=-1`；NM USB 网卡连接模板（按 MAC 匹配 autoconnect）；存储 UUID mount 模板（nofail+device-timeout）；低电量告警/自动卸载脚本（形态 B）。

**充电限流**：battery-guard 守护（TARGET=50、ICL_MAX=1500000 起步、20s 周期）+补 online 门控/温度降流（>35°C 告警、>45°C 降流）/SOC 漂移告警；power 采样日志服务；thermal 用户态看门狗（cpu zone+battery temp 提前降载）。

## 6. 刷机后第一验收顺序

**充电 → WiFi → USB gadget 救援 → OTG 扩展 → 其余**

1. 充电：节点/CONFIG/DTB 断言→限流三档→浮充收敛（§3.7-1/2）。不过不进下一步（常开命门，先于 Docker/Tailscale）。
2. WiFi：冷启动联网 10 次→SSH/Tailscale→吞吐延迟分级（§1.6）。board 提取失败先走 gadget 救援排查，不盲刷。
3. USB gadget 救援：双主机免驱网卡+ACM 登录+拔插恢复（§2.6-1/2）。这是后续所有排查的退路，必须在 OTG 实验前确认。
4. OTG 扩展：角色判定→host 枚举逐类→供电实测→形态 B 续航（§2.6-3/4）。
5. 其余：Docker/Tailscale/GPU/Venus/基带实验，最后 24h 浸泡→7 天常开+断电恢复实测。

## 7. 给定稿执行的决策问题（6 条）

1. board-2 提取失败时首版是否接受「仅 USB gadget 网络」降级交付，还是必须 WiFi 通才算首版完成？
2. 救援主机操作系统是什么（Win10/Win11/Linux/macOS）？决定 gadget 单 NCM 还是 RNDIS+NCM 双配置。
3. OTG host 形态 B 的目标外设清单与单次时长（网卡主链路/SSD 扩容/Hub 多设备）？决定 CONFIG 断言范围与低电量策略阈值。
4. 是否接受形态 A 为唯一常开拓扑（WiFi 主链路），有线常开需求是否强到要接受每日充电窗口或电池深循环？
5. 充电器规格定版：5V/2A 还是 5V/3A，ICL_MAX 首版 1.5A 还是直接 2A？满载验收不过时的降频上限怎么定？
6. 断电自启实测若失败，部署约束选哪个：UPS 保电、电量告警人工开机、还是接受停充电模式等人工？

## 8. 未核实清单（不得以推测填空）

- WiFi：arttttt 6.12 逐项 CONFIG 与 ASPM L0s 补丁；board name 三要素；bdwlan30.bin 确切路径与变体；noble wireless 子包清单；整机天线/协商速率/吞吐；AP/monitor/P2P；法规域/12-13 信道；MAC 来源；关 powersave 功耗增量。
- USB：host 实际枚举实测；VBUS 限流档位/上限；FUSB301 host 方向映射正确性（gadget 方向有实测）；ACA/Y 线/Hub 回灌 OTG+充电；debugfs 手动切角色本机可用性；各吞吐数字为 HS 推算非实测。
- 充电：qcom-smbchg 合入上游状态与分支版本差异；DTS voltage-max 确切值；本机电池 charge_full/cycle_count/鼓包/读数可信度；Dash 头 usb_type 识别；health 温度阈值与 temp-shutdown 温度；满载真实功耗与充电效率；off-mode-charge 支持/持久与 lk2nd 最终行为；数月浮充老化结果。

## 9. 来源 URL

WiFi：
- arttttt 实机文章 https://hackernoon.com/how-i-turned-a-oneplus-3t-into-a-postmarketos-home-server
- arttttt helpers（powersave 配置）https://github.com/arttttt/oneplus3t-pmos-server/blob/master/build/aports/op3t-helpers/APKBUILD
- QCA6174 模块规格 https://www.silextechnology.com/connectivity-solutions/embedded-wireless/sx-pceac2
- DTS https://nxr.netbsd.org/xref/src/sys/external/gpl2/dts/dist/arch/arm64/boot/dts/qcom/msm8996-oneplus-common.dtsi
- Ubuntu 固件清单 https://packages.ubuntu.com/resolute/all/linux-firmware-qualcomm-wireless/filelist
- Alpine ath10k 清单 https://pkgs.alpinelinux.org/contents?branch=v3.19&name=linux-firmware-ath10k&arch=aarch64&repo=main
- ath10k-bdencoder https://raw.githubusercontent.com/qca/qca-swiss-army-knife/master/tools/scripts/ath10k/ath10k-bdencoder
- board 文件机制 https://wireless.docs.kernel.org/en/latest/en/users/drivers/ath10k/boardfiles.html
- ath10k 固件 API https://wireless.docs.kernel.org/en/latest/en/users/drivers/ath10k/firmware.html
- ath10k 校准/MAC https://wireless.docs.kernel.org/en/latest/en/users/drivers/ath10k/calibration.html
- 法规域补丁 https://lore.kernel.org/linux-wireless/165390996386.3436.14401468326254017675.kvalo@kernel.org/T/
- MSM8996 ASPM L0s 补丁 https://www.spinics.net/lists/stable/msg904884.html
- NM powersave 语义 https://networkmanager.dev/docs/api/1.56/settings-802-11-wireless.html
- QCA6174 WPA3 性能报告 https://lore.kernel.org/all/87cypnijr6.fsf@kernel.org/t/
- gemini pmOS 状态 https://moritz.ddns.berlin/kiwix/content/wiki.nura.eco_en_all_maxi_2026-10/Xiaomi_Mi_5_(xiaomi-gemini)

USB：
- 官方规格 https://www.oneplus.com/my/3t/specs
- NotebookCheck（OTG）https://www.notebookcheck.net/OnePlus-3T-Smartphone-Review.187397.0.html
- DTS https://mirrors.hust.edu.cn/git/linux-stable.git/tree/arch/arm64/boot/dts/qcom/msm8996-oneplus-common.dtsi
- qcom-smbchg 系列 https://lore.kernel.org/phone-devel/20220808073459.396278-1-y.oudjana@protonmail.com/raw
- arttttt vbus-supply 提交 https://github.com/arttttt/linux-op3t/commit/97b9484a3ae027788d5be649d731ec350c2ed8c4
- arttttt FUSB301 驱动提交 https://github.com/arttttt/linux-op3t/commit/245baf768839d883b537970d0a0bc3cc37207d59
- FUSB301 datasheet https://hr.mouser.com/datasheet/2/308/1/FUSB301_D-2314494.pdf
- pmOS RNDIS→NCM https://nura.eco/edge/2023/10/29/rndis-ncm/
- USB 电源管理文档 https://docs.kernel.org/5.10/driver-api/usb/power-management.html

充电：
- qcom-smbchg 系列 https://lore.kernel.org/phone-devel/1H1PLR.S9UFOHIJCU6S@gmail.com/T/ 与 https://lists.openwall.net/linux-kernel/2022/08/08/433
- battery-guard 原文 https://raw.githubusercontent.com/arttttt/oneplus3t-pmos-server/master/build/aports/op3t-helpers/op3t-battery-guard
- arttttt 功耗文章 https://www.cybersecurity-now.co.uk/article/330218/how-i-fixed-power-management-on-a-mainline-oneplus-3t
- power_supply 单位文档 https://docs.kernel.org/power/power_supply_class.html
- Dash 源码发布讨论 https://xdaforums.com/t/dash-charge-source-code-officially-released.3427665/
- charger boot mode 实测 https://alephsecurity.com/2017/03/26/oneplus3t-adb-charger/
- fastboot off-mode-charge 语义 https://source.android.com/docs/core/architecture/bootloader/fastbootd
- 电池存储老化参考 https://ftp.devill.net/Naila/00_OLD/Sites%20web/batteryuniversity/how_to_store_batteries.htm

本地文档：同目录 RESEARCH.md、PITFALLS.md、REPO-INVENTORY.md、LIBRARIES.md、CORE-SOC.md、FOUR-PARTY.md。
