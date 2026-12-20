# OneCloud Printer — 完整项目实施计划（中文版）

> 英文版：[PLAN.md](PLAN.md)

**项目目标**：将 Samsung SCX-4521F 通过 USB 接入 Armbian 玩客云，改造成一台能够自动启动、无人值守、局域网打印、局域网扫描的完整网络多功能打印服务器。

2026-12-05 的 `b3714c0` 记录了主机初始调查。同日后续检查记录了打印机 USB 识别（`04e8:3419`，完成 Phase 0）、部署和打印。真机扫描证据记录于 2026-12-07。详细结果见 [验收清单](acceptance-checklist.md)。

**架构确认**（Phase 0 真机检测）：armhf / ARMv7（32 位），非 ARM64。

---

## A. 项目整体架构

玩客云（OneCloud）运行 Armbian（Debian 12 Bookworm），通过 USB 连接 Samsung SCX-4521F 多功能一体机，通过 eth0 连接局域网。

```
┌─────────────────────────────────────────────┐
│           玩客云 OneCloud (armhf)            │
│                                             │
│  ┌──────────┐  ┌──────────┐  ┌───────────┐  │
│  │ printer  │  │   scan   │  │ diagnose  │  │
│  │ service  │  │ service  │  │ service   │  │
│  └────┬─────┘  └────┬─────┘  └─────┬─────┘  │
│       │             │              │        │
│  ┌────┴─────┐  ┌────┴─────┐  ┌─────┴─────┐  │
│  │  CUPS    │  │  SANE    │  │  报告生成  │  │
│  │ + SpliX  │  │ + AirSane│  │  状态记录  │  │
│  └────┬─────┘  └────┬─────┘  └───────────┘  │
│       │              │                      │
│       └──────┬───────┘                      │
│         ┌────┴────┐                         │
│         │  USB    │                         │
│         │ SCX-4521F                         │
│         └─────────┘                         │
│                                             │
│  ┌──────────────────────────────────────┐   │
│  │         eth0 (局域网)                 │   │
│  └──────────────────────────────────────┘   │
└─────────────────────────────────────────────┘
```

## B. 技术选型及理由

| 组件 | 选型 | 理由 |
|---|---|---|
| 操作系统 | Armbian 25.11 (Debian 12) | Phase 0 已确认 |
| 架构 | armhf / ARMv7 | Phase 0 真机检测确认 |
| 打印框架 | CUPS | Debian 原生包，低内存占用 |
| 打印驱动 | SpliX | Debian armhf 包已用于真实 SCX-4521F USB 队列，源码原生编译通过 |
| 备选驱动 | foo2zjs | 已作备选研究，尚未验证 SCX-4521F 兼容性 |
| 扫描框架 | SANE | Debian 原生包 |
| 扫描后端 | xerox_mfp（首选研究） | 社区讨论中较活跃的 MFP 后端 |
| 备选后端 | Samsung 历史驱动 | 独立备选研究 |
| 网络扫描 | AirSane（优先研究） | eSCL/AirScan/mDNS 兼容 |
| 备选网络扫描 | saned | SANE 原生网络 |
| 服务发现 | Avahi/mDNS | 用于网络服务发现和客户端自动发现。不是基本本地 CUPS 打印的前提。 |
| init 系统 | systemd | Armbian 原生 |

## C. 打印驱动可行性分析

### SpliX

- SCX-4521F 在 SpliX 项目支持列表中列出
- **官方状态：Untested**
- 实际队列使用 Debian armhf SpliX `2.0.0+svn315-7`、精确 SCX-4521F PPD 及包内滤镜。
- 上游活跃度仍是维护风险。Phase 2 分别记录原生编译和 USB 作业结果。

### foo2zjs

许可证和上游机型列表见 [foo2zjs 研究记录](drivers/foo2zjs.md)。确认打印机语言兼容并实际出纸后，才能将其作为可用备选。

### 不确定项

