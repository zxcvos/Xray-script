中文 | [English](/.github/README.en.md)

# Xray 管理脚本 :sparkles:

* 一个纯 Shell 编写的 Xray 管理脚本
* 可选配置:
  * mKCP (VLESS Encryption + FinalMask)
  * Vision (VLESS-Vision-REALITY)
  * XHTTP (VLESS-XHTTP-REALITY)
  * trojan (Trojan-XHTTP-REALITY)
  * Fallback (包含 VLESS-Vision-REALITY、VLESS-XHTTP-REALITY)
  * SNI (包含 Vision_REALITY、XHTTP_REALITY、XHTTP_TLS)
* SNI 配置由 Nginx 实现 SNI 分流，适合过 CDN、上下行分离、多网站共存等需求
* SNI 分享链接实现了上下行分离(上行 xhttp+TLS+CDN | 下行 xhttp+Reality、上行 xhttp+Reality | 下行 xhttp+TLS+CDN)
* SNI 配置支持管理自定义域名与反代应用，每个站点拥有独立证书、独立站点配置、独立 stream 映射与 UDS
* 规则配置与自填:
  * 禁止 bittorrent 流量(可选)
  * 禁止回国 ip 流量(可选)
  * 屏蔽广告(可选)
  * 添加自定义 WARP Proxy 分流
  * 添加自定义屏蔽分流
* 开关 Cloudflare WARP Proxy( :whale: Docker 部署)
* 开关 geodata 自动更新功能
* xray 端口默认与自填:
  * VLESS-mKCP: 随机生成
  * ALL-REALITY: 443
* UUID 默认与自填:
  * 随机生成
  * 自定义输入标准 UUID
  * 非标准 UUID 映射转化为 UUID
