<!-- Translated by AI -->
[中文](/README.md) | English

# Xray Management Script :sparkles:

* A pure Shell-based Xray management script
* Optional configurations:
  * mKCP (VLESS Encryption + FinalMask)
  * Vision (VLESS-Vision-REALITY)
  * XHTTP (VLESS-XHTTP-REALITY)
  * Trojan (Trojan-XHTTP-REALITY)
  * Fallback (includes VLESS-Vision-REALITY and VLESS-XHTTP-REALITY)
  * SNI (includes Vision_REALITY, XHTTP_REALITY, XHTTP_TLS)
* SNI configuration uses Nginx to implement SNI traffic splitting, suitable for CDN routing, upstream/downstream separation, and multi-site coexistence
* SNI share links support upstream/downstream separation (upstream xhttp+TLS+CDN | downstream xhttp+Reality, upstream xhttp+Reality | downstream xhttp+TLS+CDN)
* SNI configuration supports managing custom domains and reverse proxy apps, with independent certificates, site configs, stream mappings, and UDS per site
* Rule configuration and custom input:
  * Block BitTorrent traffic (optional)
  * Block China-bound IP traffic (optional)
  * Ad blocking (optional)
  * Add custom WARP Proxy routing rules
  * Add custom blocking routing rules
* Toggle Cloudflare WARP Proxy ( :whale: Docker deployment)
* Toggle geodata auto-update
* Xray port defaults and custom input:
  * VLESS-mKCP: randomly generated
  * ALL-REALITY: 443
* UUID defaults and custom input:
  * Randomly generated
  * Custom standard UUID input
  * Non-standard UUID mapped to UUID
