# ClipBridge

在自己的 Windows、Linux 和 Android 设备间共享文本剪贴板。桌面自动上传新复制内容，Ctrl + Alt + V 打开共享列表；Android 手动上传；每台设备各保留最近 10 条。

## 普通用户从这里开始

本版为 **0.2.0 局域网预发行版**。你或局域网管理员先在一台电脑启动随包附带的 LAN Server，其他设备填写它的局域网地址后自行注册。**同一账号共享，不同账号隔离。没有内置公共服务器，也不提供托管账号。**

- [下载安装包](https://github.com/chenxixianming/ClipBridge/releases/tag/v0.2.0-lan.4)：Debian 13 amd64、Windows x64、Android 通用 APK。
- **[完整安装与使用说明](docs/USER_GUIDE.md)**：局域网服务器、注册、手机安装、快捷键、防火墙、常见问题、备份及卸载。
- [版本说明](docs/RELEASE_NOTES.md) · [开发与打包](docs/BUILDING.md) · [协议与安全边界](docs/PROTOCOL.md)
- [本版验证记录与签名/文件摘要](docs/VERIFICATION.md)

本仓库及发行下载公开可访问，无需申请仓库权限。请从上面的发行页下载正式安装包，Actions 中的 Android Debug 包仅用于开发测试。

## 功能和边界

- Windows 使用原生剪贴板通知，Linux X11 使用 GTK CLIPBOARD；GNOME Wayland 需主动安装并启用附带的扩展。其他 Wayland 桌面目前仅支持手动上传。
- Android 不要求 root 或无障碍权限，打开应用后点击“上传当前剪贴板”。后台持续同步、全局快捷键和系统分享入口不在本版范围。
- 远端新记录更新列表，点击才复制到本机，不自动替换本机剪贴板或粘贴。
- 支持搜索、暂停、修改桌面快捷键、删除记录、撤销设备。连续相同内容及从列表复制的记录不重复上传。
- 每账号最多 20 台设备，每设备最近 10 条，单条文本最多 64 KiB；离线队列最近 10 条密文。图片、文件、富文本不支持。
- 内容采用客户端 AES-256-GCM 加密；密钥通过账号密码派生，保存在本机系统安全存储中。无密码找回功能。
- **局域网 HTTP 不能保护认证凭据与会话令牌**，即使正文加密也只能用于可信私人网络。需要更强传输保护时，自行部署 HTTPS。
- LAN 启动器默认 8788、独立数据目录、开放注册，不会改变其他服务的注册权限。禁止公网端口映射和隧道转发；来源检查不能代替防火墙。

![桌面布局（测试数据）](client/test/goldens/desktop.png)

## 验证范围

Go 账号/设备隔离、10 条保留、持久化、认证、SSE、LAN 来源限制由集成测试覆盖。Flutter 覆盖加解密、URL 限制、同步队列及界面操作。此前 Linux X11 和 GNOME 48 隔离环境原生测试通过；用户反馈旧 Android 测试包实际同步成功。

本次安装包的签名、版本和构建结果见 Releases 与对应 Actions。Windows 托盘/快捷键及新版三端长期运行仍需目标设备实测。Windows 安装器未做 Authenticode 签名，Android 侧载使用独立发行签名；不代表已经通过应用商店审核或独立安全审计。

## 源码结构

```text
client/             Flutter 及 Linux/Windows/Android 原生工程
server/             Go HTTP 服务与测试
platform/gnome/     GNOME 配套扩展
scripts/            启动、安装、打包、集成测试
deploy/             安装器与可选自托管模板
docs/               用户手册、开发及协议说明
```

本地 SDK、缓存、签名私钥、数据库和个人部署设置不纳入 Git。`docs/PUBLIC_HOSTING.md` 仅供开发者部署自己的独立 HTTPS 服务，不是公共服务入口。