* kcp(seed) 和 trojan(password) 默认与自填:
  * 随机生成(格式: cw-GEMDYgwIV3_g#)
  * 自定义输入
* target 默认与自填:
  * 随机在 serverNames.json 中获取
  * 实现自填 target 的 TLSv1.3 与 H2 验证
  * 实现自填 target 的 serverNames 自动获取
* shortId 默认与自填:
  * 随机生成(默认两个 shortId 例如: 01234567, 0123456789abcdef)
  * 实现自填 shortId
  * 实现输入值为 0 到 8, 则自动生成对 0-16 长度的 shortId
  * 支持逗号分隔的多个值
* path 默认与自填:
  * 随机生成(格式: /8ugSUeNJ.9OEnTErb.dVZMUAFu)
  * 自定义输入(格式: /8ugSUeNJ, 加不加 `/` 都可以)

## mKCP 兼容性

新建 mKCP 节点需要 Xray-core **v26.6.1 或更新版**。脚本为节点生成 ML-KEM-768 的 VLESS Encryption 配对参数，并将 seed 写入 FinalMask 的 `mkcp-legacy`。分享链接使用 `encryption` 和 `fm`；客户端核心和链接导入器都要支持这两个参数。若导入后缺少参数，请更新客户端，或按脚本显示的 `encryption` 和 `finalmask` 手动配置。请在防火墙放行节点的 **UDP** 端口（默认随机生成）。

脚本升级不会自动改写已有 mKCP 节点或其旧式 `seed` 链接，但升级核心仍可能影响旧配置的连通性。要迁移，请先备份两份配置，在配置菜单重新选择 mKCP，并让客户端重新导入新链接；旧链接不能连接新节点。

## 问题

1. 如果安装成功，但无法使用，请检查服务器是否开启对应端口，可通过 `https://tcp.ping.pe/ip:port` 验证服务器端口是否开放。
2. 使用 SNI 配置前，请确保 VPS 的 HTTP(80) 与 HTTPS(443) 端口开放。
3. 使用 SNI 配置前，请不要开启 CDN 保护，不然无法正常申请 SSL 证书。
4. 上下行分离详情请看 [XHTTP: Beyond REALITY][XHTTP] 与 [xhttp 五合一配置][xhttp 五合一配置] 了解。
5. 使用 SNI 获取证书时遇到 【Could not get nonce, let's try again】 请查看 [ZeroSSL 状态页](https://status.zerossl.com/)，大概率是 ZeroSSL 的【Free ACME Service】处于 【Service disruption】或【Service outage】状态。
6. 启用 SNI：选择「管理配置 → 更新配置 → SNI分流复合配置」。首次安装也可选择「完整安装 → 自定义配置」，选定 Xray 版本后再选择 SNI。「SNI 配置管理」只用于管理已有的 SNI 部署。

### WARP SOCKS 出站兼容性

脚本优先使用当前 Xray-core 支持的扁平 SOCKS 出站（`settings.address` / `settings.port`），旧核心则继续使用 `settings.servers`。脚本会在通过菜单启动、重启或升级核心时校验并转换已有的标准 WARP 出站，保留容器地址、端口和分流规则，无需重置 WARP 容器。此转换不改写自定义 SOCKS 设置；如果新核心不再接受旧格式（[Xray-core #7505](https://github.com/XTLS/Xray-core/pull/7505)），请先手动迁移这些设置。

### 可选：SNI 独立 VLESS 加密入口

在已运行的 SNI 部署上，选择「管理配置 → SNI 配置管理 → 启用独立 SNI 加密入口（ML-KEM-768）」（[#39](https://github.com/zxcvos/Xray-script/issues/39)）。该入口默认关闭，使用现有 CDN 域名、443 端口和证书，仅新增独立的 UUID、VLESS 加密密钥和 XHTTP 路径。原有 Vision、Fallback、CDN 和上下行分离节点不变。

在分享菜单获取 `SNI-ML-KEM-768-XHTTP` 新链接。客户端须支持 XHTTP、VLESS ML-KEM-768 Encryption，并在导入时保留 `encryption` 参数；旧客户端继续使用原节点。服务端需要 Xray-core v25.9.5 或更新版本（支持 `xray vlessenc`）。若经过 CDN，CDN 必须支持该路径的 XHTTP 流量，且不能缓存该路径。

启用或关闭时会校验配置，重启正在运行的 Xray 并重载 Nginx；Xray 的现有连接会短暂中断。站点若不保留脚本生成的 CDN `server` 开头，脚本会拒绝插入，不会覆盖自定义配置。可通过原菜单更换 CDN 域名；如果要重置或切换配置、卸载服务，或降级到不支持的核心版本，请先关闭加密入口。关闭后再启用会生成新的凭据和链接。

#### 手动验证 #39

建议在已有 SNI 部署的测试 VPS 上验证。把包含此功能的脚本放到测试机，在脚本目录以 root 运行 `bash core/main.sh`，避免启动旧版快捷命令。先让测试 CDN 域名仅做 DNS 解析、直连源站，确认 TLS 证书受客户端信任，且原有 SNI CDN 节点可用。

1. 在「管理配置 → SNI 配置管理」选择 `10` 启用，再从主菜单 `7`「分享链接与二维码」导入 `SNI-ML-KEM-768-XHTTP`。确认客户端保留了 `encryption`（不是 `none`），并使用 XHTTP、TLS 和链接中的 CDN 域名。
2. 只选中新节点，关闭客户端的自动切换和直连回退。如果客户端提供本地 SOCKS 端口（下面以 `10808` 为例），在客户端机器上运行：

   ```bash
   curl --noproxy '' --proxy socks5h://127.0.0.1:10808 --fail --max-time 15 https://example.com/
   ```

   能收到页面才算连接通过，不能只看客户端的延迟探测。切回原有 CDN 节点，用同一命令确认它仍然可用。也可复制新节点，仅把 `encryption` 改成 `none` 并重新连接；该副本应无法通过请求。
3. 如果实际使用 CDN 代理，直连通过后再开启代理，用新节点重复测试。若只有代理模式失败，先检查该路径的 XHTTP 转发、缓存规则和 CDN 到源站的 TLS 设置。
4. 在 SNI 配置管理中选择 `11` 关闭。从分享菜单确认新链接不再出现，并分别用新连接确认已保存的加密节点失效、原有 CDN 节点仍可用。

分享链接含连接凭据，不要贴到公开 Issue 或日志里。

### 升级旧版 SNI 的 Nginx 配置

更新脚本后，安装脚本会在进入菜单前检查 `/usr/local/nginx/conf/` 中的旧模板（[#45](https://github.com/zxcvos/Xray-script/issues/45)）。只迁移与历史发布版本逐字节一致的文件：`conf.d/redirect.conf` 和 `conf.d/restrict.conf` 成组检查，修复 HTTP-01 验证路径；`web/cloudreve.conf` 单独迁移，修复 HTTP/3 反代到 Cloudreve 时的 Host。

- 不覆盖自定义配置或符号链接。如果 HTTP 模板中任一文件被修改、缺失或是符号链接，整组跳过。收到提示时，请手动对照新版模板检查。
- 备份并替换模板后先运行 `nginx -t`，通过后才重载正在运行的 Nginx。若校验或重载失败，脚本会回滚；无法完整恢复时会提示备份目录。迁移不会启动已停止的 Nginx、签发或续签证书，也不会迁移 Cloudreve 数据库。

如需手动重试，在脚本目录以 root 执行：

```bash
bash core/handler.sh --migrate-nginx-templates
```

### 排查 SNI 证书续签

ZeroSSL 是默认 CA，签发保留 OCSP Must-Staple，Nginx 启用 OCSP 装订。ZeroSSL 订单失败时，脚本不会自动切换 CA。Let's Encrypt 已停止提供 OCSP 响应，只在手动选择时使用。若旧版本已将 CA 切换到 Let's Encrypt，新版本不会擅自更改；需要 OCSP 装订时，请在 SNI 配置管理中手动切回 ZeroSSL。

在源站的脚本目录运行 `bash service/ssl.sh --check-http01 --domain=example.com`。它会在 ACME webroot 暂存一个验证文件，检查各 A/AAAA 地址的 HTTP 80 是否直接返回 `200` 和正确内容，退出时清理文件，不提交 CA 订单。

- 探测失败：检查 DNS（包括 AAAA）、80 端口，以及 Nginx 的 `/.well-known/acme-challenge/` 是否被重定向或拦截。源站自身的连通性可能与 CA 不同。
- 探测通过：只能确认从本机能读到验证文件，不代表 CA 已完成续签。若 acme.sh 显示订单仍在处理且 `Retry-After` 超限，应先查看 CA 状态或等候，不要反复强制续签。

## 更新日志

1. v2025.11.19 版本解决【开启 WARP 时没有设置日志限制，导致容器日志会一直叠加，最终占满硬盘空间】问题。
   1. 已启动 WARP 分流的用户可以在【管理配置】->【分流管理】中选择【重置 WARP Proxy】选项，该选项实现清空容器日志与重置 WARP Proxy。
   2. 已添加日志限制，如需使用 WARP 功能直接启用即可。
2. v2026.03.01 版本添加切换 CA 厂商功能，切换 CA 厂商时，脚本会对现有域名证书执行强制重签（`domain`、`cdn` 与 `custom_sites[].domain`），全部成功后才写入新 CA；若中途失败会自动回滚到原 CA，并恢复对应配置，避免影响后续 acme 自动续期任务。
   1. 强制重签会绕过「域名未变化」检查（acme.sh 的 `Domains not changed` 提示场景）。
   2. 请留意 CA 侧签发频率限制（例如 Let's Encrypt 的速率限制）。
3. v2026.03.17 版本添加 SNI 自定义域名与反代应用管理功能，用于在不影响现有 `Reality(domain)` 与 `CDN(cdn)` 站点的前提下，额外挂载多个 HTTPS 反代站点。
   1. 菜单路径：`管理配置 -> SNI 配置管理 -> 管理自定义域名与反代应用`
   2. 支持列表 / 新增 / 编辑 / 删除，自定义站点拥有独立证书、独立 `sites-available/<domain>.conf`、独立 stream 映射与 UDS。
   3. `stream.conf` 会按 `domain`、`cdn`、`custom_sites` 全量重建；UDS 名称规则为 `SHA-256(域名)` 前 `12` 位 + 端口号。
   4. 反代目标支持仅输入端口或完整 `http(s)://host:port` 地址；仅输入端口时自动规范化为 `http://127.0.0.1:<port>`；不接受带 `path`、`query`、`fragment` 的地址。
   5. 编辑时仅修改上游地址不会重复签发证书；修改域名时会先申请新证书，再切换配置，失败自动回滚；删除时会同时清理站点配置、软链、续签记录与证书目录。
   6. 自定义域名不能与 `domain`、`cdn` 或其他自定义站点域名重复；切换 CA 厂商与“强制续签所有证书”都会覆盖自定义站点域名。
   7. 自定义站点为“纯反代站点”，不包含 Xray 的 `xhttp/grpc` 路径，也不接入 Cloudreve 管理逻辑；代理层不会额外注入 `Content-Security-Policy`，由上游应用自行控制 CSP。
4. v2026.11.30 修复安装或更新 Xray 时出现的 `@: unknown option -- -`（#66、#68）。已有安装升级时保留现有的 Xray systemd 服务配置；SNI 新装适配上游安装器的默认非 root 账户。
   1. 已安装的用户请重新运行 Xray-script，按提示更新脚本后，再重试安装或更新 Xray，无需卸载现有部署。
5. v2026.11.30.1 修复 GeoData 更新、ARM64 上的 WARP 镜像构建和 REALITY 目标端口检测，并改进 SNI 与 Cloudreve v4 配置管理。已有用户重新运行脚本，按提示更新即可，无需重装。
   1. GeoData 下载或校验失败时保留现有文件；若替换后 Xray 重启失败，脚本会恢复旧文件并尝试恢复服务（#55）。
   2. WARP 镜像现在按目标架构选择软件包，修复 ARM64 构建失败（#42）。
   3. REALITY 目标可填 `example.com:8443`，TCP 和 TLS 检查会使用指定端口。只填域名时仍默认使用 `443`；Xray 的监听端口单独设置（#61）。
   4. 未启用 SNI 时，误选「SNI 配置管理」会提示启用入口并返回菜单，不会改动配置（#43）。配置 SNI 时，REALITY 和 CDN 域名必须不同（#48）。
   5. Cloudreve v4 的常规和 Watchtower 部署模板均固定使用 `postgres:17`。已有部署若使用 `latest`，请先确认数据库当前主版本，再将镜像固定为该版本；跨主版本需先备份并单独迁移（#45）。
6. v2026.12.01 在 SNI 证书签发失败后恢复 Nginx 配置及运行状态，并修复公网 IPv6 探测失败时可能误放行域名的问题（#48）。升级时迁移未修改的旧版 Nginx 模板，修复 HTTP-01 路由和 Cloudreve 的 HTTP/3 回源 Host，并提供 ZeroSSL 续签诊断（#45）。已有用户重新运行脚本，按提示更新即可，无需重装。
7. v2026.12.01.1 修复新版 Xray-core 的 mKCP 客户端兼容性，适配新版 WARP SOCKS 出站格式，并新增默认关闭的 SNI 独立 VLESS 加密入口（#39）。已有用户重新运行脚本，按提示更新即可，无需重装。

## 分享链接

基于[VMessAEAD / VLESS 分享链接标准提案](https://github.com/XTLS/Xray-core/discussions/716)与[v2rayN](https://github.com/2dust/v2rayN)实现，如果其他客户端无法正常使用，请自行根据分享链接进行修改。

SNI 配置中，CDN 的分享链接 Alpn 默认为 H2，如有 H3 需求，请自行在客户端修改。

## 如何使用

* 获取

  ```sh
  wget --no-check-certificate -O ${HOME}/Xray-script.sh https://raw.githubusercontent.com/zxcvos/Xray-script/main/install.sh
  ```

* 使用
  * 启动界面

    ```sh
    bash ${HOME}/Xray-script.sh
    ```

  * 快速安装 Vision

    ```sh
    bash ${HOME}/Xray-script.sh --vision
    ```

  * 快速安装 XHTTP

    ```sh
    bash ${HOME}/Xray-script.sh --xhttp
    ```

  * 快速安装 Fallback

    ```sh
    bash ${HOME}/Xray-script.sh --fallback
    ```

* 快速启动(界面)

  ```sh
  wget --no-check-certificate -O ${HOME}/Xray-script.sh https://raw.githubusercontent.com/zxcvos/Xray-script/main/install.sh && bash ${HOME}/Xray-script.sh
  ```

## 脚本界面

```sh
 __   __  _    _   _______   _______   _____  
 \ \ / / | |  | | |__   __| |__   __| |  __ \ 
  \ V /  | |__| |    | |       | |    | |__) |
   > <   |  __  |    | |       | |    |  ___/ 
  / . \  | |  | |    | |       | |    | |     
 /_/ \_\ |_|  |_|    |_|       |_|    |_|     

Copyright (C) zxcvos | https://github.com/zxcvos/Xray-script

-------------------------------------------
Xray       : v25.7.26
CONFIG     : VLESS-Vision-REALITY
WARP Proxy : 已启动
-------------------------------------------

--------------- Xray-script ---------------
 Version      : v2025-07-25
 Description  : Xray 管理脚本
----------------- 装载管理 ----------------
1. 完整安装
2. 仅安装/更新
3. 卸载
----------------- 操作管理 ----------------
4. 启动
5. 停止
6. 重启
----------------- 配置管理 ----------------
7. 分享链接与二维码
8. 信息统计
9. 管理配置
-------------------------------------------
0. 退出
```

## 已测试系统

| Platform | Version    |
| -------- | ---------- |
| Debian   | 10, 11, 12 |
| Ubuntu   | 20, 22, 24 |
| CentOS   | 7, 8, 9    |
| Rocky    | 8, 9       |

以上发行版均通过 Vultr 测试安装。

其他 Debian 基系统与 Red Hat 基系统可能能用，但未测试过，可能存在问题。

## 安装时长说明

SNI 配置适合安装一次后长期使用，不适合反复重置系统安装，这会消耗您的大量时间。如果需要更换配置和域名等，在管理界面都有相应的选项。

更换为非 SNI 配置后，Nginx 将停止服务，但会继续保留在本机，再启用 SNI 配置时不会进行重新安装。

### 安装时长参考

安装流程：

更新系统管理包->安装依赖->[安装Docker]->[安装Cloudreve]->[安装Cloudflare-warp]->安装Xray->安装Nginx->申请证书->配置文件

**这是一台单核1G的服务器的平均安装时长，仅供参考：**

| 项目                | 时长      |
| ------------------- | --------- |
| 更新系统管理包      | 0-10分钟  |
| 安装依赖            | 0-5分钟   |
| 安装Docker          | 1-2分钟   |
| 安装Cloudreve       | 3-5分钟   |
| 安装Cloudflare-warp | 3-5分钟   |
| 安装Xray            | <半分钟   |
| 安装Nginx           | 13-15分钟 |
| 申请证书            | 1-2分钟   |
| 配置文件            | <半分钟  |

### 为什么 SNI 配置安装时间那么长？

脚本的 Nginx 是采用源码编译的形式进行管理安装。

编译相比直接安装二进制文件的优点有：

1. 运行效率高 (编译时采用了-O3优化)
2. 软件版本新

缺点就是编译耗时长。

## 安装位置

**Xray-script:** `/usr/local/xray-script`

**Nginx:** `/usr/local/nginx`

**Cloudreve:** `$HOME/.xray-script/docker/cloudreve`

Cloudreve v4 新装使用 `postgres:17`，与 [Cloudreve 官方 Compose 文件](https://github.com/cloudreve/docker-compose/blob/main/docker-compose.yml) 一致。已有安装如果仍使用 `postgres:latest`，请先备份数据库，然后在实际部署的 Compose 文件中固定与现有数据匹配的 PostgreSQL 主版本（只有现有数据库为 17 时才改成 `postgres:17`）。脚本更新不会自动修改已有 Compose 文件或迁移数据库。

**Cloudflare-warp:** `$HOME/.xray-script/docker/warp`

**Xray:** 见 **[Xray-install](https://github.com/XTLS/Xray-install)**

## 依赖列表

使用 SNI 配置时，脚本可能自动安装以下依赖：
| 用途                            | Debian基系统                         | Red Hat基系统       |
| ------------------------------- | ------------------------------------ | ------------------- |
| yumdb set(标记包手动安装)       |                                      | yum-utils           |
| dnf config-manager              |                                      | dnf-plugins-core    |
| IP 获取                         | iproute2                             | iproute             |
| DNS 解析                        | dnsutils                             | bind-utils          |
| wget                            | wget                                 | wget                |
| curl                            | curl                                 | curl                |
| wget/curl https                 | ca-certificates                      | ca-certificates     |
| kill/pkill/ps/sysctl/free       | procps                               | procps-ng           |
| epel源                          |                                      | epel-release        |
| epel源                          |                                      | epel-next-release   |
| remi源                          |                                      | remi-release        |
| 防火墙                          | ufw                                  | firewalld           |
| **编译基础：**                  |                                      |                     |
| 下载源码文件                    | wget                                 | wget                |
| 解压tar源码文件                 | tar                                  | tar                 |
| 解压tar.gz源码文件              | gzip                                 | gzip                |
| gcc                             | gcc                                  | gcc                 |
| g++                             | g++                                  | gcc-c++             |
| make                            | make                                 | make                |
| **acme.sh依赖：**               |                                      |                     |
|                                 | curl                                 | curl                |
|                                 | openssl                              | openssl             |
|                                 | cron                                 | crontabs            |
| **编译openssl：**               |                                      |                     |
|                                 | perl-base(包含于libperl-dev)         | perl-IPC-Cmd        |
|                                 | perl-modules-5.32(包含于libperl-dev) | perl-Getopt-Long    |
|                                 | libperl5.32(包含于libperl-dev)       | perl-Data-Dumper    |
|                                 |                                      | perl-FindBin        |
| **编译Brotli：**                |                                      |                     |
|                                 | git                                  | git                 |
|                                 | libbrotli-dev                        | brotli-devel        |
| **编译Nginx：**                 |                                      |                     |
|                                 | libpcre2-dev                         | pcre2-devel         |
|                                 | zlib1g-dev                           | zlib-devel          |
| --with-http_xslt_module         | libxml2-dev                          | libxml2-devel       |
| --with-http_xslt_module         | libxslt1-dev                         | libxslt-devel       |
| --with-http_image_filter_module | libgd-dev                            | gd-devel            |
| --with-google_perftools_module  | libgoogle-perftools-dev              | gperftools-devel    |
| --with-http_geoip_module        | libgeoip-dev                         | geoip-devel         |
| --with-http_perl_module         |                                      | perl-ExtUtils-Embed |
|                                 | libperl-dev                          | perl-devel          |

## 致谢

[Xray-core][Xray-core]

[REALITY][REALITY]

[XHTTP: Beyond REALITY][XHTTP]

[integrated-examples][lxhao61/integrated-examples]

[xhttp 五合一配置][xhttp 五合一配置]

[部署 Cloudflare WARP Proxy][haoel]

[cloudflare-warp 镜像][e7h4n]

[V2Ray 路由规则文件加强版][v2ray-rules-dat]

[kirin10000/Xray-script][kirin10000/Xray-script]

[Cloudreve][cloudreve]

**此脚本仅供交流学习使用，请勿使用此脚本行违法之事。网络非法外之地，行非法之事，必将接受法律制裁。**

[Xray-core]: https://github.com/XTLS/Xray-core (THE NEXT FUTURE)
[REALITY]: https://github.com/XTLS/REALITY (THE NEXT FUTURE)
[XHTTP]: https://github.com/XTLS/Xray-core/discussions/4113 (XHTTP: Beyond REALITY)
[lxhao61/integrated-examples]: https://github.com/lxhao61/integrated-examples (以 V2Ray（v4 版） 或 Xray、Nginx 或 Caddy（v2 版）、Hysteria 等打造常用科学上网的优化配置及最优组合示例，且提供集成特定插件的 Caddy（v2 版） 文件，分享给大家食用及自己备份。)
[xhttp 五合一配置]: https://github.com/XTLS/Xray-core/discussions/4118 (xhttp 五合一配置 \( reality 直连与过 CDN 共存, 附小白可抄的配置\))
[haoel]: https://github.com/haoel/haoel.github.io#943-docker-%E4%BB%A3%E7%90%86 (使用 Docker 快速部署 Cloudflare WARP Proxy)
[e7h4n]: https://github.com/e7h4n/cloudflare-warp (cloudflare-warp 镜像)
[v2ray-rules-dat]: https://github.com/Loyalsoldier/v2ray-rules-dat (V2Ray 路由规则文件加强版)
[kirin10000/Xray-script]: https://github.com/kirin10000/Xray-script (kirin10000/Xray-script)
[cloudreve]: https://github.com/cloudreve/cloudreve (cloudreve)
