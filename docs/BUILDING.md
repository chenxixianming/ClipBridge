# 开发与打包

工具版本：Flutter 3.47.2 / Dart 3.13.2、Go 1.27.0、Android SDK 37、JDK 17 或兼容构建工具的更新版本。Flutter 依赖由 `client/pubspec.lock` 锁定。

## 测试

```bash
cd server
go test -race -v ./...
cd ../client
flutter pub get
flutter analyze
flutter test
cd ..
python3 scripts/smoke.py
```

Go 测试使用临时数据库、回环测试端口。Linux 原生测试可运行 `python3 scripts/native-smoke.py` 和 `python3 scripts/native-smoke.py --wayland`；需要独立 Xvfb、D-Bus、密钥环及嵌套 GNOME 依赖。不要拿真实剪贴板或个人数据库作测试数据。

## Debian 13 amd64

```bash
sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libsecret-1-dev libkeybinder-3.0-dev libayatana-appindicator3-dev
cd client
flutter pub get
flutter build linux --release
cd ..
mkdir -p dist
CGO_ENABLED=0 go -C server build -trimpath -ldflags='-s -w' -o ../dist/clipbridge-server-lan-linux-x64 .
python3 scripts/package-debian.py
```

打包脚本要求预先编译好程序，不下载依赖、不启用服务。当前 Debian 包明确以 Debian 13 的 glibc / libstdc++ 为最低要求，不能宣称兼容 Debian 12。若需支持更旧发行版，应在相应旧系统构建并验证，而不只是降低 control 文件里的依赖版本。

## Windows x64

在 Windows 安装 Visual Studio C++ 桌面开发、ATL、Windows SDK、Flutter、Go 和 NSIS。执行 `flutter build windows --release`，用 Go 编译 `dist/clipbridge-server-lan-windows-x64.exe`；按 release workflow 从 Visual Studio 的可再分发目录复制 x64 CRT DLL 后运行 `makensis deploy/windows-installer.nsi`。

普通检查工作流负责客户端静态分析、单元测试和 Release 构建。`.github/workflows/release.yml` 在公开仓库直接从发行标签构建 Windows 客户端，执行静态分析和测试，再测试/编译服务端、生成安装器并检查静默安装、LAN 启动、数据目录 ACL 和卸载。安装包为当前用户安装，不配置自动启动或放开公用网络防火墙。安装器未做 Authenticode 签名。

## Android 发行签名

`flutter build apk --debug` 只用于开发。发行 APK 使用维护者保管的私钥签名；**没有签名配置时 release APK 不会自动使用 debug key**。

在 `client/android/key.properties` 中配置以下字段（这个文件和密钥库必须保持私有，已被 Git 忽略）：

```properties
storeFile=/absolute/path/to/private-release.jks
storePassword=YOUR_PRIVATE_PASSWORD
keyAlias=clipbridge
keyPassword=YOUR_PRIVATE_PASSWORD
```

然后：

```bash
cd client
flutter pub get
flutter build apk --release
```

使用 Android build-tools 的 `apksigner verify --verbose --print-certs` 检查签名，使用 `aapt dump badging` 检查包名、版本与 ABI。备份私钥和密码到安全位置，丢失密钥无法为已安装用户提供同签名覆盖升级；不能把密钥作为 Actions artifact、Release asset 或 Git 文件上传。本机初始发行密钥在被忽略的 `.tools/signing/`，后续发行应继续使用同一密钥。

## 发布流程

1. 在主分支提交经过测试的源码、打包脚本和文档，不提交个人域名、凭据、数据库。
2. 在相同源码上完成 Linux / Android 本地构建。核对 Android 发行签名、Debian 内容及程序中不存在个人服务器地址。
3. 从该源码提交创建 `codex/` 前缀的发行准备分支，将两份安装包放到被忽略的 `release-input/`。只有在确认内容无敏感信息后，显式 `git add -f` 加入该发行快照；签名私钥绝不加入。
4. 在该目录生成 `SHA256SUMS.txt`，记录公开仓库对应源码提交到 `SOURCE_COMMIT.txt`。推送发行快照及 `v*-lan.*` 标签触发 release workflow。不使用私人仓库的提交、标签或构建凭据。
5. Windows 在 GitHub runner 从发行源码构建、打包并执行安装冒烟检查，发布任务校验本地包后统一上传三个安装包、说明和 SHA256 到预发行 Release。只有完整上传成功才解除草稿状态。
6. 维护者核对工作流和 Release 资产后分发。源码主分支不需要包含二进制；发行标签的源码快照包含已签名安装包用于上传和校验。Actions 普通检查产生的 debug APK 不是发行安装包。

每次修改版本需要同步 pubspec、Debian 打包脚本、NSIS、release workflow 和文档中的版本/文件名，重新构建所有平台。不要使用旧包冒充新提交构建。不要为了分发而直接公开包含个人部署历史的私有仓库；公开源码应先单独审查完整历史。
