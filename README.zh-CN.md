# OneCloud Printer — 玩客云网络打印与扫描服务器

> English version: [README.md](README.md)

基于 Armbian 的玩客云（OneCloud）网络打印与扫描服务器，通过 USB 连接 Samsung SCX-4521F 多功能一体机。

2026-12-05 的 `b3714c0` 记录了主机初始调查。同日后续检查记录了打印机 USB 识别（`04e8:3419`，完成 Phase 0）、部署和打印。真机扫描证据记录于 2026-12-07。详细结果见 [验收清单](docs/acceptance-checklist.md)。

---

## 项目简介

将 Samsung SCX-4521F 通过 USB 接入 Armbian 玩客云，改造成一台能够自动启动、无人值守、局域网打印、局域网扫描的完整网络多功能打印服务器。

### 硬件

| 组件 | 说明 |
|---|---|
| 主机 | 玩客云（Xunlei OneCloud） |
| 架构 | armhf / ARMv7（32 位，Phase 0 已确认） |
| 内存 | 981 MiB |
| 存储 | 6.9 GB eMMC |
| 操作系统 | Armbian 25.11.0-trunk bookworm（Debian 12） |
| 内核 | 6.12.43-current-meson |
| 打印机 | Samsung SCX-4521F（黑白激光 MFP，含 ADF） |
| USB 连接 | USB → SCX-4521F |
| 网络连接 | eth0 → 局域网 |

### 功能目标

- 手机网络打印（Mopria/AirPrint）
- Windows 网络打印
- macOS 网络打印
- Linux 网络打印
- 网络扫描（AirSane/saned）
- 平板扫描
- ADF 自动进纸扫描
- 多页扫描并合并 PDF
- 无人值守诊断报告

### 关键约束

- **无人值守真机测试**：现场无 SSH、无显示器、无键盘；设备自动启动、检测并生成报告
- **默认禁止自动打印/扫描/ADF 进纸**（`AUTO_PRINT_TEST=0` / `AUTO_SCAN_TEST=0` / `AUTO_ADF_TEST=0`）
- **架构已确认为 armhf**（非 ARM64）
- **不使用 Docker**

## 证据等级

