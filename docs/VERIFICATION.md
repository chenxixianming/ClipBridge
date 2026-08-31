# 0.2.0 局域网预发行版验证记录

验证日期：2026-09-01。以下记录包含公开发布前的验证结果；公开仓库重新构建的 Windows 安装包以本仓库 Actions 结果和 Release 的 SHA256SUMS.txt 为准。

- [三端安装包及校验文件](https://github.com/chenxixianming/ClipBridge/releases/tag/v0.2.0-lan.4)

## 验证范围

| 项目 | 结果 |
| --- | --- |
| Go 服务端 | Linux 的 8 项 race 测试通过；Windows race 测试通过，POSIX mode 检查仅在支持的平台执行 |
| Flutter | 静态分析和 11 项测试通过，包括 HTTP 单独确认和地址变更后的重新确认 |
| 真实加密同步 | 独立 LAN 模式 Go 服务与真实 Dart 客户端联调通过：2 账号、3 设备、SSE、10 条保留、重试、账号隔离与设备撤销 |
| Linux 原生 | 隔离 X11 与 GNOME 48 Wayland 下，实际复制事件、系统密钥环、暂停恢复、防循环和快捷键通过 |
| Debian 包 | 解包、文件归属和依赖解析检查通过；从包中启动 LAN Server、独立数据目录及重复进程锁检查通过，未覆盖安装到所有 Debian 环境 |
| Android APK | 发行签名验证通过；非 debuggable；禁止系统备份；包名 io.clipbridge.clipbridge，版本 0.2.0+2，最低 API 24，target API 36，compile API 37 |
| Windows 安装器 | 安装、安装后 LAN 服务健康检查、数据目录仅当前用户/SYSTEM 的 ACL 检查、卸载流程通过；未进行完整的 Windows 原生剪贴板实机回归 |
| 隐私 | 当前源码、Debian 及 Android 包检查未发现私人服务器地址；Windows 客户端在公开仓库从已清理源码重新构建 |

安卓 APK 包含 armeabi-v7a、arm64-v8a、x86_64。发行签名证书 SHA256：

```text
cd9328b7c336c203f30aa05957cfedb98b14480a9c336df79557be94a25686e3
```

Windows 安装器没有 Authenticode 签名。旧 Android Debug 包与发行包签名不同，升级方法见使用说明。此前旧手机测试包的试用成功不代表新版已完成所有手机和系统版本的实机验收。

## 安装包 SHA256

```text
f7904af5baadd6c31cd13b15c9828419ac98cc3145d4485cd8244f4830288ba8  ClipBridge-0.2.0-android.apk
7590b948582f969e1ec69e73c64f4b0a3437d35ffc40a45bddfbda529b20cd05  ClipBridge-0.2.0-debian13-amd64.deb
```

上述 Debian 和 Android 校验值对应已验证的原始发行安装包；两包对应的客户端、服务端和平台源码与本次公开快照一致。Windows 已从公开源码重新构建并通过安装检查，其校验值见发行页。发行页附带的 SHA256SUMS.txt 同时覆盖三端安装包、用户手册和版本说明。

## 分发边界

此版没有内置服务器地址，局域网启动器使用独立端口和数据目录。现有私人服务未被重启或更改注册策略。

本公开仓库从经审查的源码快照开始，不包含此前的开发历史、私人部署配置、账号数据库或签名私钥。用户需要自行部署服务器；软件不提供维护者的服务器地址。签名私钥和密码必须安全保管，不得上传。

## 公开仓库发布检查

- [三端构建与测试](https://github.com/chenxixianming/ClipBridge/actions/runs/33434003660)：服务端、Linux、Windows、Android 全部通过。
- [发行构建与上传](https://github.com/chenxixianming/ClipBridge/actions/runs/33434062259)：Windows 安装、服务健康、目录权限和卸载检查通过，三个安装包与文档、校验文件已发布。
- 公开历史以独立的初始提交开始，未导入此前仓库的提交、分支或标签。