- 实际打印质量、速度、纸张处理均未测试

## D. 扫描驱动可行性分析

### SANE xerox_mfp（首选研究后端）

- 社区讨论中较活跃的 MFP 后端
- SCX-4521F 的 04e8:3419 在 SANE 资料中状态为 **Untested**
- 不得未经证据认定存在可直接使用的独立 samsung 后端

### Samsung 历史驱动（独立备选研究）

- 作为独立备选路径保留
- 需单独调查其许可证和 ARMv7 兼容性

### 扫描验证分级

| 级别 | 验证内容 | 状态 |
|---|---|---|
| 1 | USB 探测（lsusb 确认 04e8:3419） | DETECTED（SCX-4x21 Series） |
| 2 | SANE 设备枚举（`scanimage -L`） | DETECTED，手动 USB 复位后由 `xerox_mfp` 枚举 |
| 3 | 本地平板扫描（`scanimage`） | PASS，使用隔离构建的 Debian SANE `1.3.1-3`；Bookworm 后端超时 |
| 4 | 本地 ADF 扫描（`scanimage`） | PASS，使用同一隔离构建；两页图像通过校验 |

**不变量**：
- USB 识别成功 ≠ 扫描成功
- SANE 枚举成功 ≠ 实际扫描成功
- 实际扫描成功 ≠ ADF 扫描成功

## E. ARM 兼容性分析

- Phase 0 已确认：armhf / ARMv7（32 位），双核 Cortex-A5
- 以工具链检测结果作为构建目标选择的权威依据；不得根据 CPU 型号硬编码 `armv7hf`
- Phase 1 已记录原生工具链环境为 `armhf`、`arm-linux-gnueabihf`、32 位。
- 不假定 aarch64 可用
- 内存 981 MiB：CUPS + SANE + Avahi 可运行，但需限制并发
- 存储 5.5 GB 可用：足够安装软件和保留日志/报告
- 不使用 Docker

## F. 无人值守自启动设计

### systemd 服务拆分

| 服务 | 用途 | 独立性 |
|---|---|---|
| onecloud-printer.service | 打印服务 | 不依赖 scan/diagnose |
| onecloud-scan.service | 扫描服务 | 不依赖 printer/diagnose |
| onecloud-diagnose.service | 诊断服务 | 不依赖 printer/scan |

- 三个服务互不构成成功启动的前置依赖
- 诊断服务失败不能阻塞打印和扫描
- 任何服务失败保留日志和状态

### udev 热插拔检测

- 使用 udev 规则检测 USB 设备接入
- USB 设备延迟接入自动触发服务启动
- USB 等待时间默认 180 秒，写入配置文件可调

### 触发与重试策略

- 三个 systemd 单元均设置 `Restart=no`。启用后由开机触发，匹配的 USB 热插拔事件另触发打印和扫描单元。
- 保留 `StartLimitIntervalSec=300` 与 `StartLimitBurst=3`，限制触发频率。
- 打印和扫描进程内对 USB 探测做有限次数的指数退避。等待时限、重试上限和退避间隔可配置。

### 安全默认值

| 配置项 | 默认值 | 说明 |
|---|---|---|
| AUTO_PRINT_TEST | 0 | 禁止自动打印测试页 |
| AUTO_SCAN_TEST | 0 | 禁止自动扫描 |
| AUTO_ADF_TEST | 0 | 禁止自动 ADF 进纸 |
| USB_WAIT_TIMEOUT | 180 | USB 设备等待秒数 |

真实打印和扫描仅作为人工授权测试。

### 配置部署