本地检查和托管 CI 结果仅适用于受检版本或快照，均不能替代真机验收。真机验收分别记录玩客云功能、SCX-4521F 硬件、客户端打印和客户端扫描。检查范围与当前证据见 [验收清单](docs/acceptance-checklist.md#evidence-levels)。

没有手机也能运行[移动打印协议模拟](docs/network-printing.md#simulate-mobile-printing-without-a-phone)，验证 IPP 和 DNS-SD 前置条件，但不代替手机发现或实际出纸。真机验收见 [AirPrint 和 Mopria](docs/network-printing.md#iphone-airprint-and-android-mopria)。

## 配置

默认配置路径为 `/etc/onecloud-printer/onecloud-printer.conf`。安装和运行时按 `OCP_CONFIG_FILE`、`ONECLOUD_CONFIG`、`ONECLOUD_CONFIG_FILE` 的顺序选择第一个非空覆盖。其中 `OCP_CONFIG_FILE` 为主覆盖，后两项用于兼容旧配置。

安装时，外部配置必须已存在。安装器校验后导入统一部署路径，若已有配置与导入内容不同则拒绝覆盖。运行时可显式覆盖读取路径。读取已存在的配置依赖 Python 3，安全读取器通过目录文件描述符逐级打开并校验路径。持久化诊断使用 util-linux 的 `flock` 串行化诊断报告的恢复和发布，状态文件也在锁内写入。卸载和恢复工具的报告不受此锁约束。

`LOG_DIR` 必须使用 `/var/log/onecloud-printer` 或其子目录。`REPORT_DIR`、`STATUS_FILE` 和 `BACKUP_DIR` 必须位于 `/var/lib/onecloud-printer` 下。环境变量覆盖同样受此限制。已有路径组件不能是符号链接，且只能由可信所有者写入。`STATUS_FILE` 已存在时必须是常规文件。

## 路线图

| Phase | 内容 | 状态 |
|---|---|---|
| Phase 0 | 环境调查 | COMPLETED |
| Phase 0a | 主机硬件调查 | COMPLETED |
| Phase 0b | 打印机 USB 识别 | COMPLETED |
| Phase 1 | 项目基础架构 | 真机已部署。服务启动、配置及报告读写、udev 规则匹配已验证。已验证断电重启后的自动恢复，物理拔插待测 |
| Phase 2 | 打印驱动（SpliX） | armhf 原生编译通过。真实 USB 队列使用 Debian 包，本地 USB 作业 #1 完成，用户现场确认出纸 |
| Phase 3 | 网络打印（IPP/Avahi/AirPrint/Mopria） | IPv4 IPP/DNS-SD 已验证，Windows 独立收到 mDNS PTR。Windows 直连 IPP 作业 #2 和 WSL Ubuntu 直连 IPP 作业 #3 各输出一页，用户已现场确认。Windows 系统添加队列报 `0x80070005`，AirPrint 和 Mopria 服务端 DNS-SD 与 IPP 格式检查通过。手机发现与实际出纸待测 |
| Phase 4 | 扫描驱动（SANE/xerox_mfp） | 隔离编译 Debian SANE 1.3.1-3 后，平板扫描及两页 ADF 扫描通过 |
| Phase 5 | 网络扫描（AirSane/saned） | AirSane 已部署，重启后 Windows 直连 eSCL 平板取图及 DNS-SD 验证通过。网络 ADF 及原生客户端待测 |
| Phase 6 | 真机自动化验收 | 已在真机验证自动报告及跨启动保留；写入中断恢复与断网 USB 检测通过模拟验证 |
| Phase 7 | 正式交付 | 部署及恢复工具已测试，ADF 扫描输出已合并为通过校验的两页 PDF。原生客户端验收待完成 |

详细计划见 [docs/PLAN.zh-CN.md](docs/PLAN.zh-CN.md)。

## 文档

| 文件 | 说明 |
|---|---|
| [README.md](README.md) | 英文 README |
| [README.zh-CN.md](README.zh-CN.md) | 中文 README（本文件） |
| [docs/PLAN.md](docs/PLAN.md) | 英文完整实施计划 |
| [docs/PLAN.zh-CN.md](docs/PLAN.zh-CN.md) | 中文完整实施计划 |
| [docs/hardware-report.md](docs/hardware-report.md) | Phase 0 硬件检测报告 |
| [docs/acceptance-checklist.md](docs/acceptance-checklist.md) | 验收清单 |
| [docs/risk-register.md](docs/risk-register.md) | 风险登记 |
| [docs/network-printing.md](docs/network-printing.md) | Phase 3 网络打印（IPP/AirPrint/Mopria） |
| [docs/drivers/splix.md](docs/drivers/splix.md) | SpliX 候选驱动记录 |
| [docs/drivers/sane.md](docs/drivers/sane.md) | SANE 扫描研究 |
| [docs/drivers/airsane.md](docs/drivers/airsane.md) | AirSane 网络扫描研究 |
| [docs/drivers/foo2zjs.md](docs/drivers/foo2zjs.md) | foo2zjs 备选驱动记录 |
| [SECURITY.md](SECURITY.md) | 安全政策与漏洞报告 |
| [CHANGELOG.md](CHANGELOG.md) | 发布历史与源码版本 |
| [docs/plan.txt](docs/plan.txt) | 原始需求文档 |
| [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) | 第三方许可证声明 |
| [LICENSE](LICENSE) | MIT 许可证 |

## 安全边界

- 本项目仅适用于可信局域网，不要将 IPP (631)、eSCL (8090) 或 CUPS 管理端口暴露到公网或不可信网段。
- 局域网内 IPP 打印默认无认证；CUPS Web 管理必须走 HTTPS 并登录管理员。
- 随项目提供的 AirSane 单元仅绑定 eth0，使用客户端白名单并关闭 Web 界面。
- saned 模板未预先授权任何客户端。启用服务前，填写明确的客户端地址并核查实际生效的 saned 配置。
- mDNS/DNS-SD 不防同网段伪造，发现服务 ≠ 已认证服务。
- 仅接入可信 USB 设备，并限制对玩客云的物理接触。匹配 VID/PID 不等于认证设备。详见[安全政策](SECURITY.md#scope-notes)。

## 许可证

- 自有代码：MIT
- 第三方代码：遵循各自许可证，详见 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)

## 技术栈

| 组件 | 选型 | 状态 |
|---|---|---|
| 打印框架 | CUPS | 已安装 `2.4.2-3+deb12u11`，已验证本地 USB 队列和网络 IPP |
| 打印驱动 | SpliX | Debian armhf `2.0.0+svn315-7` 和精确 SCX-4521F PPD 用于实际队列。相同版本原生编译通过 |
| 备选驱动 | foo2zjs | 仅作备选研究，未声称支持 SCX-4521F（见 [docs/drivers/foo2zjs.md](docs/drivers/foo2zjs.md)） |
| 扫描框架 | SANE | 玩客云已安装 Bookworm 1.2.1-2 |
| 扫描后端 | xerox_mfp（首选研究） | 隔离的 1.3.1-3 源码构建已验证平板取图 |
| 备选后端 | Samsung 历史驱动 | 未调查 |
| 网络扫描 | AirSane（优先研究） | v0.4.16 在 armhf 已部署，直连 eSCL 取图通过 |
| 备选网络扫描 | saned | 已在隔离网络验证 saned 枚举 |
| 服务发现 | Avahi/mDNS | 已安装 `0.8-10+deb12u1`，已验证 `eth0` IPv4 DNS-SD 和 `_universal` |

## 贡献

筹备真机验收期间暂缓功能贡献，欢迎提交文档修正和风险补充。
