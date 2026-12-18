# Build PonWrt Airoha

面向 **Airoha 平台设备** 的 PonWrt 固件构建仓库。当前已配置以下设备：

| 设备 | SoC / Subtarget | Profile |
| --- | --- | --- |
| Nokia XG-040G-MD（UBI） | AN7581 / `an7581` | `nokia_xg-040g-md-ubi` |
| Nokia XG-040G-MF（UBI） | AN7583 / `an7583` | `nokia_xg-040g-mf-ubi` |

构建源码使用 [1018ji/ponwrt](https://github.com/1018ji/ponwrt) 的 `master` 分支。仓库面向 Airoha 平台，后续可扩展支持其他 Airoha 设备。

当前固件以 Airoha PON 管理和基础路由功能为核心，保留 IPv6、LuCI 中文界面及必要的系统工具，并按自用需求扩展硬件加速管理、流量统计、网络代理、文件共享和 USB/存储功能。使用 APK 软件包管理器。

![PonWrt 状态页面预览，包含 CPU/PON 温度显示](assets/ponwrt-status-preview-20261023.png)

## 主要调整

| 项目 | 当前配置 |
| --- | --- |
| 镜像 | Initramfs 使用 ZSTD 压缩，保留 SquashFS 根文件系统 |
| 设备功能 | 保留 PON 管理，精简无线功能 |
| USB 与存储 | 显式启用 USB 3.0、USB Storage、UAS、block-mount、automount 自动挂载，以及 EXT4、exFAT、FAT32 和相关字符编码模块 |
| 网络扩展 | 集成 DAE Universe（Honk）、Nikki、OpenClash、ZeroTier、UPnP、ARP 绑定及网络唤醒 |
| DNS/DHCP | 使用 dnsmasq-full，保留 DHCP、DHCPv6、nftset；关闭 DNSSEC、权威 DNS、conntrack 和 TFTP 扩展 |
| 加密与 TLS | 启用 OpenSSL 速度及汇编优化、ChaCha20-Poly1305 优先策略，保留旧版 API 兼容；精简错误信息、ENGINE 及部分旧算法。内核 crypto 的 AES 改用平台加速实现（AN7581 为 NEON bitslice，AN7583 为 Crypto Extensions 并启用 GHASH CE），不再只用 `aes-generic`；用户态加密仍由 OpenSSL、Go 等按 CPU 特性自行选择 |
| SSH | 使用 Dropbear SSH 服务，精简 SSH 客户端及部分转发功能 |
| 内核与工具 | 保留 Honk 所需的 cgroup v2/BPF、network namespace、BTF 与 Kprobes；继续精简非必要 namespace、Swap 和 `procd-ujail`，保留 `procd-seccomp`；集成 htop、coremark 和 wakeonlan |
| LuCI | 集成 Bootstrap、Aurora、Carbon、OpenONU 主题及 Aurora 配置插件，移除「插件」「诊断」菜单 |
| 状态信息 | 显示 CPU/PON 温度、总 CPU 与每核使用率、PPE 流表已绑定/统计条目数；架构信息仅显示 CPU 架构和核心数 |
| 默认设置 | 集成 default-settings、default-settings-chn，初始化 LuCI 自动语言、中国时区及 NTP；默认 APK 镜像为 `https://mirror.nju.edu.cn/immortalwrt`（已有镜像配置时优先保留） |
| 其他 | 最大连接数设为 `30000`，启用 BusyBox `usleep` |

### 主要 LuCI 插件

| 分类 | 软件包 |
| --- | --- |
| 光猫与硬件加速 | `luci-app-pon`、`luci-app-airoha-npu` |
| 流量统计 | `luci-app-bandix` |
| 网络代理与组网 | `luci-app-daeuniverse`（仅 Honk）、`luci-app-nikki`、`luci-app-openclash`、`luci-app-zerotier` |
| 网络工具 | `luci-app-arpbind`、`luci-app-upnp`、`luci-app-wol` |
| 文件与存储 | `luci-app-filemanager`、`luci-app-ksmbd`（NAS 菜单） |
| 系统工具 | `luci-app-store`、`luci-app-ramfree`、`luci-app-ttyd` |

当前未启用 QuickStart，nas 和 nas_luci feeds 已注释。

### DAE Universe（Honk）

- 通过 `diy-part1.sh` 浅克隆 [QiuSimons/luci-app-daeuniverse](https://github.com/QiuSimons/luci-app-daeuniverse) 的上游 `master`，随上游更新；保留 LuCI 管理界面和 Doona 面板，仅启用 Honk，不构建 DAE/kdae。
- 上游 `/etc/config/daeuniverse` 默认 `enabled=0`，固件不会默认启动透明代理。
- Honk 要求 Linux 6.12+；当前 Airoha 内核为 6.18。公共配置启用 cgroup v2/BPF、network namespace、BTF 和 Kprobes；目标配置已启用 `CONFIG_NET_XGRESS`，Honk 软件包依赖负责引入 TC、veth、NFQUEUE 和 Geo 数据相关组件。
- PonWrt 已挂载 bpffs，但默认没有挂载 cgroup2。增加的本地兼容补丁只在 Honk 服务实际启用时挂载 cgroup2，不修改 PonWrt 上游源码。
- CI 在共享构建 Job 中，按本次 `source-lock.tsv` 锁定的 DAE Universe 提交预编译 AArch64 核心；各设备构建时同时校验上游提交和 Honk 源码版本，避免跨提交复用错误产物。
- Honk 上游目前标记为 early alpha；首次启用会调整网络 hook、命名空间和 sysctl，请保留带外管理通道。

### 精简功能与依赖

- 内核未保留完整容器支持；如需 Docker/LXC 或 `procd-ujail`，需恢复相应配置。
- 未主动选择 WireGuard、OpenVPN DCO、`ethtool-full`、`iperf3` 和 `tcpdump` 等软件包，可按需启用。
- OpenClash、Nikki 所需的 TUN、TPROXY、Socket 匹配等模块由软件包依赖及 `make defconfig` 处理；未主动选择不代表最终固件不包含这些依赖。
- 自定义 feeds 见 [`feeds.conf.default`](feeds.conf.default)，额外主题、Bandix 和 Airoha NPU 插件通过 [`diy-part1.sh`](diy-part1.sh) 拉取至 `package/custom/`。

上述内容以仓库当前选择及目标设备默认包为准，最终依赖和软件包清单由 `make defconfig` 及实际构建确定。编译配置由 [`config/common.config`](config/common.config) 与对应设备配置组合生成；实际生效选项以固件产物中的 `config.buildinfo` 为准。

## 编译与下载

1. Fork 本仓库。
2. 在 **Actions → PonWrt Builder → Run workflow** 的「选择构建设备」中选择 `all`、`nokia_xg-040g-md-ubi` 或 `nokia_xg-040g-mf-ubi`。
3. 成功后到 **Releases** 下载对应设备的固件 ZIP，包含 Recovery/Sysupgrade ITB、`config.buildinfo` 和 SHA256。

[构建工作流](.github/workflows/ponwrt-builder.yml) 支持多设备并行构建。失败时可在对应 Actions 运行的 Artifacts 中查看 `build-logs-<profile>`；Releases 以北京时间命名，并记录本次锁定的 feeds/custom 包提交。

## DHCP 租约主机名

点击 DHCPv4 租约主机名旁的铅笔设置显示名称，按 MAC 关联，支持汉字、英文字母、数字、普通空格、`-`、`_`，最多 32 个字符；首尾空格自动去除，留空恢复原名。DHCPv6 租约按同一 MAC 复用该名称，不提供单独编辑；MAC 依次取自租约本身、DUID-LLT/DUID-LL、仅含单个 MAC 的静态租约（先匹配 `DUID%IAID` 再匹配 DUID）；无法识别 MAC 或未设置名称时，继续显示原主机名。不修改 DNS 或 DHCP 地址分配。

保存后先暂存，IPv4、IPv6 租约表同步显示新名字。在原生更改窗口中，「关闭」保留暂存，「恢复」撤销待应用修改，「保存并应用」持久保存；应用时可能同时处理其他页面的待应用修改。

DHCP 租约主机名功能由 [LuCI 补丁](patches/feeds/luci) 实现。已有编译产物时，修改该补丁后应清理并重新编译 `luci-base`（含中文翻译）和 `luci-mod-status`。

## 补丁管理

工作流使用统一的 [`scripts/apply-patches.sh`](scripts/apply-patches.sh) 管理主源码、feeds 和 custom 包补丁。主源码补丁在克隆后、更新 feeds 前应用；feeds 与 custom 包先完成版本锁定，再应用对应补丁，避免补丁修改工作区后影响 Git checkout。

本地构建时，在对应阶段运行以下命令：

```sh
# 拉取 OpenWrt 源码后、更新 feeds 前
./scripts/apply-patches.sh source /path/to/openwrt

# 更新 feeds 并恢复 source-lock 后、安装 feeds 前
./scripts/apply-patches.sh feeds /path/to/openwrt/feeds
./scripts/apply-patches.sh custom /path/to/openwrt/package/custom
```

主源码补丁位于 [`patches/openwrt/`](patches/openwrt/)，各 feed 的补丁位于 [`patches/feeds/<feed>/`](patches/feeds/)，custom 包补丁位于 [`patches/custom/<package>/`](patches/custom/)。仅处理 `.patch` 文件，禁用的补丁会跳过。每个源码、feed 或 custom 包目录独立检查并应用整组补丁；已完整应用的补丁会跳过，冲突或部分应用时停止，不自动重置或丢弃已有修改。上游更新导致冲突时，需适配补丁后重试。
