# Build PonWrt Airoha

面向 Airoha 平台设备的 PonWrt 固件构建项目，基于 [1018ji/ponwrt](https://github.com/1018ji/ponwrt)，通过 GitHub Actions 自动编译和发布固件。

## 支持设备

| 设备 | SoC | Profile |
| --- | --- | --- |
| Nokia XG-040G-MD（UBI） | AN7581 | `nokia_xg-040g-md-ubi` |
| Nokia XG-040G-MF（UBI） | AN7583 | `nokia_xg-040g-mf-ubi` |

## 固件功能

以 PON 管理和基础路由为核心，包含 LuCI 中文界面、网络代理、流量统计、硬件加速管理、文件共享及 USB/存储等功能。

## 编译固件

进入 **Actions → PonWrt Builder → Run workflow**，在「选择构建设备」中选择：

- `all`：编译全部已启用设备。
- `nokia_xg-040g-md-ubi`：仅编译 Nokia XG-040G-MD。
- `nokia_xg-040g-mf-ubi`：仅编译 Nokia XG-040G-MF。

设备配置集中维护在 `config/devices.json`，新增设备时无需为每台设备单独复制一份 Workflow Job。

## 下载固件

构建成功后，在 [Releases](https://github.com/emory66/build-ponwrt-airoha/releases) 下载对应设备的 ZIP 包。每个压缩包按 Device Profile 命名，包含固件、`config.buildinfo` 和 SHA256 校验文件。

## 项目结构

- `config/common.config`：设备间共用的配置。
- `config/an7581.config`、`config/an7583.config`：对应平台的设备配置。
- `config/devices.json`：设备清单及并行构建设置。
- `scripts/`：配置准备与补丁处理脚本。
- `patches/`：OpenWrt 主源码及 feeds 补丁。
- `.github/workflows/`：自动构建与 Release 发布流程。
