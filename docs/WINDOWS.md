# Windows 源码测试与 SSH 连接（高级用法）

普通用户请使用新版 EXE 安装向导并阅读 [局域网使用说明](USER_GUIDE.md)。以下保留早期源码/便携包测试流程，不需要为普通局域网连接配置 SSH。

## 安装 Windows 客户端

从本仓库 GitHub Actions 的成功构建中下载 `clipbridge-windows` ZIP，分发和安装时必须保留完整目录。安装脚本默认安装到 `D:\Application\ClipBridge`，拒绝覆盖非空目录，并校验 ZIP 的 SHA256 和解压路径。

在 PowerShell 中运行（将占位值替换为构建的真实信息）：

```powershell
.\scripts\install-windows.ps1 -Archive .\clipbridge-windows.zip -ExpectedSha256 '<Actions artifact digest，不含 sha256: 前缀>' -Commit '<构建提交 SHA>'
```

摘要应来自 GitHub Actions 的 artifact 元数据，不要只用下载文件自行算出的值作为可信来源。成功后直接运行：

```powershell
& 'D:\Application\ClipBridge\clipbridge.exe'
```

需要 Windows x64 及 Microsoft Visual C++ x64 运行库。缺少运行库时请从 Microsoft 官方来源安装。本脚本不下载运行库、不创建桌面快捷方式、不设置开机自启，也不启动同步服务器。可自行为 EXE 创建快捷方式。更新前请退出客户端，备份原目录，再安装到空目录；脚本不会自动迁移或删除文件。

## 通过 SSH 连接 Linux

前提：Linux 的 SSH 服务已开启，ClipBridge 服务在 Linux 的 `127.0.0.1:8787` 上运行，Windows 可以访问该 Linux 主机。电脑名不一定等于 SSH 登录用户名。

```powershell
.\scripts\connect-linux.ps1 -LinuxHost '<Linux IP 或主机名>' -LinuxUser '<Linux 登录用户名>'
```

- 首次连接时，在 Linux 执行 `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`，核对 Windows 提示的 ED25519 指纹，确认一致后再接受。若已有主机密钥发生变化，先查明原因，不要直接删除记录或关闭校验。
- SSH 密码只在本机终端输入，不会显示字符；脚本不保存密码。它也兼容已有的 SSH 密钥认证。
- 登录后没有新输出通常表示隧道已运行，不是卡死。窗口需保持打开，关闭窗口或按 Ctrl+C 会断开。
- 隧道只监听 Windows 的 `127.0.0.1:8787`，不对局域网公开。
- 若提示本地端口被占用，先确认是否已经有隧道或其他服务在运行，不要盲目终止进程。

在另一个 PowerShell 窗口检查：

```powershell
Invoke-RestMethod http://127.0.0.1:8787/healthz
```

健康检查应返回 `ok: true`。Windows ClipBridge 填写 `http://127.0.0.1:8787`，使用 Linux 端同一个 **ClipBridge 账号密码**，不是 SSH 账号密码。阅读并同意剪贴板同步说明后登录。两端登录后新复制文本，再按默认快捷键 `Ctrl + Alt + V` 查看共享列表。关闭客户端窗口会隐藏到托盘，完全退出请使用托盘菜单。

## 跨网络使用

当前隧道目标必须可达；局域网 IP 不能直接从外网访问。私人跨网络使用可先让两台电脑加入可信私有网络（如 Tailscale），再将 `-LinuxHost` 换成 Linux 的私有组网地址，继续使用 SSH 隧道。Linux 需保持开机联网。

也可按仓库 Docker/Caddy 模板部署独立 HTTPS 同步服务，所有客户端填写同一个 HTTPS 地址。不要直接把 8787 明文端口暴露公网；创建账号后可关闭公开注册，并妥善备份数据库。

## 本次验证范围（2026-08-31）

- 修复窄屏标题栏在 CI 默认字体下的横向溢出，保留原有测试。
- 提交 `2977f04063d427af5ecab7cf41d57d6c08ea3073` 的 Windows 静态分析、9 项测试、Release 构建和 artifact 上传成功。
- 在 Windows 本机安装完整 Release 包并确认登录界面可正常打开。
- 经用户完成 SSH 身份确认和登录后，Windows 通过隧道访问 Linux 健康端点，返回 HTTP 200 和 `{"ok":true,"version":1}`。
- 尚未完成登录后跨设备剪贴板同步、托盘及快捷键的全面实机验收。项目仍为未签名原型。

发行源码不包含个人账号配置、SSH 密钥、主机信任记录或数据库。安装包通过 Releases 分发。