安装器校验并导入已存在的外部配置到 `/etc/onecloud-printer/onecloud-printer.conf`，拒绝覆盖内容不同的现有配置。运行时允许显式覆盖读取路径，安全读取已存在的配置依赖 Python 3。变量优先级和读取方式见 [配置](../README.zh-CN.md#配置)。

## G. 离线测试设计

### 诊断状态机

七种状态分别定义：

| 状态 | 定义 |
|---|---|
| NOT_TESTED | 尚未执行检测 |
| DETECTED | 设备/组件被探测到（不等于 PASS） |
| PASS | 真机检测通过 |
| FAIL | 真机检测失败 |
| SKIPPED | 按配置或前置依赖被跳过 |
| SIMULATED | 仅模拟环境通过（不等于真机 PASS） |
| INCOMPLETE | 检测或报告写入未完成 |

**不变量**：
- DETECTED ≠ PASS
- SIMULATED ≠ 真机 PASS
- USB 识别 ≠ 扫描成功
- CUPS 启动 ≠ 客户端打印成功

每个检测项目独立记录状态，不合并。Phase 0 汇总采用独立的完成状态：主机调查为 `COMPLETED` 或 `INCOMPLETE`，USB 为 `DETECTED` 或 `PENDING`，整体为 `COMPLETED`、`COMPLETED_WITH_PENDING_ITEM` 或 `INCOMPLETE`。写入时拒绝不一致的组合；这些状态都不表示打印或扫描成功。

### 报告保护机制

- 写入流程：`tmp → fsync(file) → rename → fsync(directory)`
- 新报告生成失败时，上一份完整报告保留不动
- 每次开机检查上一次报告是否完整
- 未完成报告标记 `INCOMPLETE`，不得改写为 `PASS`
- 报告字段：唯一编号（UUID）、ISO 时间戳、boot_id、软件版本

### 报告目录

| 路径 | 用途 |
|---|---|
| /var/log/onecloud-printer/ | 运行日志（logrotate 轮转） |
| /var/lib/onecloud-printer/reports/ | 现场测试报告 |
| /var/lib/onecloud-printer/status.json | 运行状态（原子写入） |
| /var/lib/onecloud-printer/backup/ | 配置备份 |

### 备份与回滚

- 备份目录：`/var/lib/onecloud-printer/backup/`
- 备份内容：部署前配置文件、dpkg 软件包状态快照、备份时间戳、SHA-256 校验清单
- SHA-256 清单至少记录：文件相对路径、文件大小、SHA-256 值
- 恢复前验证清单；校验失败时停止自动恢复、保留原始备份、生成错误报告
- 卸载前先备份项目配置及受管理文件
- 安装和卸载共用项目文件清单。卸载保留其他本地文件以及系统的 CUPS、SANE 和 Avahi 软件包。
- 不得将唯一备份放在卸载时会被删除的项目安装目录中
- 卸载结束后输出卸载报告和恢复报告

### 证据等级

`IMPLEMENTED` 记录实现状态。`SYNTAX_CHECKED`、`OFFLINE_TESTED` 和 `SIMULATED_INSTALL` 各自记录所查版本、环境与结果。Bash CI 工作流定义了脚本检查、离线用例、UID 0 配置检查和模拟生命周期验证。托管运行仅能证明所记录版本的结果；CodeQL 只分析 GitHub Actions，不分析 Bash。

玩客云功能、SCX-4521F 硬件、真实客户端打印与扫描各自验收。证据定义与状态见 [验收清单](acceptance-checklist.md#evidence-levels)。

## H. 真机现场测试设计

- 用户将玩客云带到 SCX-4521F 旁边
- 只需插入电源、USB 和网线
- 设备自动启动、检测并保存报告到 `/var/lib/onecloud-printer/reports/`
- 用户带回玩客云后读取报告离线分析
- 无需 SSH、显示器、键盘或互联网

### 现场测试安全性

- 默认 `AUTO_PRINT_TEST=0` / `AUTO_SCAN_TEST=0` / `AUTO_ADF_TEST=0`
- 禁止自动打印测试页、禁止自动扫描、禁止自动 ADF 进纸

## I. 项目目录结构

```
Linux-Printer-SCX-4521F/
├── README.md                      # 英文主 README
├── README.zh-CN.md                # 中文 README
├── LICENSE                        # MIT
├── THIRD-PARTY-NOTICES.md         # 第三方许可声明
├── .gitignore
├── licenses/                      # 第三方许可原文
│   └── README.md
├── docs/
│   ├── plan.txt                   # 原始需求文档（保留原样）
│   ├── PLAN.md                    # 英文完整实施计划
│   ├── PLAN.zh-CN.md              # 中文完整实施计划
│   ├── hardware-report.md         # Phase 0 硬件检测报告
│   ├── acceptance-checklist.md    # 验收清单
│   └── risk-register.md           # 风险登记
├── install/                       # Phase 1 后创建
├── config/                        # Phase 1 后创建
├── src/                           # Phase 2 后创建
├── test/                          # Phase 1 后创建
```

## J. 分阶段开发任务

### Phase 0：环境调查（COMPLETED）

- **主机硬件调查：COMPLETED**
- **打印机 USB 识别：COMPLETED**（`04e8:3419`，SCX-4x21 Series）

- [x] CPU 架构确认：armhf / ARMv7
- [x] 内存确认：981 MiB
- [x] 存储确认：6.9 GB eMMC，5.5 GB available
- [x] USB 控制器确认：2× dwc2
- [x] Armbian 版本确认：25.11.0-trunk bookworm
- [x] 内核版本确认：6.12.43-current-meson
- [x] 网络接口确认：eth0 UP
- [x] USB 打印机识别（`04e8:3419`，SCX-4x21 Series）

**产物**：docs/hardware-report.md（已生成）

### Phase 1：项目基础架构

基础架构已部署到玩客云。`systemd-analyze verify` 通过，diagnose 和 printer unit 启动成功，配置及报告读写已验证。`udevadm info` 显示实际打印机匹配了规则的 `SYSTEMD_WANTS`。断电重启后，诊断和打印服务自动执行成功，新报告识别到 USB 打印机，CUPS、局域网 IPP 和 Avahi 发现恢复。物理拔插仍为 `NOT_TESTED`。

| 任务 | 目的 | 文件 | 技术 | 前置依赖 | 测试方法 | 验收标准 | 失败处理 |
|---|---|---|---|---|---|---|---|
| 创建目录结构 | 项目骨架 | src/, config/, install/, test/ | mkdir | Phase 0 | 目录检查 | 目录存在 | 重新创建 |
| 构建环境检测 | 确认编译目标和工具链 | src/build-detect.sh | dpkg --print-architecture, dpkg --print-foreign-architectures, gcc -dumpmachine, getconf LONG_BIT | Phase 0 | 执行脚本 | 实际输出记录到报告 | 使用实际结果决定编译目标 |
| systemd 服务定义 | 开机自启 | install/*.service | systemd unit | 目录结构 | systemd-analyze verify | 3 个服务文件 | 修正语法 |
| udev 规则 | USB 热插拔 | install/*.rules | udev | systemd | udevadm test | 规则可解析 | 修正规则 |
| 配置文件模板 | 可配置参数 | config/*.conf | bash/shell | 目录结构 | 语法检查 | 配置可解析 | 修正格式 |
| 日志和报告框架 | 持久化 | src/*.sh | bash, fsync | 配置文件 | 离线执行 | 报告可写入 | 修正路径/权限 |
| 一键安装脚本 | 部署 | install/install.sh | bash, systemctl | 全部 above | 干净环境安装 | 服务启动 | 回滚脚本 |

### Phase 2：打印驱动

SpliX `2.0.0+svn315-7` 在 armhf 真机原生编译通过。源码经 Debian 签名源索引获取，生成 `rastertoqpdl` 和 `pstoqpdl`，`file` 确认两者均为 ELF 32 位 ARM EABI5 hard-float。真实 USB 队列 `onecloud-scx4521f` 仍使用已安装的 Debian armhf 包和精确 SCX-4521F PPD。本地作业 #1 的 IPP 状态为 `completed`，`job-impressions-completed=1`。用户现场确认作业 #1 的测试页已输出。

| 任务 | 目的 | 文件 | 技术 | 前置依赖 | 测试方法 | 验收标准 | 失败处理 |
|---|---|---|---|---|---|---|---|
| SpliX 编译 | 按检测结果构建 | Debian 源码包 | GCC, make | Phase 1 | 原生编译及 `file` 检查 | 生成 ARM hard-float `rastertoqpdl` 和 `pstoqpdl` | 切换前单独评估 foo2zjs |
| PPD 配置 | CUPS 队列 | Debian SpliX 包 | PPD | 已安装包 | lpadmin | 队列创建成功 | 查找备选 PPD |
| USB 识别 | 确认设备 | src/usb-detect.sh | lsusb, udev | Phase 1 | lsusb | 04e8:3419 出现 | 重新连接 |
| CUPS 队列 | 打印队列 | src/cups-setup.sh | lpadmin | USB 识别 + PPD | lpstat | 队列存在 | 手动调试 |
| 打印测试 | 确认打印 | src/print-test.sh | lp | CUPS 队列 | 打印测试页 | 纸张输出 | 检查 SpliX 日志 |

### Phase 3：网络打印

CUPS `2.4.2-3+deb12u11` 仅监听 LAN IPv4 与回环。网页管理限局域网，要求 HTTPS 和 CUPS 管理员登录。Avahi `0.8-10+deb12u1` 限于 `eth0` 和 IPv4。已验证局域网 IPP、DNS-SD 和 `_universal`。Windows 客户端独立收到 mDNS PTR，使用原生 curl 查询 IPP 并提交 #2。WSL Ubuntu 经局域网查询 IPP 并提交 #3。两个作业的 IPP 状态均为 `completed`，`job-impressions-completed=1`。Windows 系统添加队列失败，错误为 `0x80070005`。用户现场确认作业 #2 和 #3 各输出一页。Android 和 iOS/macOS 客户端仍为 `NOT_TESTED`。

| 任务 | 目的 | 文件 | 技术 | 前置依赖 | 测试方法 | 验收标准 | 失败处理 |
|---|---|---|---|---|---|---|---|
| Avahi 安装 | mDNS 发现 | config/avahi/ | avahi-daemon | Phase 2 | systemctl status | 服务运行 | 检查配置 |
| AirPrint 声明 | iOS/macOS 服务发现 | CUPS 经 Avahi 发布 DNS-SD | mDNS | CUPS 共享队列 | 查询 `_universal` | 服务已发布 | 检查配置 |
| IPP 确认 | 网络打印 | config/cups/ | IPP | CUPS 运行 | ipptool | 打印可执行 | 修正 CUPS 配置 |
| 客户端验证 | 多平台 | src/network/client-acceptance.sh | 独立客户端 | Phase 2–3 | 客户端连接及目击出纸 | 分别记录结果 | 记录失败平台 |

**客户端验收标准**：
- Windows：用显式 IPP URI 添加系统队列并目击出纸，直连 IPP 作业单独记录。
- Android（Mopria）：通过 mDNS 发现打印机并成功打印
- iOS/macOS（AirPrint）：通过 mDNS 发现打印机并成功打印
- Linux：通过 IPP 直接连接打印机并成功打印

### Phase 4：扫描驱动

2026-12-07 在玩客云安装 Bookworm SANE 1.2.1-2。USB 探测识别 `04e8:3419`，USB 复位后 `xerox_mfp` 可以枚举。设备提供 `Flatbed`、`ADF` 和 `Auto`。Bookworm 后端的平板采集在 `RESERVE_UNIT` 超时。另用 Debian `sane-backends` 源码修订 `1.3.1-3` 隔离构建，取得通过校验的 852 × 1156 灰度 PNG。现场放入两张测试纸后，同一套运行环境明确选择 `ADF` 并限制采集两页，生成两张通过校验的 1284 × 2075 灰度 PNG。

| 任务 | 目的 | 文件 | 技术 | 前置依赖 | 测试方法 | 验收标准 | 失败处理 |
|---|---|---|---|---|---|---|---|
| SANE 安装 | 扫描框架 | config/sane/ | apt install | Phase 1 | scanimage -L | 后端加载 | 检查依赖 |
| xerox_mfp 研究 | 后端配置 | src/sane-research.md | SANE docs | SANE 安装 | 文档查阅 | 配置方法明确 | 记录发现 |
| USB 扫描探测 | 确认扫描 | src/scan-detect.sh | sane-find-scanner | USB 识别 | sane-find-scanner | 扫描仪出现 | 检查 USB |
| SANE 枚举 | 设备枚举 | src/scan-detect.sh | scanimage -L | SANE 安装 | scanimage -L | 设备列表非空 | 检查后端配置 |
| 实际扫描 | 平板扫描 | src/scan-flat.sh | scanimage | SANE 枚举 | scanimage | 图像文件生成 | 检查后端日志 |
| ADF 扫描 | 自动进纸 | src/scan-adf.sh | scanadf 或等效 | 实际扫描 | scanadf | 多页文件生成 | 检查 ADF 状态 |

### Phase 5：网络扫描

AirSane v0.4.16 在 armhf 上构建通过。已部署服务发布 `_uscan._tcp`。使用隔离 SANE 构建后，Windows 局域网客户端通过 eSCL 取得并验证平板 PNG，软件重启后复测通过。saned 在隔离回环环境可枚举。见[扫描证据](drivers/airsane.md)。

| 任务 | 目的 | 文件 | 技术 | 前置依赖 | 测试方法 | 验收标准 | 失败处理 |
|---|---|---|---|---|---|---|---|
| AirSane 研究 | eSCL 方案 | src/airsane-research.md | AirSane docs | Phase 4 | 编译测试 | 服务启动 | 尝试 saned |
| AirSane 编译 | 按检测到的目标构建 | src/airsane/ | GCC, make | Phase 4 | 编译成功 | 产出可执行文件 | 检查依赖 |
| mDNS 声明 | 扫描发现 | config/avahi/ | mDNS | AirSane 运行 | dns-sd 查询 | 服务可发现 | 修正配置 |
| saned 备选 | 网络扫描 | config/saned/ | saned | Phase 4 | scanimage -T | 远程扫描 | 记录限制 |
| 多页 PDF | ADF 导出 | src/pdf-merge.sh | pdfunite/ImageMagick | ADF 扫描 | 合并测试 | PDF 文件生成 | 检查格式 |

### Phase 6：真机自动化验收

已在真机验证开机自启、无人值守 USB 检测和跨启动保留完整报告。通过隔离网络命名空间和注入半写报告验证断网检测及中断恢复，上一份完整报告字节保持不变。

- 将玩客云带到 SCX-4521F 旁边
- 只需插入电源、USB 和网线
- 设备自动启动、检测并保存报告
- 用户带回玩客云后读取报告
- 所有检测项按 acceptance-checklist.md 验收

### Phase 7：正式交付

候选版本的生命周期检查使用隔离安装根。[变更日志](../CHANGELOG.md)记录发布对应的源码版本，验收清单跟踪待完成的真机和客户端检查。新发布应记录准确的 tag 和提交、验证记录，以及是否发布了制品和签名。保持既有 tag 不变。

| 任务 | 目的 | 文件 | 技术 | 前置依赖 | 测试方法 | 验收标准 | 失败处理 |
|---|---|---|---|---|---|---|---|
| 一键安装 | 用户部署 | install/install.sh | bash, systemctl | Phase 6 | 干净环境安装 | 全部服务运行 | 回滚 |
| 一键卸载 | 安全移除 | install/uninstall.sh | bash, systemctl | Phase 6 | 干净环境卸载 | 无残留 | 手动清理 |
| 开机自启 | 无需干预 | install/*.service | systemd | Phase 6 | systemctl is-enabled | enabled | 检查依赖 |
| 完整诊断 | 故障定位 | src/diagnose.sh | bash, systemctl | Phase 1 | 离线执行 | 报告生成 | 检查路径 |
| 中文文档 | 用户手册 | README.zh-CN.md | Markdown | Phase 7 | 链接检查 | 无死链 | 修正链接 |
| 版本管理 | 可追溯 | CHANGELOG.md | Git | Phase 7 | git log | 提交可查 | 记录 |

## K. 每阶段验收标准

### Phase 0（COMPLETED）

- **主机硬件调查：COMPLETED**
- **打印机 USB 识别：COMPLETED**（`04e8:3419`，SCX-4x21 Series）

- [x] CPU 架构确认（armhf）
- [x] 内存确认（981 MiB）
- [x] 存储确认（6.9 GB eMMC）
- [x] USB 控制器确认（2× dwc2）
- [x] Armbian 版本确认（25.11.0-trunk bookworm）
- [x] 内核版本确认（6.12.43-current-meson）
- [x] 网络接口确认（eth0 UP）
- [x] USB 打印机识别（`04e8:3419`，SCX-4x21 Series）

### Phase 1

- [x] 真机部署及构建环境记录
- [x] systemd 校验及 diagnose、printer unit 启动
- [x] 已部署配置及报告读写
- [x] 实际打印机匹配 udev `SYSTEMD_WANTS`
- [x] 断电重启后服务自动启动，局域网打印服务可用
- [ ] 物理 USB 拔插

### Phase 2

- [x] USB 确认 `04e8:3419`
- [x] armhf 原生编译 SpliX
- [x] 配置精确 PPD 和真实 USB CUPS 队列
- [x] 本地 #1 的 IPP 状态为 `completed`
- [x] 用户现场确认本地测试页已输出

### Phase 3

- [x] Avahi、局域网 IPP、DNS-SD 和 `_universal` 已验证
- [x] Windows 收到 mDNS PTR，用户现场确认直连 IPP 作业 #2 已出纸
- [x] WSL Ubuntu 经局域网查询 IPP，用户现场确认直连 IPP 作业 #3 已出纸
- [ ] Windows 系统添加队列（`0x80070005`）及物理出纸
- [ ] Android Mopria 和 iOS/macOS AirPrint 发现及物理出纸
- [ ] 原生 Linux CUPS 队列添加及物理出纸

### Phase 4

- [x] 安装 SANE 并验证底层 USB 扫描仪探测
- [x] USB 复位后验证 SANE 枚举及来源选项
- [x] 使用隔离 SANE 源码构建验证平板 PNG 输出
- [x] 本地 ADF 扫描两张测试纸，两份图像均通过校验

### Phase 5

- [x] AirSane 在玩客云编译并运行
- [x] `_uscan._tcp` 发布和直连 eSCL 能力查询已验证
- [x] 已在隔离网络验证 saned 枚举
- [x] 已将两张 ADF 扫描页合并为 PDF，验证页数和图像顺序
- [x] 直连 eSCL 输出有效平板 PNG
- [ ] AirScan/Mopria Scan 原生客户端及网络 ADF 采集

### Phase 6

- [x] 开机自启、USB 检测和跨启动保留报告
- [x] 已验证报告中断恢复及隔离断网时的 USB 检测
- [ ] 实际拔网线启动和写入过程中物理断电

### Phase 7

- [x] 隔离环境安装、卸载、备份和恢复回归测试
- [x] 已检查真机诊断与开机启用状态
- [x] 双语文档和变更日志
- [ ] 网络 ADF 及其余原生客户端验收

## L. 主要技术风险

| 风险 | 严重程度 | 缓解措施 |
|---|---|---|
| SpliX 上游似已不活跃 | 中 | 记录版本，保留 fork 选项；foo2zjs 已调研但兼容性尚未验证 |
| SCX-4521F 的 PPD 与检测到的目标/工具链不兼容 | 高 | Phase 2 编译测试；切换驱动前验证协议兼容及实际出纸 |
| SCX-4521F 冷启动扫描稳定性及网络 ADF 尚待验收 | 高 | Phase 4 调查；备选 Samsung 历史驱动 |
| AirSane 原生客户端兼容性和冷启动待验收 | 中 | Phase 5 编译测试；备选 saned |
| 内存不足以运行 CUPS + SANE | 中 | 限制并发、关闭不必要模块、监控内存 |
| 存储空间不足 | 低 | 5.5 GB 可用，足够；监控磁盘 |
| USB 设备延迟或不可靠 | 中 | udev 热插拔 + 180 秒等待 + 有限重试 |
| 断电导致报告不完整 | 中 | 原子写入 + 断电后标 INCOMPLETE |

## M. 需要用户提供的硬件信息

以下信息已通过 Phase 0 真机检测确认，无需用户提供：

- CPU 架构：armhf / ARMv7
- 内存：981 MiB
- 存储：6.9 GB eMMC，5.5 GB available
- USB 控制器：2× dwc2
- Armbian 版本：25.11.0-trunk bookworm
- 内核版本：6.12.43-current-meson
- 网络接口：eth0

以下信息仍需用户提供或真机验证：

- SCX-4521F 的网络 ADF 采集与扫描服务断电后恢复

## N. 预估开发复杂度和依赖

| Phase | 复杂度 | 主要依赖 |
|---|---|---|
| Phase 0 | 低（COMPLETED） | 无 |
| Phase 1 | 中 | systemd, bash |
| Phase 2 | 高 | SpliX (GPL-2.0), CUPS, GCC |
| Phase 3 | 中 | Avahi, CUPS |
| Phase 4 | 高 | SANE, SANE backends, GCC |
| Phase 5 | 中-高 | AirSane (GPL-3.0), Avahi, SANE |
| Phase 6 | 低 | Phase 1-5 产物 |
| Phase 7 | 中 | 全部 |

剩余验收包括原生客户端兼容性、网络 ADF 采集及扫描服务断电后恢复。

## O. 最终交付物

1. 完整开源项目仓库（GitHub 公开）
2. 可复现构建的安装脚本
3. 一键安装和一键卸载
4. 开机自动启动的打印和扫描服务
5. 局域网网络打印（Windows/Android/iOS/macOS/Linux）
6. 局域网网络扫描（AirSane/saned）
7. ADF 多页扫描和 PDF 合并
8. 无人值守诊断报告系统
9. 完整中文和英文文档
10. 风险登记和验收清单
11. 第三方许可证声明
12. 版本管理（Git）

---

## 附注：事实边界

本文档严格区分以下三类信息：

### 已证实事实（Phase 0 真机检测确认）

- CPU 架构：armhf / ARMv7（32 位）
- CPU 型号：双核 Cortex-A5
- 内存：981 MiB
- 存储：6.9 GB eMMC，5.5 GB available
- USB 控制器：2× dwc2
- Armbian：25.11.0-trunk bookworm
- 内核：6.12.43-current-meson
- 设备：Xunlei OneCloud
- 打印机 USB：`04e8:3419`（SCX-4x21 Series）

### 推测信息（基于文档或社区讨论，未经真机验证）

- SANE xerox_mfp 可能支持 SCX-4521F（需真机测试）

### 待真机验证事项

- Windows 系统队列及原生 Linux CUPS 队列添加和打印
- 网络 ADF 采集及扫描服务断电后恢复
- AirSane 网络扫描
- 多平台客户端打印兼容性
- 网络 ADF 作业的多页 PDF 导出
- 断电重启后服务恢复
- 报告持久化和断电保护