* kcp(seed) and trojan(password) defaults and custom input:
  * Randomly generated (example: cw-GEMDYgwIV3_g#)
  * Custom input
* target defaults and custom input:
  * Randomly selected from serverNames.json
  * TLSv1.3 and H2 validation for custom target
  * Automatic serverNames lookup for custom target
* shortId defaults and custom input:
  * Random generation (default two shortIds, e.g. 01234567, 0123456789abcdef)
  * Custom shortId input
  * If input is 0 to 8, shortIds with length 0-16 are auto-generated
  * Supports multiple values separated by commas
* path defaults and custom input:
  * Randomly generated (example: /8ugSUeNJ.9OEnTErb.dVZMUAFu)
  * Custom input (example: /8ugSUeNJ, with or without `/`)

## mKCP compatibility

New mKCP nodes require Xray-core **v26.6.1 or later**. The script generates an ML-KEM-768 VLESS Encryption pair for the node and puts the seed in the `mkcp-legacy` FinalMask. Share links use `encryption` and `fm`; verify that both the client core and its link importer support them. If an imported profile is missing these settings, update the client or configure it manually using the displayed `encryption` and `finalmask` values. Open the node's **UDP** port (random by default) in your firewall.

A script update does not automatically rewrite existing mKCP nodes or their legacy `seed` links, but upgrading the core can still affect legacy connectivity. To migrate, back up both configuration files, reselect mKCP in the configuration menu, and reimport the new link on each client. Old links cannot connect to the new node.

## FAQ

1. If installation succeeds but service is unusable, check whether the server ports are open. You can verify using `https://tcp.ping.pe/ip:port`.
2. Before using SNI configuration, ensure VPS HTTP (80) and HTTPS (443) ports are open.
3. Before using SNI configuration, do not enable CDN protection, otherwise SSL issuance may fail.
4. For upstream/downstream separation details, see [XHTTP: Beyond REALITY][XHTTP] and [xhttp 五合一配置][xhttp 五合一配置].
5. If you encounter 【Could not get nonce, let's try again】 while issuing certificates with SNI, check the [ZeroSSL status page](https://status.zerossl.com/). Most likely ZeroSSL 【Free ACME Service】 is in 【Service disruption】 or 【Service outage】.
6. To enable SNI, choose **Manage Configuration → Update Configuration → SNI Split Composite**. For a fresh setup, you can also choose **Full Installation → Custom Configuration**, pick an Xray version, and then select SNI. **SNI Configuration** is only for managing an existing SNI deployment.

### WARP SOCKS outbound compatibility

The script prefers flat SOCKS outbound settings (`settings.address` / `settings.port`) when the installed Xray-core supports them and keeps `settings.servers` for older cores. When you start, restart, or upgrade Xray from the script menu, it validates and converts the standard WARP outbound as needed, preserving the container address, port, and routing rules. There is no need to reset the WARP container. Custom SOCKS settings are not rewritten; migrate them manually if the new core no longer accepts the old format ([Xray-core #7505](https://github.com/XTLS/Xray-core/pull/7505)).

### Optional: Separate SNI VLESS encryption endpoint

On a running SNI deployment, select **Manage Configuration → SNI Configuration → Enable separate SNI encryption endpoint (ML-KEM-768)** ([#39](https://github.com/zxcvos/Xray-script/issues/39)). The endpoint is off by default. It uses the existing CDN domain, port 443, and certificate, with a separate UUID, VLESS encryption key pair, and XHTTP path. Existing Vision, Fallback, CDN, and split uplink/downlink nodes are unchanged.

Get the new `SNI-ML-KEM-768-XHTTP` link from the share menu. The client must support XHTTP and VLESS ML-KEM-768 Encryption, and preserve the `encryption` parameter on import. Older clients can continue using the original nodes. The server requires Xray-core v25.9.5 or newer with `xray vlessenc`. If using a CDN, make sure it supports XHTTP traffic on this path and does not cache it.

Enabling or disabling the endpoint validates the configuration, restarts running Xray, and reloads Nginx. Existing Xray connections are briefly interrupted. The script refuses to insert the location if a customized CDN site no longer has the expected start of the `server` block. You can still change the CDN domain from the menu. Disable the endpoint before resetting or switching profiles, uninstalling either service, or downgrading to an unsupported core. Re-enabling generates new credentials and a new link.

#### Manually verifying #39

Use a test VPS with a working SNI deployment. Copy the script version with this feature to the test VPS and run `bash core/main.sh` as root from that checkout so you do not launch an older installed copy. Start with the test CDN hostname set to DNS-only. Confirm the origin presents a trusted TLS certificate and the existing SNI CDN node works.

1. Choose `10` under **Manage Configuration → SNI Configuration** to enable the endpoint. Open `7` (**Share Link & QR Code**) from the main menu and import `SNI-ML-KEM-768-XHTTP`. Check that the client kept the `encryption` value (not `none`) and uses XHTTP, TLS, and the CDN hostname from the link.
2. Select only the new node. Turn off automatic node switching and direct fallback in the client. If the client exposes a local SOCKS port (`10808` in this example), run this on the client machine:

   ```bash
   curl --noproxy '' --proxy socks5h://127.0.0.1:10808 --fail --max-time 15 https://example.com/
   ```

   A page response, not just a latency result, confirms connectivity. Select the original CDN node and make the same request to confirm it still works. For a negative check, duplicate the new node, change only `encryption` to `none`, and reconnect. The request through that copy should fail.
3. If you use a CDN proxy, turn it on after the direct test passes and repeat the request through the new node. If only the proxied test fails, check XHTTP forwarding, cache rules for the path, and the CDN's TLS settings for the origin.
4. Choose `11` in the SNI Configuration menu to disable the endpoint. Confirm the link no longer appears in the share menu. With fresh connections, confirm the saved encrypted node no longer works and the original CDN node still does.

Share links contain credentials. Do not post them in public issues or logs.

### Upgrading an older SNI Nginx configuration

After a script update, the installer checks the templates under `/usr/local/nginx/conf/` before opening the menu ([#45](https://github.com/zxcvos/Xray-script/issues/45)). It migrates only byte-for-byte matches of the templates shipped with older versions: `conf.d/redirect.conf` and `conf.d/restrict.conf` are checked together to fix HTTP-01 routing, while `web/cloudreve.conf` is migrated independently to fix the upstream Host for HTTP/3 requests.

- Customized files and symlinks are not overwritten. If either HTTP template is customized, missing, or symlinked, both are left in place. If the script reports that it skipped the pair, compare the deployed files with the current templates manually.
- The installer backs up the templates and runs `nginx -t` before reloading a running Nginx. If validation or reload fails, it rolls back and reports the backup directory if recovery is incomplete. It does not start a stopped Nginx, issue or renew certificates, or migrate the Cloudreve database.

To retry manually, run from the script directory as root:

```bash
bash core/handler.sh --migrate-nginx-templates
```

### Troubleshooting SNI certificate renewal

ZeroSSL is the default CA. Its certificates are requested with OCSP Must-Staple, and Nginx enables OCSP stapling. A failed ZeroSSL order does not cause an automatic CA switch. Let's Encrypt no longer provides OCSP responses and is available only by explicit selection. If an older installation already switched to Let's Encrypt, the update leaves that choice intact; select ZeroSSL in SNI Configuration if you need OCSP stapling.

From the script directory on the origin server, run `bash service/ssl.sh --check-http01 --domain=example.com`. It creates a temporary file in the ACME webroot, checks each A/AAAA address for a direct HTTP `200` response on port 80 with the expected body, and removes the file on exit. It does not submit a CA order.

- If the check fails, verify DNS (including AAAA), port 80, and whether Nginx redirects or blocks `/.well-known/acme-challenge/`. Network reachability from the origin may differ from the CA's.
- A passing check only confirms that the origin can read the file. If acme.sh reports a pending order and an excessive `Retry-After` delay, check the CA's status or wait rather than forcing repeated renewals.

## Changelog

1. v2025.11.19 resolves the issue where WARP was enabled without log limits, causing container logs to keep growing and eventually fill up disk space.
   1. Users who already enabled WARP routing can select 【Reset WARP Proxy】 in 【Manage Configuration】 -> 【Routing Management】 to clear container logs and reset WARP Proxy.
   2. Log limits have been added; just enable WARP directly when needed.
2. v2026.03.01 adds CA vendor switching. When switching CA vendor, the script force re-issues certificates for existing domains (`domain`, `cdn`, and `custom_sites[].domain`). It writes the new CA only after all re-issues succeed; if any step fails, it automatically rolls back to the original CA and restores related settings, preventing acme auto-renew from breaking.
   1. Force re-issue bypasses the "Domains not changed" check (acme.sh skip scenario).
   2. Watch out for CA issuance rate limits (for example, Let's Encrypt limits).
3. v2026.03.17 adds SNI custom domain and reverse proxy app management, allowing multiple extra HTTPS reverse proxy sites without affecting the existing `Reality(domain)` and `CDN(cdn)` sites.
   1. Menu path: `Manage Configuration -> SNI Configuration -> Manage custom domains and reverse proxy apps`
   2. Supports list / add / edit / delete, with an independent certificate, `sites-available/<domain>.conf`, stream mapping, and UDS for each custom site.
   3. `stream.conf` is rebuilt from `domain`, `cdn`, and `custom_sites`; UDS names use the first `12` hex chars of `SHA-256(domain)` plus the port.
   4. Proxy targets support port-only input or full `http(s)://host:port` URLs; port-only input is normalized to `http://127.0.0.1:<port>`; URLs containing `path`, `query`, or `fragment` are rejected.
   5. Editing only the upstream target skips certificate re-issuance; changing the domain issues the new certificate first and then switches over with rollback on failure; deleting a site also removes the site config, symlink, renew record, and certificate directory.
   6. A custom site domain must not duplicate `domain`, `cdn`, or another custom site domain; CA switching and "force renew all certificates" also cover custom site domains.
   7. Custom sites are "pure reverse proxy sites". They do not include Xray `xhttp/grpc` paths and are not managed by the Cloudreve integration; the proxy layer does not inject an extra `Content-Security-Policy`, so CSP should be controlled by the upstream application.
4. v2026.11.30 fixes `@: unknown option -- -` when installing or updating Xray (#66, #68). Upgrades preserve the existing Xray systemd service configuration, and fresh SNI installations work with the upstream installer's default non-root account.
   1. If Xray-script is already installed, run it again, accept the script update, and then retry the Xray install or update. You do not need to uninstall your existing setup.
5. v2026.11.30.1 fixes GeoData updates, WARP image builds on ARM64, and REALITY target port checks. It also improves SNI and Cloudreve v4 configuration management. Run the script again and accept the update; no reinstall is needed.
   1. GeoData download or validation failures leave existing files untouched. If Xray cannot restart after the files are replaced, the script restores the old files and attempts to recover the service (#55).
   2. The WARP image now selects packages for the target architecture, fixing ARM64 builds (#42).
   3. A REALITY target such as `example.com:8443` uses the specified port for TCP and TLS checks. A bare hostname still defaults to `443`; the Xray listen port is configured separately (#61).
   4. Opening **SNI Configuration** before enabling SNI shows the setup path and returns to the menu without changing configuration (#43). SNI requires different domains for REALITY and CDN (#48).
   5. Both the standard and Watchtower templates for Cloudreve v4 pin `postgres:17`. If an existing deployment uses `latest`, check the running database's major version and pin the image to match it. Back up and migrate separately before changing major versions (#45).
6. v2026.12.01 restores Nginx configuration and service state after failed SNI certificate issuance and prevents incorrect domain validation when public IPv6 detection fails (#48). It migrates unmodified legacy Nginx templates to fix HTTP-01 routing and the upstream Host for Cloudreve over HTTP/3, and adds ZeroSSL renewal diagnostics (#45). Run the script again and accept the update; no reinstall is needed.
7. v2026.12.01.1 fixes mKCP client compatibility with newer Xray cores, adapts WARP SOCKS outbounds to the new format, and adds a separate SNI VLESS encryption endpoint that is off by default (#39). Run the script again and accept the update; no reinstall is needed.

## Share Links

Implemented based on [VMessAEAD / VLESS share link proposal](https://github.com/XTLS/Xray-core/discussions/716) and [v2rayN](https://github.com/2dust/v2rayN). If other clients do not work, adjust based on the generated share link manually.

In SNI configuration, CDN share links use H2 as default ALPN. If you need H3, modify it in your client.

## How to Use

* Download

  ```sh
  wget --no-check-certificate -O ${HOME}/Xray-script.sh https://raw.githubusercontent.com/zxcvos/Xray-script/main/install.sh
  ```

* Usage
  * Launch UI

    ```sh
    bash ${HOME}/Xray-script.sh
    ```

  * Quick install Vision

    ```sh
    bash ${HOME}/Xray-script.sh --vision
    ```

  * Quick install XHTTP

    ```sh
    bash ${HOME}/Xray-script.sh --xhttp
    ```

  * Quick install Fallback

    ```sh
    bash ${HOME}/Xray-script.sh --fallback
    ```

* Quick start (UI)

  ```sh
  wget --no-check-certificate -O ${HOME}/Xray-script.sh https://raw.githubusercontent.com/zxcvos/Xray-script/main/install.sh && bash ${HOME}/Xray-script.sh
  ```

## Script UI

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
WARP Proxy : Running
-------------------------------------------

--------------- Xray-script ---------------
 Version      : v2025-07-25
 Description  : Xray Management Script
----------------- Install -----------------
1. Full installation
2. Install/Update only
3. Uninstall
----------------- Operation ----------------
4. Start
5. Stop
6. Restart
---------------- Configuration -------------
7. Share links and QR codes
8. Statistics
9. Manage configuration
-------------------------------------------
0. Exit
```

## Tested Systems

| Platform | Version    |
| -------- | ---------- |
| Debian   | 10, 11, 12 |
| Ubuntu   | 20, 22, 24 |
| CentOS   | 7, 8, 9    |
| Rocky    | 8, 9       |

The distributions above were tested on Vultr.

Other Debian-based and Red Hat-based systems may work, but are untested and may have issues.

## Installation Time Notes

SNI configuration is intended for long-term use after one setup, and is not suitable for repeated reinstall/reset, which consumes significant time. If you need to change configuration or domain, use the options in the management UI.

After switching to a non-SNI config, Nginx will be stopped but kept on the machine. Re-enabling SNI will not reinstall Nginx.

### Installation Time Reference

Installation flow:

Update package index -> install dependencies -> [install Docker] -> [install Cloudreve] -> [install Cloudflare-warp] -> install Xray -> install Nginx -> issue certificate -> apply configuration

**Average install time on a 1-core 1GB server (for reference only):**

| Item                | Duration  |
| ------------------- | --------- |
| Update package index| 0-10 min  |
| Install dependencies| 0-5 min   |
| Install Docker      | 1-2 min   |
| Install Cloudreve   | 3-5 min   |
| Install Cloudflare-warp | 3-5 min |
| Install Xray        | < 0.5 min |
| Install Nginx       | 13-15 min |
| Issue certificate   | 1-2 min   |
| Apply configuration | < 0.5 min |

### Why does SNI installation take so long?

Nginx in this script is managed by source compilation.

Compared with installing prebuilt binaries, compilation advantages are:

1. Better runtime performance (compiled with -O3 optimization)
2. Newer software versions

The downside is long compilation time.

## Install Paths

**Xray-script:** `/usr/local/xray-script`

**Nginx:** `/usr/local/nginx`

**Cloudreve:** `$HOME/.xray-script/docker/cloudreve`

New Cloudreve v4 installations use `postgres:17`, matching the [official Cloudreve Compose file](https://github.com/cloudreve/docker-compose/blob/main/docker-compose.yml). If an existing installation still uses `postgres:latest`, back up the database and pin the deployed Compose file to the PostgreSQL major version that matches your existing data. Use `postgres:17` only if your existing database is on 17. The script does not rewrite deployed Compose files or migrate PostgreSQL data.

**Cloudflare-warp:** `$HOME/.xray-script/docker/warp`

**Xray:** See **[Xray-install](https://github.com/XTLS/Xray-install)**

## Dependency List

When using SNI configuration, the script may install the following dependencies:

| Purpose                            | Debian-based                         | Red Hat-based        |
| ---------------------------------- | ------------------------------------ | -------------------- |
| yumdb set (mark package manually installed) |                              | yum-utils            |
| dnf config-manager                 |                                      | dnf-plugins-core     |
| IP retrieval                       | iproute2                             | iproute              |
| DNS resolution                     | dnsutils                             | bind-utils           |
| wget                               | wget                                 | wget                 |
| curl                               | curl                                 | curl                 |
| wget/curl https                    | ca-certificates                      | ca-certificates      |
| kill/pkill/ps/sysctl/free          | procps                               | procps-ng            |
| epel repository                    |                                      | epel-release         |
| epel repository                    |                                      | epel-next-release    |
| remi repository                    |                                      | remi-release         |
| Firewall                           | ufw                                  | firewalld            |
| **Build basics:**                  |                                      |                      |
| Download source files              | wget                                 | wget                 |
| Extract tar source files           | tar                                  | tar                  |
| Extract tar.gz source files        | gzip                                 | gzip                 |
| gcc                                | gcc                                  | gcc                  |
| g++                                | g++                                  | gcc-c++              |
| make                               | make                                 | make                 |
| **acme.sh dependencies:**          |                                      |                      |
|                                    | curl                                 | curl                 |
|                                    | openssl                              | openssl              |
|                                    | cron                                 | crontabs             |
| **Build openssl:**                 |                                      |                      |
|                                    | perl-base (included in libperl-dev) | perl-IPC-Cmd         |
|                                    | perl-modules-5.32 (included in libperl-dev) | perl-Getopt-Long |
|                                    | libperl5.32 (included in libperl-dev) | perl-Data-Dumper   |
|                                    |                                      | perl-FindBin         |
| **Build Brotli:**                  |                                      |                      |
|                                    | git                                  | git                  |
|                                    | libbrotli-dev                        | brotli-devel         |
| **Build Nginx:**                   |                                      |                      |
|                                    | libpcre2-dev                         | pcre2-devel          |
|                                    | zlib1g-dev                           | zlib-devel           |
| --with-http_xslt_module            | libxml2-dev                          | libxml2-devel        |
| --with-http_xslt_module            | libxslt1-dev                         | libxslt-devel        |
| --with-http_image_filter_module    | libgd-dev                            | gd-devel             |
| --with-google_perftools_module     | libgoogle-perftools-dev              | gperftools-devel     |
| --with-http_geoip_module           | libgeoip-dev                         | geoip-devel          |
| --with-http_perl_module            |                                      | perl-ExtUtils-Embed  |
|                                    | libperl-dev                          | perl-devel           |

## Acknowledgements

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

**This script is for study and communication only. Do not use it for illegal purposes. Illegal acts on the network are still illegal and will be punished by law.**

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
