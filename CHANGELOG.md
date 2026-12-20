# Changelog / 变更日志

## Unreleased / 未发布

- Run mobile-print protocol regression tests in CI with real IPP requests on loopback and simulated DNS-SD records; phone discovery and physical output remain untested. / 在 CI 中用真实回环 IPP 请求和模拟 DNS-SD 记录回归移动打印协议；手机发现与实际出纸仍待验收。

- Share USB detection across tools and services, including Linux sysfs links, and report probe, queue and backup failures explicitly. / 工具和服务共用 USB 探测，支持 Linux sysfs 链接，并明确报告探测、队列和备份故障。
- Validate Phase 0 status and bound log/status paths; guard AirSane reference flags and public documentation in CI. / 校验 Phase 0 状态与日志、状态路径；在 CI 中检查 AirSane 参考单元及公开文档。
- Documentation on `main` after `v0.1.0` corrects support, evidence and acceptance summaries without changing the released source. / `v0.1.0` 之后的 `main` 文档修正了支持版本、证据与验收汇总，不改变已发布的源码。

## v0.1.0 — 2026-12-09

The [first GitHub Release](https://github.com/yuanshi233/Linux-Printer-SCX-4521F/releases/tag/v0.1.0) provides GitHub-generated source archives only, with no maintainer-uploaded assets or artifact signatures. The lightweight tag points to the unsigned commit `0269ff7`. / [首个 GitHub Release](https://github.com/yuanshi233/Linux-Printer-SCX-4521F/releases/tag/v0.1.0) 仅提供 GitHub 自动生成的源码归档，没有维护者上传的制品或制品签名。轻量 tag 指向未签名提交 `0269ff7`。

- Replaced the template `SECURITY.md` with the project's actual security policy; removed four template CI workflows and added Dependabot for GitHub Actions. / 以真实安全政策替换模板 `SECURITY.md`；删除四个模板 CI 工作流，新增 Dependabot。
- Sandboxed the printer, scan and diagnose systemd units and bounded their writable paths. / 为打印、扫描、诊断三个 systemd 服务加沙箱加固并约束可写路径。
- Documented the LAN security boundary in both READMEs and corrected the saned template wording. / 双语 README 补齐局域网安全边界，修正 saned 模板文案。
- Added server-side AirPrint/Mopria verification (acceptance 3.14 DETECTED, 3.15 PASS). / 新增 AirPrint/Mopria 服务端验证（验收 3.14 DETECTED、3.15 PASS）。
- Serialize report recovery and writing, preserve local extensions during uninstall, and record AirSane and the saned socket independently. / 串行化报告恢复与写入，卸载保留本地扩展，并独立记录 AirSane 及 saned socket。
- Bound IPP and DNS-SD probes and retain their status fields on failure. / 限制 IPP 和 DNS-SD 探测时长，失败时完整输出状态。
- Publish flatbed output atomically, keep ADF batches safe for percent signs in directory names, and reject incomplete PDF writes. / 平板图像原子发布，支持 ADF 输出目录中的百分号，拒绝不完整的 PDF。

### 2026-12-07

- Confirmed SCX-4521F SANE enumeration and source options after a manual USB reset. The isolated SANE source build produced a valid flatbed PNG. / USB 复位后确认 SANE 枚举和来源，隔离源码构建完成平板图像采集。
- Built AirSane v0.4.16 on armhf and deployed DNS-SD and verified a Windows direct eSCL scan after reboot and isolated saned enumeration. / 在 armhf 部署并验证 AirSane 广播及 Windows 直连 eSCL 取图，重启后复测通过，另在隔离环境验证 saned 枚举。
- Verified local two-page ADF acquisition and PDF merge order on the OneCloud. / 在玩客云验证本地 ADF 两页采集、PDF 合并顺序。
- Hardened ADF output, PDF merging and installation, uninstallation, backup and restore. / 加固 ADF 输出、PDF 合并及安装、卸载、备份和恢复。
- Verified retained diagnostic reports across boots and exercised interrupted report recovery. / 核对跨启动保留的诊断报告并验证中断恢复。

### 2026-12-05

- Deployed CUPS/SpliX on the OneCloud. The user confirmed three pages from local USB and Windows and WSL direct IPP jobs. / 部署 CUPS/SpliX，用户确认本地 USB 和 Windows、WSL 直连 IPP 的三张测试页已输出。
- Verified print service recovery after a power cycle and enabled authenticated HTTPS web administration on the LAN. / 验证断电重启后的打印服务恢复，并启用局域网 HTTPS 登录管理。
