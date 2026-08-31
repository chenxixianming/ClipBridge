# 可选：自行部署独立 HTTPS 服务

普通用户请先阅读 [局域网版说明](USER_GUIDE.md)。本文仅描述部署者自己的服务，不包含作者的私人服务器地址或真实配置。

局域网安装包的 LAN Server 启用来源限制，**不要直接把它转发到公网**。如需跨网络使用，应独立运行 Go 服务，使用自己的数据库和凭据，并自行负责安全、备份及访问策略。

## 示例拓扑

原生客户端 → `https://clipboard.example.com` → HTTPS 反向代理 → `127.0.0.1:8787`。

`clipboard.example.com` 是文档示例，不是可用服务。只配置自己的专用子域名，不更改根域名或已有网站、邮件 DNS 记录。服务端监听回环地址，禁止把明文 8787 暴露公网。

可使用仓库 `deploy/Caddyfile.example`，或使用自己配置的持久化 Cloudflare Tunnel。代理负责 TLS，正文仍由客户端加密；TLS 终止方可以处理认证凭据、令牌和请求元数据。不要声称代理只能看到密文。

## 管理者检查

1. 创建独立服务与数据目录；不要让多个进程写同一数据库。
2. 先创建需要的账号，再设置 `CLIPBRIDGE_REGISTRATION=closed` 关闭新注册。
3. 不启用 `CLIPBRIDGE_LAN_ONLY=true` 的实例才适合配置 HTTPS 代理；这个变化只应用于你新建的自托管实例。
4. 凭据、数据库、备份和 tunnel token 不提交源码库或聊天。`scripts/install-cloudflare-tunnel.py` 为高级用户提供隐藏输入的配置流程，运行前先了解其修改的用户服务。
5. 原生客户端不支持 Cloudflare Access 网页登录或交互验证码；不要直接套用网页登录策略。
6. `/v1/*` 不缓存；检查 SSE、账号隔离、未登录请求拒绝、断线重连和真正跨网络同步。
7. 明确注册策略、资源限制、备份、更新、停机及隐私责任；本项目尚无完整公共运营管理功能。

参考官方文档：[Cloudflare Tunnel](https://developers.cloudflare.com/tunnel/) 和 [Caddy reverse proxy](https://caddyserver.com/docs/quick-starts/reverse-proxy)。控制台菜单可能变化，以当前官方文档为准。
