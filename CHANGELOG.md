# Changelog / 变更日志

## v0.1.0 — 2026-12-09

- First tagged release. / 首个正式版本。
- Replaced the template `SECURITY.md` with the project's actual security policy; removed four template CI workflows and added Dependabot for GitHub Actions. / 以真实安全政策替换模板 `SECURITY.md`；删除四个模板 CI 工作流，新增 Dependabot。
- Sandboxed the printer, scan and diagnose systemd units and bounded their writable paths. / 为打印、扫描、诊断三个 systemd 服务加沙箱加固并约束可写路径。
- Documented the LAN security boundary in both READMEs and corrected the saned template wording. / 双语 README 补齐局域网安全边界，修正 saned 模板文案。
- Added server-side AirPrint/Mopria verification (acceptance 3.14 DETECTED, 3.15 PASS). / 新增 AirPrint/Mopria 服务端验证（验收 3.14 DETECTED、3.15 PASS）。

## Unreleased / 未发布

- Serialize report recovery and writing, preserve local extensions during uninstall, and record AirSane and the saned socket independently. / 串行化报告恢复与写入，卸载保留本地扩展，并独立记录 AirSane 及 saned socket。
- Bound IPP and DNS-SD probes and retain their status fields on failure. / 限制 IPP 和 DNS-SD 探测时长，失败时完整输出状态。
- Publish flatbed output atomically, keep ADF batches safe for percent signs in directory names, and reject incomplete PDF writes. / 平板图像原子发布，支持 ADF 输出目录中的百分号，拒绝不完整的 PDF。

## 2026-12-07

- Confirmed SCX-4521F SANE enumeration and source options after a manual USB reset. The isolated SANE source build produced a valid flatbed PNG. / USB 复位后确认 SANE 枚举和来源，隔离源码构建完成平板图像采集。
- Built AirSane v0.4.16 on armhf and deployed DNS-SD and verified a Windows direct eSCL scan after reboot and isolated saned enumeration. / 在 armhf 部署并验证 AirSane 广播及 Windows 直连 eSCL 取图，重启后复测通过，另在隔离环境验证 saned 枚举。
- Verified local two-page ADF acquisition and PDF merge order on the OneCloud. / 在玩客云验证本地 ADF 两页采集、PDF 合并顺序。
- Hardened ADF output, PDF merging and installation, uninstallation, backup and restore. / 加固 ADF 输出、PDF 合并及安装、卸载、备份和恢复。
- Verified retained diagnostic reports across boots and exercised interrupted report recovery. / 核对跨启动保留的诊断报告并验证中断恢复。

## 2026-12-05

- Deployed CUPS/SpliX on the OneCloud. The user confirmed three pages from local USB and Windows and WSL direct IPP jobs. / 部署 CUPS/SpliX，用户确认本地 USB 和 Windows、WSL 直连 IPP 的三张测试页已输出。
- Verified print service recovery after a power cycle and enabled authenticated HTTPS web administration on the LAN. / 验证断电重启后的打印服务恢复，并启用局域网 HTTPS 登录管理。
