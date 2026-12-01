#!/usr/bin/env bash
#
# Copyright (C) 2025 zxcvos
#
# Xray-script:
#   https://github.com/zxcvos/Xray-script
# =============================================================================
# 注释: 通过 Qwen3-Coder 生成。
# 脚本名称: handler.sh
# 功能描述: Xray-script 项目的处理器脚本。
#           负责执行具体的操作，如安装/卸载 Xray/Nginx、配置文件生成、
#           启动/停止服务、管理 Docker 容器、处理路由规则等。
#           由 main.sh 调用，根据传入参数执行相应功能。
# 作者: zxcvos
# 时间: 2025-07-25
# 版本: 1.0.0
# 依赖: bash, jq, curl, systemctl, crontab, sed, awk, grep, cut, tr
# 配置:
#   - ${SCRIPT_CONFIG_DIR}/config.json: 读取和写入脚本配置 (如版本、域名、密钥等)
#   - ${I18N_DIR}/${lang}.json: 用于读取具体的提示文本 (i18n 数据文件)
#   - ${CONFIG_DIR}/xray/*.json: 读取 Xray 配置模板
#   - ${CONFIG_DIR}/nginx/conf/*: 读取 Nginx 配置模板
#   - /usr/local/etc/xray/config.json: 读取和写入 Xray 最终配置文件
#   - /usr/local/nginx/conf/*: 读取和写入 Nginx 最终配置文件
#   - ${HOME}/.acme.sh/: 读取和写入 SSL 证书相关文件
# =============================================================================

# set -Eeuxo pipefail

# --- 环境与常量设置 ---
# 将常用路径添加到 PATH 环境变量，确保脚本能在不同环境中找到所需命令
PATH=/bin:/sbin:/usr/bin:/usr/sbin:/usr/local/bin:/usr/local/sbin:~/bin:/snap/bin
export PATH

# 定义颜色代码，用于在终端输出带颜色的信息
readonly GREEN='\033[32m'  # 绿色
readonly YELLOW='\033[33m' # 黄色
readonly RED='\033[31m'    # 红色
readonly NC='\033[0m'      # 无颜色（重置）

# 获取当前脚本的目录、文件名（不含扩展名）和项目根目录的绝对路径
readonly CUR_DIR="$(cd -P -- "$(dirname -- "$0")" && pwd -P)" # 当前脚本所在目录
readonly CUR_FILE="$(basename "$0" | sed 's/\..*//')"         # 当前脚本文件名 (不含扩展名)
readonly PROJECT_ROOT="$(cd -P -- "${CUR_DIR}/.." && pwd -P)" # 项目根目录

# 定义项目内相关目录和脚本的路径
readonly SCRIPT_CONFIG_DIR="${HOME}/.xray-script" # 主配置文件目录
readonly I18N_DIR="${PROJECT_ROOT}/i18n"          # 国际化文件目录
readonly CONFIG_DIR="${PROJECT_ROOT}/config"      # 配置文件目录
readonly SERVICE_DIR="${PROJECT_ROOT}/service"    # 服务管理脚本目录
readonly TOOL_DIR="${PROJECT_ROOT}/tool"          # 工具脚本目录
readonly SCRIPT_XRAY_DIR="${CONFIG_DIR}/xray"     # Xray 配置模板目录
readonly NGINX_CONFIG_DIR="/usr/local/nginx/conf" # Nginx 配置目录 (目标路径)
# 定义项目内子脚本的路径
readonly GENERATE_PATH="${CUR_DIR}/generate.sh" # 生成器脚本
readonly CHECK_PATH="${CUR_DIR}/check.sh"       # 检查器脚本
readonly SHARE_PATH="${CUR_DIR}/share.sh"       # 分享链接生成脚本
readonly READ_PATH="${CUR_DIR}/read.sh"         # 用户输入读取脚本
readonly NGINX_PATH="${SERVICE_DIR}/nginx.sh"   # Nginx 服务管理脚本
readonly SSL_PATH="${SERVICE_DIR}/ssl.sh"       # SSL 证书管理脚本
readonly DOCKER_PATH="${SERVICE_DIR}/docker.sh" # Docker 容器管理脚本
readonly TRAFFIC_PATH="${TOOL_DIR}/traffic.sh"  # 流量统计脚本
readonly GEODATA_PATH="${TOOL_DIR}/geodata.sh"  # GeoData 更新脚本
# 定义外部配置文件和脚本的路径
readonly XRAY_CONFIG_PATH="/usr/local/etc/xray/config.json"    # Xray 最终配置文件路径
readonly XRAY_SNI_SOCKET_DIR="/run/xray-script-sni"
readonly XRAY_SNI_DROP_IN="/etc/systemd/system/xray.service.d/90-xray-script-sni.conf"
readonly SCRIPT_CONFIG_PATH="${SCRIPT_CONFIG_DIR}/config.json" # 脚本主配置文件路径
readonly ACME_PATH="${HOME}/.acme.sh/acme.sh"                  # ACME.sh 脚本路径

# --- 全局变量声明 ---
# 声明用于存储配置数据和国际化数据的全局变量
declare SCRIPT_CONFIG="$(jq '.' "${SCRIPT_CONFIG_PATH}")" # 存储从 config.json 读取的脚本配置
declare XRAY_CONFIG=""                                    # 存储 Xray 配置 (通常在运行时加载)
declare LANG_PARAM=''                                     # (未在脚本中实际使用，可能是预留)
declare I18N_DATA=''                                      # 存储从 i18n JSON 文件中读取的全部数据
# 声明一个关联数组，用于在脚本运行时临时存储用户输入的配置数据
declare -A CONFIG_DATA # 用于临时存储用户输入的配置数据

# =============================================================================
# 函数名称: load_i18n
# 功能描述: 加载国际化 (i18n) 数据。
#           1. 从 config.json 读取语言设置。
#           2. 如果设置为 "auto"，则尝试从系统环境变量 $LANG 推断语言。
#           3. 根据确定的语言，加载对应的 JSON i18n 文件。
#           4. 将文件内容读入全局变量 I18N_DATA。
# 参数: 无
# 返回值: 无 (直接修改全局变量 I18N_DATA)
# 退出码: 如果 i18n 文件不存在，则输出错误信息并退出脚本 (exit 1)
# =============================================================================
function load_i18n() {
    # 从配置文件中读取语言设置
    local lang="$(jq -r '.language' "${SCRIPT_CONFIG_PATH}")"
    # 如果语言设置为 "auto"，则使用系统环境变量 LANG 的第一部分作为语言代码
    if [[ "$lang" == "auto" ]]; then
        lang=$(echo "$LANG" | cut -d'_' -f1)
    fi
    # 构造 i18n 文件的完整路径
    local i18n_file="${I18N_DIR}/${lang}.json"
    # 检查 i18n 文件是否存在
    if [[ ! -f "${i18n_file}" ]]; then
        # 文件不存在时，根据语言输出不同的错误信息
        if [[ "$lang" == "zh" ]]; then
            echo -e "${RED}[错误]${NC} 文件不存在: ${i18n_file}" >&2
        else
            echo -e "${RED}[Error]${NC} File Not Found: ${i18n_file}" >&2
        fi
        # 退出脚本，错误码为 1
        exit 1
    fi
    # 读取 i18n 文件的全部内容到全局变量 I18N_DATA
    I18N_DATA="$(jq '.' "${i18n_file}")"
}

# =============================================================================
# 函数名称: _error
# 功能描述: 打印错误信息到标准错误输出并退出脚本。
# 参数:
#   $@: 要输出的错误信息文本
# 返回值: 无 (直接打印到标准错误输出 >&2 并退出)
# 退出码: 1
# =============================================================================
function _error() {
    # 打印红色的错误标题（从 i18n 数据获取）
    printf "${RED}[$(echo "$I18N_DATA" | jq -r '.title.error')] ${NC}" >&2
    # 打印传入的错误信息
    printf -- "%s" "$@" >&2
    # 打印换行符
    printf "\n" >&2
    # 退出脚本，错误码为 1
    exit 1
}

# =============================================================================
# 函数名称: exec_generate
# 功能描述: 执行 generate.sh 脚本，用于生成 UUID、密码、密钥等。
# 参数:
#   $@: 传递给 generate.sh 脚本的参数
# 返回值: generate.sh 脚本的输出 (echo 输出)
# =============================================================================
function exec_generate() {
    # 执行 generate.sh 脚本，并传递所有参数
    bash "${GENERATE_PATH}" "$@"
}

# =============================================================================
# 函数名称: exec_docker
# 功能描述: 执行 docker.sh 脚本，用于管理 Docker 相关操作。
#           如果执行失败，则退出当前脚本。
# 参数:
#   $@: 传递给 docker.sh 脚本的参数
# 返回值: 无 (docker.sh 的退出码即为当前函数的退出码)
# 退出码: 如果 docker.sh 执行失败 (返回非 0)，则当前脚本也退出 (|| exit 1)
# =============================================================================
function exec_docker() {
    # 执行 docker.sh 脚本，并传递所有参数
    # 如果 docker.sh 返回非 0 状态码，则当前脚本也退出
    bash "${DOCKER_PATH}" "$@" || exit 1
}

# =============================================================================
# 函数名称: exec_ssl
# 功能描述: 执行 ssl.sh 脚本，用于管理 SSL 证书相关操作。
# 参数:
#   $@: 传递给 ssl.sh 脚本的参数
# 返回值: ssl.sh 脚本的退出码 (通过 return $? 返回)
# =============================================================================
function exec_ssl() {
    # 执行 ssl.sh 脚本，并传递所有参数
    bash "${SSL_PATH}" "$@"
    return $?
}

# =============================================================================
# 函数名称: exec_check
# 功能描述: 执行 check.sh 脚本，用于验证输入或配置的有效性。
# 参数:
#   $@: 传递给 check.sh 脚本的参数
# 返回值: check.sh 脚本的退出码 (通过 return $? 返回)
# =============================================================================
function exec_check() {
    # 执行 check.sh 脚本，并传递所有参数
    bash "${CHECK_PATH}" "$@"
    # 返回 check.sh 脚本的退出码
    return $?
}

# =============================================================================
# 函数名称: cmd_exists
# 功能描述: 检查系统中是否存在指定的命令。
# 参数:
#   $1: 要检查的命令名称
# 返回值: 无 (通过 return $rt 返回检查结果)
# 退出码: 0 (命令存在), 非 0 (命令不存在)
# =============================================================================
function cmd_exists() {
    local cmd="$1" # 获取要检查的命令名称
    local rt=0     # 初始化返回码为 0 (表示存在)
    # 尝试使用不同的方法检查命令是否存在
    if eval type type >/dev/null 2>&1; then
        # 使用 type 命令检查
        eval type "$cmd" >/dev/null 2>&1
    elif command >/dev/null 2>&1; then
        # 使用 command -v 命令检查
        command -v "$cmd" >/dev/null 2>&1
    else
        # 使用 which 命令检查
        which "$cmd" >/dev/null 2>&1
    fi
    # 获取检查命令的退出码
    rt=$?
    # 返回检查结果
    return ${rt}
}

# =============================================================================
# 函数名称: exec_read
# 功能描述: 执行 read.sh 脚本读取用户输入，并进行验证。
#           1. 调用 read.sh 获取用户输入。
#           2. 根据输入类型，调用 check.sh 进行验证。
#           3. 对于特定输入（如 short），进行特殊处理和验证。
#           4. 将验证通过的输入存储到 CONFIG_DATA 关联数组中。
# 参数:
#   $1: 配置项名称 (对应 read.sh 的参数，如 port, uuid, domain 等)
#   $2: 另一侧的 SNI 域名（仅 domain / cdn 使用，可省略）
# 返回值: 无 (直接修改全局变量 CONFIG_DATA)
# =============================================================================
function exec_read() {
    local opt="$1"  # 获取配置项名称
    local flag=true # 初始化循环标志为 true
    local result    # 声明用于存储 read.sh 输出的局部变量
    # 循环直到输入有效 (flag 为 false)
    while ${flag}; do
        # 调用 read.sh 脚本获取用户输入
        result="$(bash "${READ_PATH}" "--${opt}")"
        # 根据配置项名称进行特定验证
        case "${opt}" in
        version)
            # 验证 Xray 版本
            exec_check '--xray' "${result}" || continue
            ;;
        email)
            # 验证邮箱地址
            exec_check '--email' "${result}" || continue
            ;;
        block-bt | block-cn | block-ad)
            # 为阻止选项设置默认值 'Y'
            result="${result:-Y}"
            ;;
        rules)
            # 为规则选项设置默认值 'N'
            result="${result:-N}"
            ;;
        port)
            # 验证端口号
            exec_check '--port' "${result}" || continue
            ;;
        uuid | fallback)
            # 验证 UUID (fallback 也使用 uuid 验证)
            exec_check '--uuid' "${result}"
            ;;
        seed | password)
            # 验证密码或种子
            exec_check '--password' "${result}" || continue
            ;;
        target)
            # 监听端口和 REALITY 目标端口各自独立；serverNames 只使用域名。
            exec_check '--domain' "${result}" || continue
            CONFIG_DATA['target_port']=443
            if [[ "${result}" == *:* ]]; then
                CONFIG_DATA['target_port']=$((10#${result#*:}))
                result="${result%%:*}"
            fi
            ;;
        only-change-domain)
            # 为仅更新域名选项设置默认值 'Y'
            result="${result:-Y}"
            ;;
        domain | cdn)
            # 两个域名必须能在 Nginx 的 SNI map 中指向不同的后端。
            if sni_domains_conflict "${result}" "${2:-}"; then
                printf '%b[%s]%b %s\n' "${YELLOW}" "$(jq -r '.title.warn' <<<"${I18N_DATA}")" "${NC}" \
                    "$(jq -r '.handler.sni.duplicate_domain' <<<"${I18N_DATA}")" >&2
                continue
            fi
            exec_check '--dns' "${result}" || continue
            # 如果是 'domain' 选项，同时设置 CONFIG_DATA['target']
            [[ "$1" == 'domain' ]] && CONFIG_DATA['target']="${result}"
            ;;
        custom-domain)
            exec_check '--custom-domain' "${result}" "${CONFIG_DATA['ignore-domain']}" || continue
            ;;
        proxy-target)
            result="$(exec_check '--proxy-target' "${result}")" || continue
            ;;
        site-index)
            exec_check '--list-index' "${result}" "${CONFIG_DATA['site-count']}" || continue
            ;;
        short)
            # 特殊处理 Short IDs
            # 如果输入为空，进行验证 (可能是检查默认值)
            [[ -z "${result}" ]] && exec_check '--short' "${result}" && break
            # 将逗号分隔的输入分割成数组
            IFS=',' read -r -a values <<<"${result}"
            # 遍历每个 Short ID 进行验证
            for value in "${values[@]}"; do
                if exec_check '--short' "${value}"; then
                    # 验证通过则追加到 CONFIG_DATA['short_ids']
                    CONFIG_DATA['short_ids']="${CONFIG_DATA['short_ids']} ${value}"
                fi
            done
            ;;
        path)
            # 验证路径
            exec_check '--path' "${result}" || continue
            ;;
        esac
        # 输入验证通过，设置 flag 为 false 退出循环
        flag=false
    done
    # 将最终的用户输入结果存储到 CONFIG_DATA 关联数组中
    CONFIG_DATA["$1"]="${result}"
}

function sni_domains_conflict() {
    local LC_ALL=C # Nginx compares ASCII domain names case-insensitively.
    local domain="${1%.}" peer="${2%.}"
    [[ -n "${domain}" && "${domain,,}" == "${peer,,}" ]]
}

# =============================================================================
# 函数名称: reset_json_fields
# 功能描述: 重置 JSON 对象中指定键下的字段值。
#           1. 如果指定了目标键 ($2)，则只重置该键下的字段。
#           2. 如果未指定目标键，则重置整个 JSON 对象的字段。
#           3. 保留指定的字段 ($3, $4, ...) 不变，其他字段根据类型重置为空值。
# 参数:
#   $1: 原始 JSON 字符串
#   $2: 目标键名 (例如 'xray' 或 'nginx')，如果为 "null" 则重置整个对象
#   $@: (从 $3 开始) 需要保留的字段名列表
# 返回值: 重置后的 JSON 字符串 (echo 输出)
# =============================================================================
function reset_json_fields() {
    local raw_json="$1"   # 获取原始 JSON 字符串
    local target_key="$2" # 获取目标键名
    # 移除前两个参数，剩下的就是需要保留的字段名
    shift 2
    local keep_fields=("$@") # 获取需要保留的字段名数组
    # 将保留字段名数组转换为 jq 可用的 JSON 数组
    local jq_keep=$(printf '%s\n' "${keep_fields[@]}" | jq -R . | jq -s .)
    # 使用 jq 脚本进行重置操作
    raw_json=$(echo "${raw_json}" | jq --arg key "${target_key}" --argjson keep "$jq_keep" '
        # 定义递归函数 clear_recursive，用于清空值
        def clear_recursive:
            if type == "object" then with_entries(.value |= clear_recursive)
            elif type == "array" then map(clear_recursive) | unique
            elif type == "number" then 0
            elif type == "boolean" then false
            else ""
            end;
        # 定义函数 exec_clear，用于判断字段是否需要保留
        def exec_clear:
            if .key | IN($keep[]) then .
            else .value |= clear_recursive
            end;
        # 根据是否指定了目标键来决定重置范围
        if $key != "null" then .[$key] |= with_entries(exec_clear)
        else . |= with_entries(exec_clear)
        end
    ')
    # 输出重置后的 JSON 字符串
    echo "${raw_json}"
}

function persist_script_config() {
    echo "${SCRIPT_CONFIG}" >"${SCRIPT_CONFIG_PATH}" && sleep 2
}

function get_custom_site_socket_name() {
    local domain="$1"
    local port="$2"
    local hash=''

    hash="$(printf '%s' "${domain}" | openssl dgst -sha256 2>/dev/null | awk '{print $NF}' | cut -c1-12)"
    [[ -n "${hash}" ]] || hash="$(printf '%s' "${domain}" | shasum -a 256 2>/dev/null | awk '{print $1}' | cut -c1-12)"
    [[ -n "${hash}" ]] || _error "failed to generate custom site socket name"
    echo "${hash}${port}"
}

function get_custom_site_upstream_name() {
    local domain="$1"
    local port="$2"
    echo "custom_site_$(get_custom_site_socket_name "${domain}" "${port}")"
}

function parse_proxy_target() {
    local proxy_target="$1"
    if [[ "${proxy_target}" =~ ^(https?)://([^:]+):([0-9]+)$ ]]; then
        printf '%s\t%s\t%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}"
        return 0
    fi
    return 1
}

function sync_missing_nginx_support_dir() {
    local source_dir="$1"
    local target_dir="$2"
    local source_path=''
    local relative_path=''
    local target_path=''

    [[ -d "${source_dir}" ]] || return 0
    mkdir -p "${target_dir}" || return 1

    while IFS= read -r -d '' source_path; do
        relative_path="${source_path#${source_dir}/}"
        target_path="${target_dir}/${relative_path}"
        [[ -e "${target_path}" ]] && continue
        mkdir -p "$(dirname "${target_path}")" || return 1
        cp -f "${source_path}" "${target_path}" || return 1
    done < <(find "${source_dir}" -type f -print0)
}

function ensure_nginx_support_files() {
    mkdir -p \
        "${NGINX_CONFIG_DIR}/sites-available" \
        "${NGINX_CONFIG_DIR}/sites-enabled" \
        "${NGINX_CONFIG_DIR}/modules-enabled" \
        "${NGINX_CONFIG_DIR}/conf.d" \
        "${NGINX_CONFIG_DIR}/web" \
        "${NGINX_CONFIG_DIR}/nginxconfig.io" || return 1

    sync_missing_nginx_support_dir "${CONFIG_DIR}/nginx/conf/conf.d" "${NGINX_CONFIG_DIR}/conf.d" || return 1
    sync_missing_nginx_support_dir "${CONFIG_DIR}/nginx/conf/web" "${NGINX_CONFIG_DIR}/web" || return 1
    sync_missing_nginx_support_dir "${CONFIG_DIR}/nginx/conf/nginxconfig.io" "${NGINX_CONFIG_DIR}/nginxconfig.io" || return 1
}

# 只识别原样发布的文件，不迁移自定义配置或符号链接。
function nginx_template_state() {
    local relative="$1" old_digest="$2" digest
    local path="${NGINX_CONFIG_DIR}/${relative}"
    if [[ -f "${path}" && ! -L "${path}" && ! -L "${path%/*}" ]]; then
        if cmp -s -- "${path}" "${CONFIG_DIR}/nginx/conf/${relative}"; then
            echo 'current'
            return
        fi
        digest="$(sha256sum <"${path}")" || return 1
        if [[ "${digest%% *}" == "${old_digest}" ]]; then
            echo 'legacy'
            return
        fi
    fi
    echo 'other'
}

function finish_nginx_template_migration() {
    local status="$1" relative name path restore_failed=0

    if (( status != 0 )); then
        for relative in "${replaced[@]}"; do
            name="${relative##*/}"
            path="${NGINX_CONFIG_DIR}/${relative}"
            if [[ ! -L "${path}" && ! -L "${path%/*}" ]]; then
                cmp -s -- "${workdir}/${name}.bak" "${path}" && continue
                if cmp -s -- "${source_dir}/${relative}" "${path}" &&
                    cp -p -- "${workdir}/${name}.bak" "${workdir}/${name}.restore" &&
                    mv -fT -- "${workdir}/${name}.restore" "${path}"; then
                    continue
                fi
            fi
            restore_failed=1
        done
        if (( ! restore_failed && reload_attempted )); then
            nginx -t -c "${nginx_conf}" && systemctl reload nginx || restore_failed=1
        fi
        if (( restore_failed )); then
            printf '%s %s\n' "$(jq -r '.handler.nginx.migration_restore_failed' <<<"${I18N_DATA}")" "${workdir}" >&2
            exit "${status}"
        fi
        printf '%s\n' "$(jq -r '.handler.nginx.migration_failed' <<<"${I18N_DATA}")" >&2
    fi

    rm -rf -- "${workdir}"
    exit "${status}"
}

function handler_migrate_nginx_templates() (
    local nginx_conf="${NGINX_CONFIG_DIR}/nginx.conf"
    [[ -f "${nginx_conf}" && ! -L "${NGINX_CONFIG_DIR}" ]] || return 0

    # 与临时 HTTP-01 配置互斥，避免 nginx -t 误测到签发专用配置。
    local nginx_config_fd
    if ! { exec {nginx_config_fd}<"${NGINX_CONFIG_DIR}" && flock -n "${nginx_config_fd}"; }; then
        _error "$(jq -r '.handler.nginx.migration_lock_failed' <<<"${I18N_DATA}")"
    fi

    local source_dir="${CONFIG_DIR}/nginx/conf"
    local redirect='conf.d/redirect.conf' restrict='conf.d/restrict.conf' cloudreve='web/cloudreve.conf'
    local redirect_state restrict_state cloudreve_state
    local -a candidates=() replaced=()
    # #45 修复前原版模板的 SHA-256（见 fdd3664）。
    local -A legacy_digests=(
        ["${redirect}"]='555cc97fadd2460a57af9568a0dd3db8fd6f337e59c260f44de3a5dc53fbbc69'
        ["${restrict}"]='27cd22908cb20173ab95686c8e55784dde7355bde4bcb53c18d24b803abcd3ba'
        ["${cloudreve}"]='622f6144839d6498952a9c11ed4b11c67a9cbaa5a77ce4b08dde3088b560fe6d'
    )
    redirect_state="$(nginx_template_state "${redirect}" "${legacy_digests[${redirect}]}")" || return 1
    restrict_state="$(nginx_template_state "${restrict}" "${legacy_digests[${restrict}]}")" || return 1
    cloudreve_state="$(nginx_template_state "${cloudreve}" "${legacy_digests[${cloudreve}]}")" || return 1

    # 两个 HTTP 模板共同决定默认站点；任意一侧被自定义或删除时，不改这一对。
    if [[ "${redirect_state}" == legacy || "${restrict_state}" == legacy ]]; then
        if [[ "${redirect_state}" == other || "${restrict_state}" == other ]]; then
            printf '%s\n' "$(jq -r '.handler.nginx.migration_http_skipped' <<<"${I18N_DATA}")" >&2
        else
            [[ "${redirect_state}" != legacy ]] || candidates+=("${redirect}")
            [[ "${restrict_state}" != legacy ]] || candidates+=("${restrict}")
        fi
    fi
    [[ "${cloudreve_state}" != legacy ]] || candidates+=("${cloudreve}")
    (( ${#candidates[@]} )) || return 0

    local relative name path digest workdir nginx_status=0 reload_attempted=0
    systemctl is-active --quiet nginx || nginx_status=$?
    if (( nginx_status != 0 && nginx_status != 3 )); then
        _error "$(jq -r '.handler.nginx.migration_failed' <<<"${I18N_DATA}")"
    fi
    workdir="$(mktemp -d -- "${NGINX_CONFIG_DIR}/.template-migration.XXXXXXXX")" ||
        _error "$(jq -r '.handler.nginx.migration_failed' <<<"${I18N_DATA}")"
    trap 'finish_nginx_template_migration "$?"' EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM

    for relative in "${candidates[@]}"; do
        name="${relative##*/}"
        path="${NGINX_CONFIG_DIR}/${relative}"
        # 备份并保留原文件的所有者、权限，再替换内容。
        cp -pP -- "${path}" "${workdir}/${name}.bak" || return 1
        [[ -f "${workdir}/${name}.bak" && ! -L "${workdir}/${name}.bak" ]] || return 1
        digest="$(sha256sum <"${workdir}/${name}.bak")" || return 1
        [[ "${digest%% *}" == "${legacy_digests[${relative}]}" ]] || return 1
        cp -p -- "${workdir}/${name}.bak" "${workdir}/${name}.new" &&
            cat -- "${source_dir}/${relative}" >"${workdir}/${name}.new" || return 1
    done
    for relative in "${candidates[@]}"; do
        name="${relative##*/}"
        path="${NGINX_CONFIG_DIR}/${relative}"
        [[ ! -L "${path}" && ! -L "${path%/*}" ]] && cmp -s -- "${workdir}/${name}.bak" "${path}" || return 1
        replaced+=("${relative}")
        mv -fT -- "${workdir}/${name}.new" "${path}" || return 1
    done

    nginx -t -c "${nginx_conf}" || return 1
    if (( nginx_status == 0 )); then
        reload_attempted=1
        systemctl reload nginx || return 1
    fi
    printf '%s\n' "$(jq -r '.handler.nginx.migration_success' <<<"${I18N_DATA}")" >&2
)

function get_sni_xray_socket_dir() {
    # 保留已部署的旧布局，避免仅更新脚本后重建 Nginx 配置时切断现有代理。
    if jq -e 'any(.inbounds[]?; ((.listen // "") | split(",")[0]) == "/dev/shm/nginx/nginx_to_xray_vision.sock")' \
        "${XRAY_CONFIG_PATH}" >/dev/null 2>&1; then
        printf '%s\n' /dev/shm/nginx
    else
        printf '%s\n' "${XRAY_SNI_SOCKET_DIR}"
    fi
}

function configure_xray_sni_runtime() {
    local source_path="${SCRIPT_XRAY_DIR}/xray-sni.conf"
    if [[ "$1" == "${XRAY_SNI_SOCKET_DIR}" ]]; then
        if ! cmp -s "${source_path}" "${XRAY_SNI_DROP_IN}"; then
            mkdir -p "${XRAY_SNI_DROP_IN%/*}" || return
            install -m 0644 "${source_path}" "${XRAY_SNI_DROP_IN}" || return
        fi
    elif [[ -f "${XRAY_SNI_DROP_IN}" ]]; then
        rm -f -- "${XRAY_SNI_DROP_IN}" || return
    else
        return 0
    fi
    systemctl daemon-reload
}

function write_stream_config() {
    local target_path="$1"
    local source_config="${2:-${SCRIPT_CONFIG}}"
    local domain="$(echo "${source_config}" | jq -r '.nginx.domain')"
    local cdn_domain="$(echo "${source_config}" | jq -r '.nginx.cdn')"
    local xray_socket_dir="$(get_sni_xray_socket_dir)"
    local site_domain=''
    local site_port=''
    local socket_name=''
    local upstream_name=''

    {
        echo 'stream {'
        echo '    map $ssl_preread_server_name $tcpsni_name {'
        [[ -n "${domain}" && "${domain}" != 'null' ]] && printf '        %-30s %s;\n' "${domain}" 'nginx_to_xray_vision'
        [[ -n "${cdn_domain}" && "${cdn_domain}" != 'null' ]] && printf '        %-30s %s;\n' "${cdn_domain}" 'cdn_to_nginx'
        while IFS=$'\t' read -r site_domain site_port; do
            [[ -n "${site_domain}" ]] || continue
            upstream_name="$(get_custom_site_upstream_name "${site_domain}" "${site_port}")"
            printf '        %-30s %s;\n' "${site_domain}" "${upstream_name}"
        done < <(echo "${source_config}" | jq -r '.nginx.custom_sites // [] | .[] | [.domain, (.port | tostring)] | @tsv')
        printf '        %-30s %s;\n' 'default' 'default_backend'
        echo '    }'
        echo
        echo '    upstream nginx_to_xray_vision {'
        printf '        server unix:%s/nginx_to_xray_vision.sock;\n' "${xray_socket_dir}"
        echo '    }'
        echo
        echo '    upstream cdn_to_nginx {'
        echo '        server unix:/dev/shm/nginx/cdn_to_nginx.sock;'
        echo '    }'
        echo
        while IFS=$'\t' read -r site_domain site_port; do
            [[ -n "${site_domain}" ]] || continue
            socket_name="$(get_custom_site_socket_name "${site_domain}" "${site_port}")"
            upstream_name="$(get_custom_site_upstream_name "${site_domain}" "${site_port}")"
            echo "    upstream ${upstream_name} {"
            echo "        server unix:/dev/shm/nginx/${socket_name}.sock;"
            echo '    }'
            echo
        done < <(echo "${source_config}" | jq -r '.nginx.custom_sites // [] | .[] | [.domain, (.port | tostring)] | @tsv')
        echo '    upstream default_backend {'
        echo '        server unix:/dev/shm/nginx/default_backend.sock;'
        echo '    }'
        echo
        echo '    server {'
        echo '        listen         443 reuseport;'
        echo '        listen         [::]:443 reuseport;'
        echo '        ssl_preread    on;'
        echo '        proxy_protocol on;'
        echo '        proxy_pass     $tcpsni_name;'
        echo '    }'
        echo '}'
    } >"${target_path}"
}

function rebuild_stream_config() {
    local source_config="${1:-${SCRIPT_CONFIG}}"
    write_stream_config "${NGINX_CONFIG_DIR}/modules-enabled/stream.conf" "${source_config}"
}

function render_custom_site_config() {
    local domain="$1"
    local scheme="$2"
    local host="$3"
    local port="$4"
    local output_path="$5"
    local socket_name="$(get_custom_site_socket_name "${domain}" "${port}")"
    local proxy_target="${scheme}://${host}:${port}"

    ensure_nginx_support_files || return 1
    cp -f "${CONFIG_DIR}/nginx/conf/sites-available/custom-site.example.com.conf" "${output_path}" || return 1
    sed -i "s|example.com|${domain}|g" "${output_path}"
    sed -i "s|unix:/dev/shm/nginx/custom_site.sock|unix:/dev/shm/nginx/${socket_name}.sock|g" "${output_path}"
    sed -i "s|PROXY_TARGET|${proxy_target}|g" "${output_path}"
}

function sync_custom_sites_config() {
    local source_config="${1:-${SCRIPT_CONFIG}}"
    local domain=''
    local scheme=''
    local host=''
    local port=''
    local conf_path=''

    while IFS=$'\t' read -r domain scheme host port; do
        [[ -n "${domain}" ]] || continue
        conf_path="${NGINX_CONFIG_DIR}/sites-available/${domain}.conf"
        render_custom_site_config "${domain}" "${scheme}" "${host}" "${port}" "${conf_path}" || return 1
        ln -sf "${conf_path}" "${NGINX_CONFIG_DIR}/sites-enabled/${domain}.conf" || return 1
    done < <(echo "${source_config}" | jq -r '.nginx.custom_sites // [] | .[] | [.domain, .scheme, .host, (.port | tostring)] | @tsv')
}

function test_and_reload_nginx() {
    ensure_nginx_support_files || return 1
    nginx -t || return 1
    if systemctl -q is-active nginx; then
        systemctl -q reload nginx
    else
        systemctl -q start nginx
    fi
}

function get_custom_sites_count() {
    echo "${SCRIPT_CONFIG}" | jq -r '.nginx.custom_sites // [] | length'
}

function show_custom_sites_list() {
    local custom_site_count="$(get_custom_sites_count)"
    local index=''
    local domain=''
    local scheme=''
    local host=''
    local port=''
    local socket_name=''

    if ((custom_site_count == 0)); then
        echo -e "${YELLOW}[$(echo "$I18N_DATA" | jq -r '.title.info')]${NC} $(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.custom_sites.empty")" >&2
        return 0
    fi

    echo -e "${GREEN}[$(echo "$I18N_DATA" | jq -r '.title.info')]${NC} $(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.custom_sites.list_header")" >&2
    while IFS=$'\t' read -r index domain scheme host port; do
        socket_name="$(get_custom_site_socket_name "${domain}" "${port}")"
        printf '%s | %s | %s://%s:%s | %s.sock\n' "${index}" "${domain}" "${scheme}" "${host}" "${port}" "${socket_name}" >&2
    done < <(echo "${SCRIPT_CONFIG}" | jq -r '.nginx.custom_sites // [] | to_entries[] | [(.key + 1 | tostring), .value.domain, .value.scheme, .value.host, (.value.port | tostring)] | @tsv')
}

function read_custom_site_domain_update() {
    local current_domain="$1"
    local result=''
    echo -e "${YELLOW}[$(echo "$I18N_DATA" | jq -r '.title.tip')]${NC} $(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.custom_sites.keep_current")" >&2
    while true; do
        result="$(bash "${READ_PATH}" '--custom-domain')"
        if [[ -z "${result}" ]]; then
            echo "${current_domain}"
            return 0
        fi
        if exec_check '--custom-domain' "${result}" "${current_domain}"; then
            echo "${result}"
            return 0
        fi
    done
}

function read_custom_site_proxy_target_update() {
    local current_proxy_target="$1"
    local result=''
    echo -e "${YELLOW}[$(echo "$I18N_DATA" | jq -r '.title.tip')]${NC} $(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.custom_sites.keep_current")" >&2
    while true; do
        result="$(bash "${READ_PATH}" '--proxy-target')"
        if [[ -z "${result}" ]]; then
            echo "${current_proxy_target}"
            return 0
        fi
        result="$(exec_check '--proxy-target' "${result}")" || continue
        echo "${result}"
        return 0
    done
}

function rollback_stream_config_backup() {
    local backup_path="$1"
    local stream_path="${NGINX_CONFIG_DIR}/modules-enabled/stream.conf"
    if [[ -f "${backup_path}" ]]; then
        mv -f "${backup_path}" "${stream_path}"
    else
        rm -f "${stream_path}"
    fi
}

function get_custom_site_json_by_index() {
    local site_index="$1"
    echo "${SCRIPT_CONFIG}" | jq -c --argjson idx "$((site_index - 1))" '.nginx.custom_sites // [] | .[$idx]'
}

# =============================================================================
# 函数名称: add_rule
# 功能描述: 在 Xray 配置的 routing.rules 中添加或更新路由规则。
#           1. 检查是否存在具有相同 ruleTag 的规则。
#           2. 如果存在且是 domain 或 ip 规则，则追加新值。
#           3. 如果不存在，则创建新规则。
#           4. 新规则可以插入到指定位置或相对于其他规则的位置。
#           5. 更新后的配置写入 XRAY_CONFIG_PATH 文件。
# 参数:
#   $1: rule_tag - 规则标签 (ruleTag)，用于唯一标识规则
#   $2: domain_or_ip - 规则类型 ("domain" 或 "ip")
#   $3: value - 要添加的值 (可以是逗号分隔的多个值)
#   $4: outboundTag - 出站标签 (例如 "block", "warp")
#   $5: position - (可选) 插入位置或相对于 target_tag 的位置 ("before", "after", 数字索引)
#   $6: target_tag - (可选) 用于定位插入位置的参考规则标签
# 返回值: 修改内存中的 XRAY_CONFIG，由调用方写入文件。
# =============================================================================
function add_rule() {
    local rule_tag=$1     # 获取规则标签
    local domain_or_ip=$2 # 获取规则类型 (domain/ip)
    # 将逗号分隔的值转换为 JSON 数组
    local value=$(echo "$3" | tr ',' '\n' | jq -R | jq -s)
    local outboundTag=$4 # 获取出站标签
    local position=$5    # 获取插入位置参数
    local target_tag=$6  # 获取目标规则标签参数
    # 如果 XRAY_CONFIG 未初始化，则从文件加载
    XRAY_CONFIG="${XRAY_CONFIG:-$(jq '.' "${XRAY_CONFIG_PATH}")}"
    # 检查是否存在具有相同 ruleTag 的规则
    local existing_rule=$(echo "${XRAY_CONFIG}" | jq -r --arg ruleTag "${rule_tag}" '.routing.rules[] | select(.ruleTag == $ruleTag)')
    # 如果规则已存在
    if [[ "${existing_rule}" ]]; then
        # 如果是 domain 规则
        if [[ "${domain_or_ip}" == "domain" ]]; then
            # 将新值追加到现有 domain 数组并去重
            XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --arg ruleTag "${rule_tag}" --argjson value "${value}" '.routing.rules |= map(if .ruleTag == $ruleTag then .domain += $value | .domain |= unique else . end)')"
        # 如果是 ip 规则
        elif [[ "${domain_or_ip}" == "ip" ]]; then
            # 将新值追加到现有 ip 数组并去重
            XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --arg ruleTag "${rule_tag}" --argjson value "${value}" '.routing.rules |= map(if .ruleTag == $ruleTag then .ip += $value | .ip |= unique else . end)')"
        fi
    else
        # 规则不存在，创建新的规则 JSON 对象
        local new_rule="[{\"ruleTag\":\"${rule_tag}\",\"${domain_or_ip}\":${value},\"outboundTag\":\"${outboundTag}\"}]"
        # 如果指定了 target_tag
        if [[ -n "${target_tag}" ]]; then
            # 检查 target_tag 对应的规则是否存在
            local target_rule=$(echo "${XRAY_CONFIG}" | jq -r --arg ruleTag "${target_tag}" '.routing.rules[] | select(.ruleTag == $ruleTag)')
            if [[ "${target_rule}" ]]; then
                # 获取 target_tag 对应规则的索引
                local target_index=$(echo "${XRAY_CONFIG}" | jq -r --arg ruleTag "${target_tag}" '.routing.rules | to_entries | map(select(.value.ruleTag == $ruleTag)) | .[0].key')
                # 根据 position 参数决定插入位置
                if [[ "${position}" == "before" ]]; then
                    # 插入到 target_tag 规则之前
                    XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --argjson target_index "${target_index}" --argjson new_rule "${new_rule}" '.routing.rules |= .[:$target_index] + $new_rule + .[$target_index:]')"
                elif [[ "${position}" == "after" ]]; then
                    # 插入到 target_tag 规则之后
                    XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --argjson target_index $((target_index + 1)) --argjson new_rule "${new_rule}" '.routing.rules |= .[:$target_index] + $new_rule + .[$target_index:]')"
                else
                    # 默认追加到末尾
                    XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --argjson new_rule "${new_rule}" '.routing.rules += $new_rule')"
                fi
            else
                # target_tag 规则不存在，追加到末尾
                XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --argjson new_rule "${new_rule}" '.routing.rules += $new_rule')"
            fi
        else
            # 未指定 target_tag
            # 如果指定了数字位置
            if [[ -n "${position}" && "${position}" -ge 0 ]]; then
                # 插入到指定索引位置
                XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --argjson position "${position}" --argjson new_rule "${new_rule}" '.routing.rules |= .[:$position] + $new_rule + .[$position:]')"
            else
                # 默认追加到末尾
                XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --argjson new_rule "${new_rule}" '.routing.rules += $new_rule')"
            fi
        fi
    fi
}

# =============================================================================
# 函数名称: handler_routing
# 功能描述: 处理路由规则配置的处理器。
#           1. 检查 WARP 状态是否满足配置要求。
#           2. 调用 exec_read 读取用户输入的规则值。
#           3. 调用 add_rule 将规则添加到 Xray 配置中。
# 参数:
#   $1: rule_type - 规则类型 ("block" 或 "warp")
#   $2: rule_target - 规则目标 ("ip" 或 "domain")
# 返回值: 无 (通过调用其他函数执行操作)
# 退出码: 如果 WARP 状态不满足要求，则调用 _error 退出脚本 (exit 1)
# =============================================================================
function handler_routing() {
    # 从脚本配置中读取 WARP 状态
    local WARP_STATUS="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.warp')"
    local rule_type="$1"                         # 获取规则类型 (block/warp)
    local rule_target="$2"                       # 获取规则目标 (ip/domain)
    local rule_tag="${rule_type}-${rule_target}" # 构造规则标签
    # 检查 WARP 状态是否满足配置要求
    # 如果是 warp 规则但 WARP 未启用，则报错
    if [[ "${rule_type}" == 'warp' && ${WARP_STATUS} -ne 1 ]]; then
        _error "$(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.warp.status")"
    fi
    # 调用 exec_read 读取用户输入的规则值
    exec_read "${rule_tag}"
    # 调用 add_rule 将规则添加到 Xray 配置中
    add_rule "${rule_tag}" "${rule_target}" "${XRAY_CONFIG[${rule_tag}]}" "${rule_type}" || return
    echo "${XRAY_CONFIG}" >"${XRAY_CONFIG_PATH}" && sleep 2
}

function handler_ca_server() {
    local target_ca_server="${1:-zerossl}"
    local current_ca_server="$(echo "${SCRIPT_CONFIG}" | jq -r '.nginx.ca_server')"
    local domain="$(echo "${SCRIPT_CONFIG}" | jq -r '.nginx.domain')"
    local cdn_domain="$(echo "${SCRIPT_CONFIG}" | jq -r '.nginx.cdn')"
    local -a reissue_targets=()
    local -a switched_domains=()
    local reissue_domain=''

    case "${target_ca_server,,}" in
    zerossl | letsencrypt) ;;
    *) target_ca_server='zerossl' ;;
    esac
    case "${current_ca_server,,}" in
    zerossl | letsencrypt) ;;
    *) current_ca_server='zerossl' ;;
    esac

    if [[ "${target_ca_server,,}" == "${current_ca_server,,}" ]]; then
        handler_update_ocsp_config "${target_ca_server}" 'y'
        return 0
    fi

    [[ -n "${domain}" && "${domain}" != 'null' ]] && reissue_targets+=("${domain}")
    if [[ -n "${cdn_domain}" && "${cdn_domain}" != 'null' && "${cdn_domain}" != "${domain}" ]]; then
        reissue_targets+=("${cdn_domain}")
    fi
    while IFS= read -r reissue_domain; do
        [[ -n "${reissue_domain}" ]] || continue
        reissue_targets+=("${reissue_domain}")
    done < <(echo "${SCRIPT_CONFIG}" | jq -r '.nginx.custom_sites // [] | .[] | .domain')

    for reissue_domain in "${reissue_targets[@]}"; do
        if exec_ssl '--issue' "--domain=${reissue_domain}" "--ca=${target_ca_server}"; then
            switched_domains+=("${reissue_domain}")
            continue
        fi

        for reissue_domain in "${switched_domains[@]}"; do
            exec_ssl '--issue' "--domain=${reissue_domain}" "--ca=${current_ca_server}" || true
        done
        exec_ssl '--set-ca' "--ca=${current_ca_server}" || true
        handler_update_ocsp_config "${current_ca_server}" 'y' || true
        _error "ca switch failed, rolled back to ${current_ca_server}"
    done

    SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg caServer "${target_ca_server,,}" '.nginx.ca_server = $caServer')"
    echo "${SCRIPT_CONFIG}" >"${SCRIPT_CONFIG_PATH}" && sleep 2
    exec_ssl '--set-ca' "--ca=${target_ca_server}" || _error "failed to set acme default ca"
    handler_update_ocsp_config "${target_ca_server}" 'y'
}

function handler_update_ocsp_config() {
    local ca_server="${1:-zerossl}"
    local need_reload="${2:-n}"
    local nginx_conf="${NGINX_CONFIG_DIR}/nginx.conf"
    case "${ca_server,,}" in
    zerossl | letsencrypt) ;;
    *) ca_server='zerossl' ;;
    esac
    [[ -f "${nginx_conf}" ]] || return 0

    if [[ "${ca_server,,}" == 'letsencrypt' ]]; then
        sed -i -E 's|^([[:space:]]*)ssl_stapling([[:space:]]+on;)|\1# ssl_stapling\2|' "${nginx_conf}"
        sed -i -E 's|^([[:space:]]*)ssl_stapling_verify([[:space:]]+on;)|\1# ssl_stapling_verify\2|' "${nginx_conf}"
    else
        sed -i -E 's|^([[:space:]]*)#([[:space:]]*)ssl_stapling([[:space:]]+on;)|\1ssl_stapling\3|' "${nginx_conf}"
        sed -i -E 's|^([[:space:]]*)#([[:space:]]*)ssl_stapling_verify([[:space:]]+on;)|\1ssl_stapling_verify\3|' "${nginx_conf}"
    fi

    if [[ "${need_reload}" == 'y' ]] && cmd_exists 'nginx' && systemctl -q is-active nginx; then
        nginx -t && systemctl -q reload nginx || _error "nginx.conf check failed after OCSP toggle"
    fi
}

# mkcp-legacy 首次出现在 v26.6.1；不能仅凭旧核心接受未知 JSON 字段而放行。
function require_mkcp_version() {
    if [[ "$1" =~ ^v?([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})($|[.-]) ]]; then
        local major="${BASH_REMATCH[1]}" minor="${BASH_REMATCH[2]}" patch="${BASH_REMATCH[3]}"
        if ((10#${major} > 26 || (10#${major} == 26 && (10#${minor} > 6 || (10#${minor} == 6 && 10#${patch} >= 1))))); then
            return 0
        fi
    fi
    _error "$(jq -r '.handler.xray.mkcp_version' <<<"${I18N_DATA}")"
}

function require_installed_mkcp_core() {
    local version
    read -r _ version _ <<<"$(xray version 2>/dev/null)"
    require_mkcp_version "${version}"
}

# 一次调用取出 ML-KEM-768 的配对参数；不输出工具的原始内容或错误。
function generate_mlkem_vless_pair() {
    local output
    output="$(LC_ALL=C xray vlessenc 2>/dev/null)" || return
    jq -Rsec '
        split("\n") as $lines
        | [$lines | to_entries[] | select(.value == "Authentication: ML-KEM-768, Post-Quantum") | .key] as $matches
        | select($matches | length == 1)
        | $matches[0] as $i
        | {
            decryption: ($lines[$i+1] | capture("^\"decryption\": \"(?<value>mlkem768x25519plus\\.native\\.600s\\.[A-Za-z0-9_-]{86})\"$").value),
            encryption: ($lines[$i+2] | capture("^\"encryption\": \"(?<value>mlkem768x25519plus\\.native\\.0rtt\\.[A-Za-z0-9_-]{1579})\"$").value)
        }
    ' <<<"${output}" 2>/dev/null
}

function sni_encryption_enabled() {
    jq -e '.xray.sni_encryption != null' <<<"${SCRIPT_CONFIG}" >/dev/null
}

function require_sni_encryption_disabled() {
    if sni_encryption_enabled; then
        _error "$(jq -r '.handler.sni.encryption_disable_first' <<<"${I18N_DATA}")"
    fi
}

function sni_encryption_path() {
    jq -er '.xray.sni_encryption.path | select(test("^/pq-[a-f0-9]{32}/$"))' <<<"${SCRIPT_CONFIG}" 2>/dev/null
}

function add_sni_encryption_inbound() {
    local socket_dir="$1" path listen mode=0600
    path="$(sni_encryption_path)" || return
    [[ "${socket_dir}" != '/dev/shm/nginx' ]] || mode=0666
    listen="${socket_dir}/to_xray_xhttp_pq.sock,${mode}"
    XRAY_CONFIG="$(printf '%s\n' "${XRAY_CONFIG}" "${SCRIPT_CONFIG}" | jq -es \
        --arg listen "${listen}" --arg path "${path}" '
        .[1].xray.sni_encryption as $state | .[0]
        | select($state.uuid | test("^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$"))
        | select($state.decryption | test("^mlkem768x25519plus\\.native\\.600s\\.[A-Za-z0-9_-]{86}$"))
        | select($state.encryption | test("^mlkem768x25519plus\\.native\\.0rtt\\.[A-Za-z0-9_-]{1579}$"))
        | select(all(.inbounds[]; .tag != "VLESS-XHTTP-SNI-PQ"
            and ((.listen // "" | split(",")[0]) != ($listen | split(",")[0]))
            and all(.settings.clients[]?; .id != $state.uuid)
            and ((.streamSettings.xhttpSettings.path // "" | sub("/$"; "") + "/") != $path)))
        | .inbounds += [{
            tag: "VLESS-XHTTP-SNI-PQ", listen: $listen, protocol: "vless",
            settings: {clients: [{id: $state.uuid, email: "vless@xhttp.sni.pq", level: 0}], decryption: $state.decryption},
            streamSettings: {network: "xhttp", xhttpSettings: {path: $path, mode: "auto"}},
            sniffing: {enabled: true, destOverride: ["http", "tls", "quic"]}
        }]' 2>/dev/null)"
}

function sni_encryption_location() {
    cat <<EOF_LOCATION
    # xray-script: managed SNI encryption
    location ^~ $1 {
        grpc_pass                  grpc://unix:$2/to_xray_xhttp_pq.sock;
        grpc_set_header Host       \$http_host;
        client_max_body_size       0;
        include                    nginxconfig.io/grpc.conf;
        grpc_set_header Early-Data \$ssl_early_data;
    }
EOF_LOCATION
}

# 仅在脚本 CDN server 的开头插入；兼容原模板及保留其开头的自定义站点。
# 移除时逐行核对原受管块，避免吞掉用户新增的指令。
function render_sni_encryption_site() (
    local site="$1" old_path="$2" new_path="$3" socket_dir="$4"
    local line expected site_fd
    exec {site_fd}<"${site}" || return
    IFS= read -r -u "${site_fd}" line && [[ "${line}" == '# xray_script' ]] || return 1
    IFS= read -r -u "${site_fd}" line && [[ "${line}" == 'server {' ]] || return 1
    if [[ -n "${old_path}" ]]; then
        while IFS= read -r expected; do
            IFS= read -r -u "${site_fd}" line && [[ "${line}" == "${expected}" ]] || return 1
        done < <(sni_encryption_location "${old_path}" "${socket_dir}")
    fi
    IFS= read -r -u "${site_fd}" line && [[ "${line}" == '    # h2' ]] || return 1
    local listen
    IFS= read -r -u "${site_fd}" listen && [[ "${listen}" =~ ^[[:blank:]]*listen[[:blank:]]+unix:/dev/shm/nginx/cdn_to_nginx\.sock[[:blank:]] ]] || return 1
    printf '# xray_script\nserver {\n'
    [[ -z "${new_path}" ]] || sni_encryption_location "${new_path}" "${socket_dir}" || return
    printf '%s\n' "${line}" "${listen}"
    cat <&"${site_fd}"
)

# 在目标所在目录原子替换，保留原所有者和权限（Xray 可能以非 root 身份运行）。
function replace_sni_encryption_file() {
    local source="$1" target="$2" temp
    temp="$(mktemp -- "${target%/*}/.sni-encryption.XXXXXXXX")" || return
    if cp -p -- "${source}" "${temp}" && mv -fT -- "${temp}" "${target}"; then
        return 0
    fi
    rm -f -- "${temp}"
    return 1
}

function finish_sni_encryption() {
    local status="$1" key restore_failed=0
    if (( status != 0 )); then
        for key in "${changed[@]}"; do
            replace_sni_encryption_file "${workdir}/${key}.bak" "${paths[${key}]}" || restore_failed=1
        done
        if (( restarted )); then
            systemctl -q restart xray || restore_failed=1
        fi
        if (( reloaded )); then
            systemctl -q reload nginx || restore_failed=1
        fi
        if (( restore_failed )); then
            printf '%s %s\n' "$(jq -r '.handler.sni.encryption_restore_failed' <<<"${I18N_DATA}")" "${workdir}" >&2
            return
        fi
        printf '%s\n' "$(jq -r '.handler.sni.encryption_failed' <<<"${I18N_DATA}")" >&2
    fi
    rm -rf -- "${workdir}"
}

function handler_sni_encryption() (
    local action="$1" lock_fd
    [[ "$action" == 'enable' || "$action" == 'disable' ]] || return 1
    # 与证书签发、续签和模板迁移互斥。
    if ! { exec {lock_fd}<"${NGINX_CONFIG_DIR}" && flock -n "${lock_fd}"; }; then
        _error "$(jq -r '.handler.nginx.migration_lock_failed' <<<"${I18N_DATA}")"
    fi
    SCRIPT_CONFIG="$(jq -e 'select((.xray.tag // "" | ascii_downcase) == "sni")' "${SCRIPT_CONFIG_PATH}")" ||
        _error "$(jq -r '.handler.sni.encryption_needs_sni' <<<"${I18N_DATA}")"
    local old_path='' path='' pair uuid token cdn socket_dir
    local xray_status=0 nginx_status=0
    if sni_encryption_enabled; then
        [[ "${action}" != 'enable' ]] || return 0
        old_path="$(sni_encryption_path)" || return
    else
        [[ "${action}" != 'disable' ]] || return 0
    fi
    cdn="$(jq -er '.nginx.cdn | select(test("^[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)+$"))' <<<"${SCRIPT_CONFIG}")" || return
    local site="${NGINX_CONFIG_DIR}/sites-available/${cdn}.conf"
    local enabled="${NGINX_CONFIG_DIR}/sites-enabled/${cdn}.conf"
    [[ -L "${enabled}" && "${enabled}" -ef "${site}" ]] ||
        _error "$(jq -r '.handler.sni.encryption_cdn_site' <<<"${I18N_DATA}")"
    local -A paths=([site]="${site}" [xray]="${XRAY_CONFIG_PATH}" [script]="${SCRIPT_CONFIG_PATH}")
    local key
    for key in site xray script; do
        [[ -f "${paths[${key}]}" && ! -L "${paths[${key}]}" ]] || return 1
    done
    systemctl -q is-active xray || xray_status=$?
    systemctl -q is-active nginx || nginx_status=$?
    if [[ "${action}" == 'enable' ]]; then
        (( xray_status == 0 && nginx_status == 0 )) ||
            _error "$(jq -r '.handler.sni.encryption_needs_sni' <<<"${I18N_DATA}")"
    else
        (( (xray_status == 0 || xray_status == 3) && (nginx_status == 0 || nginx_status == 3) )) || return 1
    fi

    local workdir restarted=0 reloaded=0
    local -a changed=()
    workdir="$(mktemp -d -- "${NGINX_CONFIG_DIR}/.sni-encryption.XXXXXXXX")" || return
    trap 'finish_sni_encryption "$?"' EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM
    for key in site xray script; do
        cp -p -- "${paths[${key}]}" "${workdir}/${key}.bak" &&
            cp -p -- "${workdir}/${key}.bak" "${workdir}/${key}.new" || return 1
    done
    [[ "$(jq -e . "${workdir}/script.bak")" == "${SCRIPT_CONFIG}" ]] || return 1
    socket_dir="$(get_sni_xray_socket_dir)" || return
    XRAY_CONFIG="$(jq -e . "${workdir}/xray.bak")" || return
    local socket="${socket_dir}/to_xray_xhttp_pq.sock"
    if [[ "${action}" == 'enable' ]]; then
        [[ ! -e "${socket}" && ! -L "${socket}" ]] ||
            _error "$(jq -r '.handler.sni.encryption_config' <<<"${I18N_DATA}")"
        pair="$(generate_mlkem_vless_pair)" || _error "$(jq -r '.handler.sni.encryption_keygen' <<<"${I18N_DATA}")"
        uuid="$(exec_generate '--uuid')" && token="$(exec_generate '--uuid')" || return
        path="/pq-${token//-/}/"
        SCRIPT_CONFIG="$(printf '%s\n' "${SCRIPT_CONFIG}" "${pair}" | jq -es --arg uuid "${uuid}" --arg path "${path}" '
            .[1] as $pair | .[0] | .xray.sni_encryption = ($pair + {uuid: $uuid, path: $path})
        ')" || return
        add_sni_encryption_inbound "${socket_dir}" || _error "$(jq -r '.handler.sni.encryption_config' <<<"${I18N_DATA}")"
    else
        SCRIPT_CONFIG="$(jq -e 'del(.xray.sni_encryption)' <<<"${SCRIPT_CONFIG}")" || return
        XRAY_CONFIG="$(jq -e 'del(.inbounds[] | select(.tag == "VLESS-XHTTP-SNI-PQ"))' <<<"${XRAY_CONFIG}")" || return
    fi
    xray_accepts_json "${XRAY_CONFIG}" || _error "$(jq -r '.handler.sni.encryption_config' <<<"${I18N_DATA}")"

    render_sni_encryption_site "${workdir}/site.bak" "${old_path}" "${path}" "${socket_dir}" >"${workdir}/site.new" ||
        _error "$(jq -r '.handler.sni.encryption_cdn_site' <<<"${I18N_DATA}")"
    printf '%s\n' "${XRAY_CONFIG}" >"${workdir}/xray.new" &&
        printf '%s\n' "${SCRIPT_CONFIG}" >"${workdir}/script.new" && chmod go-rwx "${workdir}/script.new" || return 1

    for key in site xray script; do
        [[ ! -L "${paths[${key}]}" ]] && cmp -s -- "${workdir}/${key}.bak" "${paths[${key}]}" || return 1
    done
    changed+=(site)
    replace_sni_encryption_file "${workdir}/site.new" "${site}" || return
    nginx -t -c "${NGINX_CONFIG_DIR}/nginx.conf" || return
    changed+=(xray)
    replace_sni_encryption_file "${workdir}/xray.new" "${XRAY_CONFIG_PATH}" || return
    if (( xray_status == 0 )); then
        restarted=1
        systemctl -q restart xray || return
        if [[ "${action}" == 'enable' ]]; then
            # Type=simple 的 systemd 服务可能在 Unix 监听就绪前返回成功。
            local attempt
            for ((attempt=0; attempt<50; attempt++)); do
                [[ ! -S "${socket}" ]] || break
                sleep 0.1
            done
            [[ -S "${socket}" ]] && systemctl -q is-active xray || return 1
        fi
    fi
    if (( nginx_status == 0 )); then
        reloaded=1
        systemctl -q reload nginx || return
    fi
    changed+=(script)
    replace_sni_encryption_file "${workdir}/script.new" "${SCRIPT_CONFIG_PATH}" || return
    jq -r --arg action "${action}" '.handler.sni["encryption_" + $action + "d"]' <<<"${I18N_DATA}" >&2
)

# 在内存中准备新配置。mKCP 需在通过核心校验后才写入配置。
function handler_script_config() {
    # 打印绿色的配置更新提示
    echo -e "${GREEN}[$(echo "$I18N_DATA" | jq -r '.title.config')]${NC} $(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.script.config_update")" >&2
    SCRIPT_CONFIG="$(reset_json_fields "${SCRIPT_CONFIG}" 'xray' 'version' 'warp' 'rules' | jq -e 'del(.xray.kcp_vless, .xray.sni_encryption)')" || return
    # 从 CONFIG_DATA 或生成器获取配置值
    # 获取配置标签
    local CONFIG_TAG="${1:-${CONFIG_DATA['tag']}}"
    # 获取规则状态
    local XRAY_RULES_STATUS="${CONFIG_DATA['rules']}"
    # 获取 block bt 状态
    local XRAY_RULES_BT="${CONFIG_DATA['block-bt']}"
    # 获取 block cn 状态
    local XRAY_RULES_CN="${CONFIG_DATA['block-cn']}"
    # 获取 block ad 状态
    local XRAY_RULES_AD="${CONFIG_DATA['block-ad']}"
    # 获取端口，默认 443
    local XRAY_PORT="${CONFIG_DATA['port']:-443}"
    # 获取或生成 UUID
    local XRAY_UUID="$(exec_generate '--uuid' ${CONFIG_DATA['uuid']})"
    # 获取或生成 Fallback UUID
    local FALLBACK_UUID="${CONFIG_DATA['fallback']:-$(exec_generate '--uuid')}"
    # 获取或生成 Trojan 密码
    local TROJAN_PASSWORD="${CONFIG_DATA['password']:-$(exec_generate '--password')}"
    # 获取或生成 mKCP Seed
    local KCP_SEED="${CONFIG_DATA['seed']:-$(exec_generate '--password')}"
    # 获取或生成 XHTTP 路径
    local XHTTP_PATH="${CONFIG_DATA['path']:-$(exec_generate '--path')}"
    # 获取或生成目标域名
    local TARGET_DOMAIN="${CONFIG_DATA['target']:-$(exec_generate '--target')}"
    local TARGET_PORT="${CONFIG_DATA['target_port']:-443}"
    # 生成服务器名称列表
    local SERVER_NAMES
    if [[ "${CONFIG_TAG,,}" != 'mkcp' ]]; then
        SERVER_NAMES="$(exec_generate '--server-names' "${TARGET_DOMAIN}")"
    fi
    # 获取 CDN 域名
    local CDN_DOMAIN="${CONFIG_DATA['cdn']}"
    # 获取或生成 Short IDs
    local SHORT_IDS="$(exec_generate '--short-ids' ${CONFIG_DATA['short_ids']:-'8 8'})"
    # 获取 CA 邮箱
    local CA_EMAIL="${CONFIG_DATA['email']}"
    # 更新脚本配置中的规则状态
    SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg reset "${XRAY_RULES_STATUS,,}" ' if $reset != "n" then .xray.rules.reset = 1 else .xray.rules.reset = 0 end ')"
    # 更新脚本配置中的 block bt 状态
    SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg bt "${XRAY_RULES_BT,,}" ' if $bt != "n" then .xray.rules.bt = 1 else .xray.rules.bt = 0 end ')"
    # 更新脚本配置中的 block cn 状态
    SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg cn "${XRAY_RULES_CN,,}" ' if $cn != "n" then .xray.rules.cn = 1 else .xray.rules.cn = 0 end ')"
    # 更新脚本配置中的 block ad 状态
    SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg ad "${XRAY_RULES_AD,,}" ' if $ad != "n" then .xray.rules.ad = 1 else .xray.rules.ad = 0 end ')"
    # 根据配置标签更新特定字段
    case "${CONFIG_TAG,,}" in
    trojan)
        # 更新 Trojan 密码
        SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg password "${TROJAN_PASSWORD}" '.xray.trojan = $password')"
        ;;
    mkcp | vision | xhttp | fallback | sni)
        # 更新 UUID
        SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg uuid "${XRAY_UUID}" '.xray.uuid = $uuid')"
        ;;
    esac
    # 根据配置标签更新特定字段 (第二部分)
    case "${CONFIG_TAG,,}" in
    fallback)
        # 更新 Fallback UUID
        SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg uuid "${FALLBACK_UUID}" '.xray.fallback = $uuid')"
        ;;
    mkcp)
        local vless_pair
        require_installed_mkcp_core
        vless_pair="$(generate_mlkem_vless_pair)" || _error "$(jq -r '.handler.xray.mkcp_keygen_failed' <<<"${I18N_DATA}")"
        XRAY_PORT="${CONFIG_DATA['port']:-$(exec_generate '--port')}"
        SCRIPT_CONFIG="$(printf '%s\n' "${SCRIPT_CONFIG}" "${vless_pair}" | jq -es --arg seed "${KCP_SEED}" '
            .[1] as $pair | .[0] | .xray.kcp = $seed | .xray.kcp_vless = $pair
        ')" || return
        ;;
    sni)
        # 更新 Fallback UUID
        SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg uuid "${FALLBACK_UUID}" '.xray.fallback = $uuid')"
        # 为 SNI 更新 CA 邮箱、域名和 CDN
        [[ -n "${CA_EMAIL}" ]] && SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg ca "${CA_EMAIL}" '.nginx.ca = $ca')"
        SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg domain "${TARGET_DOMAIN}" '.nginx.domain = $domain')"
        SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg cdn "${CDN_DOMAIN}" '.nginx.cdn = $cdn')"
        ;;
    esac
    # 根据配置标签更新特定字段 (第三部分)
    case "${CONFIG_TAG,,}" in
    xhttp | trojan | fallback | sni)
        # 更新路径
        SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg path "${XHTTP_PATH}" '.xray.path = $path')"
        ;;
    esac
    # 根据配置标签更新特定字段 (第四部分)
    case "${CONFIG_TAG,,}" in
    vision | xhttp | trojan | fallback | sni)
        # 分别保存目标域名和端口，避免在 serverNames 中引入端口。
        SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg target "${TARGET_DOMAIN}" --argjson port "${TARGET_PORT}" '.xray.target = $target | .xray.target_port = $port')"
        SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --argjson serverNames "${SERVER_NAMES}" '.xray.serverNames = $serverNames')"
        SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --argjson shortIds "${SHORT_IDS}" '.xray.shortIds = $shortIds')"
        ;;
    esac
    # 更新配置标签和端口
    SCRIPT_CONFIG="$(jq -e --arg tag "${CONFIG_TAG}" --argjson port "${XRAY_PORT}" '.xray.tag = $tag | .xray.port = $port' <<<"${SCRIPT_CONFIG}")"
}

# =============================================================================
# 函数名称: handler_x25519_config
# 功能描述: 处理并更新脚本配置文件 (config.json)。
#           1. 获取 X25519 密钥对。
#           2. 将 X25519 密钥对写入 SCRIPT_CONFIG_PATH 文件。
# 参数: 无
# 返回值: 无 (直接修改 SCRIPT_CONFIG 全局变量和 SCRIPT_CONFIG_PATH 文件)
# =============================================================================
function handler_x25519_config() {
    # 打印绿色的配置更新提示
    echo -e "${GREEN}[$(echo "$I18N_DATA" | jq -r '.title.config')]${NC} $(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.script.config_update")" >&2
    # 生成 X25519 密钥对
    local X25519="$(exec_generate '--x25519')"
    # 提取私钥
    local PRIVATE_KEY="$(echo "${X25519}" | awk -F, '{print $1}')"
    # 提取公钥
    local PUBLIC_KEY="$(echo "${X25519}" | awk -F, '{print $2}')"
    # 提取 Hash32
    local HASH32="$(echo "${X25519}" | awk -F, '{print $3}')"
    # 输出显示 x25519 密钥对
    echo -e "${GREEN}[Private Key]${NC} "${PRIVATE_KEY}"" >&2
    echo -e "${GREEN}[Public Key]${NC} "${PUBLIC_KEY}"" >&2
    echo -e "${GREEN}[Hash32]${NC} "${HASH32}"" >&2
    # 更新脚本配置中的私钥和公钥，以及哈希值
    SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg privateKey "${PRIVATE_KEY}" '.xray.privateKey = $privateKey')"
    SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg publicKey "${PUBLIC_KEY}" '.xray.publicKey = $publicKey')"
    SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg hash32 "${HASH32}" '.xray.hash32 = $hash32')"
    # 将更新后的脚本配置写入文件
    echo "${SCRIPT_CONFIG}" >"${SCRIPT_CONFIG_PATH}" && sleep 2
}

# =============================================================================
# 函数名称: handler_xray_config
# 功能描述: 处理并更新 Xray 核心配置文件 (/usr/local/etc/xray/config.json)。
#           1. 打印配置更新提示。
#           2. 从脚本配置中读取各项参数。
#           3. 加载对应配置标签的模板文件。
#           4. 根据配置标签和参数替换模板中的占位符。
#           5. 处理路由规则 (保留当前规则或重置并添加默认规则)。
#           6. 将更新后的配置写回 XRAY_CONFIG_PATH 和 SCRIPT_CONFIG_PATH 文件。
# 参数:
#   $1: previous_tag - 显式重配 mKCP 前的配置类型；由 SNI 切换时停用 Web 服务。
# 返回值: 无 (直接修改 XRAY_CONFIG 全局变量和 XRAY_CONFIG_PATH/SCRIPT_CONFIG_PATH 文件)
# =============================================================================
function handler_xray_config() {
    # 打印绿色的 Xray 配置更新提示
    echo -e "${GREEN}[$(echo "$I18N_DATA" | jq -r '.title.config')]${NC} $(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.xray.config_update")" >&2
    # 从脚本配置中读取各项参数
    local CONFIG_TAG="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.tag')"                # 获取配置标签
    local XRAY_PORT="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.port')"                # 获取端口
    local XRAY_UUID="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.uuid')"                # 获取 UUID
    local FALLBACK_UUID="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.fallback')"        # 获取 Fallback UUID
    local TROJAN_PASSWORD="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.trojan')"        # 获取 Trojan 密码
    local KCP_SEED="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.kcp')"                  # 获取 mKCP Seed
    local TARGET_DOMAIN="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.target')"          # 获取目标域名
    local TARGET_PORT="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.target_port // 443')" # 旧配置默认使用 443
    local SERVER_NAMES="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.serverNames')"      # 获取服务器名称
    local PRIVATE_KEY="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.privateKey')"        # 获取私钥
    local SHORT_IDS="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.shortIds')"            # 获取 Short IDs
    local XHTTP_PATH="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.path')"               # 获取路径
    local XRAY_RULES_STATUS="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.rules.reset')" # 获取规则状态
    local XRAY_RULES_BT="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.rules.bt')"        # 获取 bt 规则状态
    local XRAY_RULES_CN="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.rules.cn')"        # 获取 cn 规则状态
    local XRAY_RULES_AD="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.rules.ad')"        # 获取 ad 规则状态
    local XRAY_RULES="$(echo "${SCRIPT_CONFIG}" | jq -r '.rules')"                   # 获取路由规则
    local WARP_STATUS="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.warp')"              # 获取 WARP 状态
    local xray_socket_dir=''
    local mkcp_encrypted='n'
    # 加载对应配置标签的 Xray 配置模板
    XRAY_CONFIG="$(jq '.' "${SCRIPT_XRAY_DIR}/${CONFIG_TAG}.json")" || return
    # 如果配置标签不是 sni，则更新端口
    if [[ "${CONFIG_TAG,,}" != 'sni' ]]; then
        XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --argjson port "${XRAY_PORT}" '.inbounds[1].port = $port')"
    fi
    # 根据配置标签更新特定字段 (第一部分)
    case "${CONFIG_TAG,,}" in
    mkcp | vision | xhttp | fallback | sni)
        # 更新客户端 UUID
        XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --arg uuid "${XRAY_UUID}" '.inbounds[1].settings.clients[0].id = $uuid')"
        ;;
    trojan)
        # 更新 Trojan 客户端密码
        XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --arg password "${TROJAN_PASSWORD}" '.inbounds[1].settings.clients[0].password = $password')"
        ;;
    esac
    # 根据配置标签更新特定字段 (第二部分)
    case "${CONFIG_TAG,,}" in
    mkcp)
        if jq -e '.xray | has("kcp_vless")' <<<"${SCRIPT_CONFIG}" >/dev/null; then
            require_installed_mkcp_core
            mkcp_encrypted='y'
            XRAY_CONFIG="$(printf '%s\n' "${XRAY_CONFIG}" "${SCRIPT_CONFIG}" | jq -es '
                .[1].xray as $state
                | $state.kcp_vless as $pair
                | select($state.kcp | type == "string" and length > 0)
                | select([$pair.decryption, $pair.encryption] | all(type == "string" and startswith("mlkem768x25519plus.")))
                | .[0].inbounds[1] |= (
                    .settings.decryption = $pair.decryption
                    | .streamSettings.finalmask.udp = [{type: "mkcp-legacy", settings: {value: $state.kcp}}]
                )
                | .[0]
            ' 2>/dev/null)" || _error "$(jq -r '.handler.xray.mkcp_config_failed' <<<"${I18N_DATA}")"
        else
            # 不自动迁移现有 mKCP 配置。
            XRAY_CONFIG="$(jq --arg seed "${KCP_SEED}" '.inbounds[1].streamSettings.kcpSettings.seed = $seed' <<<"${XRAY_CONFIG}")" || return
        fi
        ;;
    vision | xhttp | trojan | fallback | sni)
        # 如果不是 sni 配置，更新 Reality 目标
        if [[ "${CONFIG_TAG,,}" != 'sni' ]]; then
            XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --arg target "${TARGET_DOMAIN}:${TARGET_PORT}" '.inbounds[1].streamSettings.realitySettings.target = $target')"
        fi
        # 更新 Reality 服务器名称、私钥和 Short IDs
        XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --argjson serverNames "${SERVER_NAMES}" '.inbounds[1].streamSettings.realitySettings.serverNames = $serverNames')"
        XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --arg privateKey "${PRIVATE_KEY}" '.inbounds[1].streamSettings.realitySettings.privateKey = $privateKey')"
        XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --argjson shortIds "${SHORT_IDS}" '.inbounds[1].streamSettings.realitySettings.shortIds = $shortIds')"
        ;;
    esac
    # 根据配置标签更新特定字段 (第三部分)
    case "${CONFIG_TAG,,}" in
    xhttp | trojan)
        # 更新 XHTTP 路径
        XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --arg path "${XHTTP_PATH}" '.inbounds[1].streamSettings.xhttpSettings.path = $path')"
        ;;
    fallback | sni)
        # 更新 Fallback 客户端 UUID 和 XHTTP 路径
        XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --arg uuid "${FALLBACK_UUID}" '.inbounds[2].settings.clients[0].id = $uuid')"
        XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --arg path "${XHTTP_PATH}" '.inbounds[2].streamSettings.xhttpSettings.path = $path')"
        ;;
    esac
    if [[ "${CONFIG_TAG,,}" == 'sni' ]]; then
        xray_socket_dir="$(get_sni_xray_socket_dir)"
        if [[ "${xray_socket_dir}" == '/dev/shm/nginx' ]]; then
            XRAY_CONFIG="$(jq '
                .inbounds[1].listen = "/dev/shm/nginx/nginx_to_xray_vision.sock,0666"
                | .inbounds[1].settings.fallbacks[0].dest = "/dev/shm/nginx/to_xray_xhttp.sock"
                | .inbounds[2].listen = "/dev/shm/nginx/to_xray_xhttp.sock,0666"
            ' <<< "${XRAY_CONFIG}")" || return
        fi
    fi
    # 处理路由规则
    case "${XRAY_RULES_STATUS}" in
    0)
        # 保留当前路由规则
        XRAY_CONFIG="$(echo "${XRAY_CONFIG}" | jq --argjson rules "${XRAY_RULES}" '.routing.rules = $rules')"
        ;;
    1)
        # 重置并添加默认路由规则
        if [[ "${XRAY_RULES_BT}" -eq 1 ]]; then
            add_rule "bt" "protocol" "bittorrent" "block" 1 || return
        fi
        if [[ "${XRAY_RULES_CN}" -eq 1 ]]; then
            add_rule "cn-ip" "ip" "geoip:cn" "block" "after" "private-ip" || return
        fi
        if [[ "${XRAY_RULES_AD}" -eq 1 ]]; then
            add_rule "ad-domain" "domain" "geosite:category-ads-all" "block" || return
        fi
        ;;
    esac
    # 处理 WARP 状态
    if [[ ${WARP_STATUS} -eq 1 ]]; then
        add_warp_outbound || return
    fi
    if [[ "${mkcp_encrypted}" == 'y' ]]; then
        xray_accepts_json "${XRAY_CONFIG}" \
            || _error "$(jq -r '.handler.xray.mkcp_config_failed' <<<"${I18N_DATA}")"
        if [[ "${1:-}" == 'sni' ]]; then
            handler_sni_config || return
        fi
    elif [[ "${CONFIG_TAG,,}" == 'sni' ]] && sni_encryption_enabled; then
        if ! add_sni_encryption_inbound "${xray_socket_dir}" || ! xray_accepts_json "${XRAY_CONFIG}"; then
            _error "$(jq -r '.handler.sni.encryption_config' <<<"${I18N_DATA}")"
        fi
    elif [[ ${WARP_STATUS} -eq 1 ]]; then
        validate_warp_xray_config || return
    fi
    # 获取更新后的路由规则
    XRAY_RULES="$(echo "${XRAY_CONFIG}" | jq '.routing.rules')"
    # 更新脚本配置中的路由规则
    SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --argjson rules "${XRAY_RULES}" '.rules = $rules')"
    # 将更新后的脚本配置和 Xray 配置写入文件
    configure_xray_sni_runtime "${xray_socket_dir}" || return
    persist_script_config || return
    echo "${XRAY_CONFIG}" >"${XRAY_CONFIG_PATH}" && sleep 2
}

# =============================================================================
# 函数名称: handler_read_xray_config
# 功能描述: 读取 Xray 配置所需的用户输入。
#           1. 验证配置标签的有效性。
#           2. 根据脚本配置决定是否需要读取规则相关输入。
#           3. 根据配置标签读取对应的各项配置参数。
# 参数:
#   $1: CONFIG_TAG - 配置标签 (例如 Vision, XHTTP, SNI 等)
# 返回值: 无 (直接修改 CONFIG_DATA 全局关联数组)
# 退出码: 如果配置标签无效，则退出脚本 (exit 1)
# =============================================================================
function handler_read_xray_config() {
    local CONFIG_TAG="${1}" # 获取配置标签
    # 验证配置标签的有效性，无效则退出
    if ! exec_check '--tag' "${CONFIG_TAG}"; then
        exit 1
    fi
    # 将配置标签存储到 CONFIG_DATA
    CONFIG_DATA['tag']="${CONFIG_TAG}"
    # 检查脚本配置中的规则状态，如果是 current 或 reset 则读取规则输入
    if echo "${SCRIPT_CONFIG}" | jq -r '.xray.rules.reset' | grep -Eq '^(0|1)$'; then
        exec_read 'rules'
    fi
    # 如果规则状态不是 'n'，则读取阻止选项
    if [[ "${CONFIG_DATA['rules'],,}" != 'n' ]]; then
        exec_read 'block-bt'
        exec_read 'block-cn'
        exec_read 'block-ad'
    fi
    # 读取端口
    exec_read 'port'
    # 根据配置标签读取特定参数 (第一部分)
    case "${CONFIG_TAG,,}" in
    trojan) exec_read 'password' ;;                             # 读取 Trojan 密码
    mkcp | vision | xhttp | fallback | sni) exec_read 'uuid' ;; # 读取 UUID
    esac
    # 根据配置标签读取特定参数 (第二部分)
    case "${CONFIG_TAG,,}" in
    fallback | sni) exec_read 'fallback' ;; # 读取 Fallback UUID
    mkcp) exec_read 'seed' ;;               # 读取 mKCP Seed
    esac
    # 根据配置标签读取特定参数 (第三部分)
    case "${CONFIG_TAG,,}" in
    vision | xhttp | trojan | fallback) exec_read 'target' ;; # 读取目标域名
    sni)
        # 为 SNI 配置读取域名和 CDN
        local CA_EMAIL="$(echo "${SCRIPT_CONFIG}" | jq -r '.nginx.ca')"
        # 如果 CA 邮箱为空，则读取邮箱
        [[ -z "${CA_EMAIL}" ]] && exec_read 'email'
        exec_read 'domain' # 读取域名
        exec_read 'cdn' "${CONFIG_DATA['domain']}" # 不得与本次输入的 REALITY 域名相同
        ;;
    esac
    # 根据配置标签读取特定参数 (第四部分)
    case "${CONFIG_TAG,,}" in
    vision | xhttp | trojan | fallback | sni) exec_read 'short' ;; # 读取 Short IDs
    esac
    # 根据配置标签读取特定参数 (第五部分)
    case "${CONFIG_TAG,,}" in
    xhttp | trojan | fallback | sni) exec_read 'path' ;; # 读取路径
    esac
}

# =============================================================================
# 函数名称: handler_sni_config
# 功能描述: 处理 SNI 配置相关的特殊操作。
#           1. 根据当前配置标签决定是否需要停止相关服务。
#           2. 如果是 SNI 配置，则配置 Nginx 站点和证书。
# 参数: 无
# 返回值: 无 (通过调用其他函数执行操作)
# =============================================================================
function handler_sni_config() {
    # 从脚本配置中读取当前配置标签
    local CONFIG_TAG="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.tag')"
    # 根据当前配置标签执行不同操作
    case "${CONFIG_TAG,,}" in
    mkcp | vision | xhttp | trojan | fallback)
        # 对于非 SNI 配置，停止 Cloudreve 和 Nginx 服务
        handler_cloudreve_v3 'stop'
        handler_cloudreve_v4 'stop'
        handler_nginx_stop || true # Nginx 可能未安装或已停用
        ;;
    sni)
        # 为域名和 CDN 配置 Nginx 和 SSL
        handler_change_domain 'domain' 'n' || return
        handler_change_domain 'cdn' 'n' || return
        if (( $(echo "${SCRIPT_CONFIG}" | jq -r '.nginx.custom_sites // [] | length') > 0 )); then
            echo -e "${GREEN}[$(echo "$I18N_DATA" | jq -r '.title.info')]${NC} $(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.custom_sites.syncing")" >&2
            sync_custom_sites_config "${SCRIPT_CONFIG}" || _error "failed to sync custom sites"
            rebuild_stream_config "${SCRIPT_CONFIG}"
        fi
        ;;
    esac
}

function handler_check_sni_ports() {
    if ! exec_check '--sni-ports'; then
        _error "$(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.sni.port_guard_fail")"
    fi
}

function handler_custom_site_list() {
    show_custom_sites_list
}

function handler_custom_site_add() {
    local domain=''
    local proxy_target=''
    local scheme=''
    local host=''
    local port=''
    local updated_script_config=''
    local conf_path=''
    local link_path=''
    local stream_backup="${SCRIPT_CONFIG_DIR}/stream.conf.custom-sites.bak"

    exec_read 'custom-domain'
    exec_read 'proxy-target'

    domain="${CONFIG_DATA['custom-domain']}"
    proxy_target="${CONFIG_DATA['proxy-target']}"
    IFS=$'\t' read -r scheme host port <<<"$(parse_proxy_target "${proxy_target}")" || _error "failed to parse proxy target"

    updated_script_config="$(echo "${SCRIPT_CONFIG}" | jq \
        --arg domain "${domain}" \
        --arg scheme "${scheme}" \
        --arg host "${host}" \
        --argjson port "${port}" \
        '.nginx.custom_sites = ((.nginx.custom_sites // []) + [{"domain": $domain, "scheme": $scheme, "host": $host, "port": $port}])')"

    conf_path="${NGINX_CONFIG_DIR}/sites-available/${domain}.conf"
    link_path="${NGINX_CONFIG_DIR}/sites-enabled/${domain}.conf"
    [[ -f "${NGINX_CONFIG_DIR}/modules-enabled/stream.conf" ]] && cp -f "${NGINX_CONFIG_DIR}/modules-enabled/stream.conf" "${stream_backup}"

    exec_ssl '--issue' "--domain=${domain}" || _error "failed to issue certificate for ${domain}"
    if ! render_custom_site_config "${domain}" "${scheme}" "${host}" "${port}" "${conf_path}"; then
        rollback_stream_config_backup "${stream_backup}"
        exec_ssl '--stop-renew' "--domain=${domain}" || true
        _error "failed to render custom site config"
    fi
    if ! ln -sf "${conf_path}" "${link_path}"; then
        rm -f "${conf_path}"
        rollback_stream_config_backup "${stream_backup}"
        exec_ssl '--stop-renew' "--domain=${domain}" || true
        _error "failed to enable custom site config"
    fi
    rebuild_stream_config "${updated_script_config}"

    if ! test_and_reload_nginx; then
        rm -f "${conf_path}" "${link_path}"
        rollback_stream_config_backup "${stream_backup}"
        exec_ssl '--stop-renew' "--domain=${domain}" || true
        test_and_reload_nginx || true
        _error "failed to apply custom site ${domain}"
    fi

    rm -f "${stream_backup}"
    SCRIPT_CONFIG="${updated_script_config}"
    persist_script_config
    echo -e "${GREEN}[$(echo "$I18N_DATA" | jq -r '.title.info')]${NC} $(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.custom_sites.added")${domain}" >&2
}

function handler_custom_site_update() {
    local custom_site_count="$(get_custom_sites_count)"
    local site_index=''
    local current_site=''
    local old_domain=''
    local old_scheme=''
    local old_host=''
    local old_port=''
    local old_proxy_target=''
    local new_domain=''
    local new_proxy_target=''
    local new_scheme=''
    local new_host=''
    local new_port=''
    local updated_script_config=''
    local old_conf_path=''
    local new_conf_path=''
    local old_link_path=''
    local new_link_path=''
    local old_conf_backup=''
    local stream_backup="${SCRIPT_CONFIG_DIR}/stream.conf.custom-sites.bak"

    show_custom_sites_list
    ((custom_site_count > 0)) || return 0
    CONFIG_DATA['site-count']="${custom_site_count}"
    exec_read 'site-index'
    site_index="${CONFIG_DATA['site-index']}"
    current_site="$(get_custom_site_json_by_index "${site_index}")"

    old_domain="$(echo "${current_site}" | jq -r '.domain')"
    old_scheme="$(echo "${current_site}" | jq -r '.scheme')"
    old_host="$(echo "${current_site}" | jq -r '.host')"
    old_port="$(echo "${current_site}" | jq -r '.port')"
    old_proxy_target="${old_scheme}://${old_host}:${old_port}"

    new_domain="$(read_custom_site_domain_update "${old_domain}")"
    new_proxy_target="$(read_custom_site_proxy_target_update "${old_proxy_target}")"
    IFS=$'\t' read -r new_scheme new_host new_port <<<"$(parse_proxy_target "${new_proxy_target}")" || _error "failed to parse proxy target"

    updated_script_config="$(echo "${SCRIPT_CONFIG}" | jq \
        --argjson idx "$((site_index - 1))" \
        --arg domain "${new_domain}" \
        --arg scheme "${new_scheme}" \
        --arg host "${new_host}" \
        --argjson port "${new_port}" \
        '.nginx.custom_sites[$idx] = {"domain": $domain, "scheme": $scheme, "host": $host, "port": $port}')"

    old_conf_path="${NGINX_CONFIG_DIR}/sites-available/${old_domain}.conf"
    new_conf_path="${NGINX_CONFIG_DIR}/sites-available/${new_domain}.conf"
    old_link_path="${NGINX_CONFIG_DIR}/sites-enabled/${old_domain}.conf"
    new_link_path="${NGINX_CONFIG_DIR}/sites-enabled/${new_domain}.conf"
    old_conf_backup="${SCRIPT_CONFIG_DIR}/${old_domain}.custom-site.bak.conf"
    [[ -f "${old_conf_path}" ]] && cp -f "${old_conf_path}" "${old_conf_backup}"
    [[ -f "${NGINX_CONFIG_DIR}/modules-enabled/stream.conf" ]] && cp -f "${NGINX_CONFIG_DIR}/modules-enabled/stream.conf" "${stream_backup}"

    if [[ "${new_domain}" == "${old_domain}" ]]; then
        [[ "${new_proxy_target}" != "${old_proxy_target}" ]] && echo -e "${GREEN}[$(echo "$I18N_DATA" | jq -r '.title.info')]${NC} $(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.custom_sites.upstream_only")" >&2
        if ! render_custom_site_config "${new_domain}" "${new_scheme}" "${new_host}" "${new_port}" "${new_conf_path}"; then
            [[ -f "${old_conf_backup}" ]] && mv -f "${old_conf_backup}" "${old_conf_path}"
            rollback_stream_config_backup "${stream_backup}"
            _error "failed to render custom site config"
        fi
        if ! ln -sf "${new_conf_path}" "${new_link_path}"; then
            [[ -f "${old_conf_backup}" ]] && mv -f "${old_conf_backup}" "${old_conf_path}"
            rollback_stream_config_backup "${stream_backup}"
            _error "failed to enable custom site config"
        fi
        rebuild_stream_config "${updated_script_config}"

        if ! test_and_reload_nginx; then
            [[ -f "${old_conf_backup}" ]] && mv -f "${old_conf_backup}" "${old_conf_path}"
            ln -sf "${old_conf_path}" "${old_link_path}" || true
            rollback_stream_config_backup "${stream_backup}"
            test_and_reload_nginx || true
            _error "failed to update custom site ${old_domain}"
        fi
    else
        exec_ssl '--issue' "--domain=${new_domain}" || _error "failed to issue certificate for ${new_domain}"
        if ! render_custom_site_config "${new_domain}" "${new_scheme}" "${new_host}" "${new_port}" "${new_conf_path}"; then
            rollback_stream_config_backup "${stream_backup}"
            exec_ssl '--stop-renew' "--domain=${new_domain}" || true
            _error "failed to render custom site config"
        fi
        if ! ln -sf "${new_conf_path}" "${new_link_path}"; then
            rm -f "${new_conf_path}"
            rollback_stream_config_backup "${stream_backup}"
            exec_ssl '--stop-renew' "--domain=${new_domain}" || true
            _error "failed to enable custom site config"
        fi
        rm -f "${old_conf_path}" "${old_link_path}"
        rebuild_stream_config "${updated_script_config}"

        if ! test_and_reload_nginx; then
            rm -f "${new_conf_path}" "${new_link_path}"
            [[ -f "${old_conf_backup}" ]] && mv -f "${old_conf_backup}" "${old_conf_path}"
            ln -sf "${old_conf_path}" "${old_link_path}" || true
            rollback_stream_config_backup "${stream_backup}"
            exec_ssl '--stop-renew' "--domain=${new_domain}" || true
            test_and_reload_nginx || true
            _error "failed to switch custom site domain ${old_domain} -> ${new_domain}"
        fi
        exec_ssl '--stop-renew' "--domain=${old_domain}" || true
    fi

    rm -f "${old_conf_backup}" "${stream_backup}"
    SCRIPT_CONFIG="${updated_script_config}"
    persist_script_config
    echo -e "${GREEN}[$(echo "$I18N_DATA" | jq -r '.title.info')]${NC} $(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.custom_sites.updated")${new_domain}" >&2
}

function handler_custom_site_delete() {
    local custom_site_count="$(get_custom_sites_count)"
    local site_index=''
    local current_site=''
    local domain=''
    local conf_path=''
    local link_path=''
    local conf_backup=''
    local stream_backup="${SCRIPT_CONFIG_DIR}/stream.conf.custom-sites.bak"
    local updated_script_config=''

    show_custom_sites_list
    ((custom_site_count > 0)) || return 0
    CONFIG_DATA['site-count']="${custom_site_count}"
    exec_read 'site-index'
    site_index="${CONFIG_DATA['site-index']}"
    current_site="$(get_custom_site_json_by_index "${site_index}")"
    domain="$(echo "${current_site}" | jq -r '.domain')"
    conf_path="${NGINX_CONFIG_DIR}/sites-available/${domain}.conf"
    link_path="${NGINX_CONFIG_DIR}/sites-enabled/${domain}.conf"
    conf_backup="${SCRIPT_CONFIG_DIR}/${domain}.custom-site.bak.conf"

    updated_script_config="$(echo "${SCRIPT_CONFIG}" | jq --argjson idx "$((site_index - 1))" 'del(.nginx.custom_sites[$idx])')"
    [[ -f "${conf_path}" ]] && cp -f "${conf_path}" "${conf_backup}"
    [[ -f "${NGINX_CONFIG_DIR}/modules-enabled/stream.conf" ]] && cp -f "${NGINX_CONFIG_DIR}/modules-enabled/stream.conf" "${stream_backup}"

    rm -f "${conf_path}" "${link_path}"
    rebuild_stream_config "${updated_script_config}"

    if ! test_and_reload_nginx; then
        [[ -f "${conf_backup}" ]] && mv -f "${conf_backup}" "${conf_path}"
        ln -sf "${conf_path}" "${link_path}" || true
        rollback_stream_config_backup "${stream_backup}"
        test_and_reload_nginx || true
        _error "failed to delete custom site ${domain}"
    fi

    rm -f "${conf_backup}" "${stream_backup}"
    SCRIPT_CONFIG="${updated_script_config}"
    persist_script_config
    exec_ssl '--stop-renew' "--domain=${domain}" || true
    echo -e "${GREEN}[$(echo "$I18N_DATA" | jq -r '.title.info')]${NC} $(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.custom_sites.deleted")${domain}" >&2
}

function handler_custom_sites() {
    case "${1}" in
    list) handler_custom_site_list ;;
    add) handler_custom_site_add ;;
    update) handler_custom_site_update ;;
    delete) handler_custom_site_delete ;;
    *) _error "unsupported custom site action: ${1}" ;;
    esac
}

# =============================================================================
# 函数名称: resolve_xray_version
# 功能描述: 解析 Xray 版本，不修改脚本配置。
# 参数:
#   $1: xray_version - "latest"、"release"、"custom" 或具体版本号
# =============================================================================
function resolve_xray_version() {
    local requested_version="$1"
    local response version
    case "${requested_version,,}" in
    latest)
        response="$(curl -fsSL https://api.github.com/repos/XTLS/Xray-core/releases)" || return
        version="$(jq -er '.[0].tag_name' <<<"${response}")" || return
        ;;
    release)
        response="$(curl -fsSL https://api.github.com/repos/XTLS/Xray-core/releases/latest)" || return
        version="$(jq -er '.tag_name' <<<"${response}")" || return
        ;;
    custom)
        exec_read 'version' || return
        version="${CONFIG_DATA['version']}"
        ;;
    *) version="${requested_version}" ;;
    esac
    [[ "${version}" =~ ^v?[0-9]+\.[0-9]+\.[0-9]+([.-][[:alnum:]]+)*$ ]] || return 1
    printf '%s\n' "v${version#v}"
}

# =============================================================================
# 函数名称: handler_change_xray_port
# 功能描述: 修改 Xray 端口配置。
# 参数: 无
# 返回值: 无 (直接修改 SCRIPT_CONFIG 全局变量)
# =============================================================================
function handler_change_xray_port() {
    # 默认端口
    local XRAY_PORT="443"
    # 获取配置标签
    local CONFIG_TAG="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.tag')"

    # 读取端口
    exec_read 'port'

    # 根据配置标签处理端口
    case "${CONFIG_TAG,,}" in
    mkcp)
        # 输入为空，则默认为 mKCP 生成随机端口
        XRAY_PORT="${CONFIG_DATA['port']:-$(exec_generate '--port')}"
        ;;
    *)
        # 输入为空，则使用默认端口
        XRAY_PORT="${CONFIG_DATA['port']:-${XRAY_PORT}}"
        ;;
    esac

    # 更新脚本配置中的 Xray 端口
    SCRIPT_CONFIG="$(jq -e --argjson port "${XRAY_PORT}" '.xray.port = $port' <<<"${SCRIPT_CONFIG}")"
}

# =============================================================================
# 函数名称: handler_install
# 功能描述: 安装 Xray 核心。
#           1. 普通配置操作跳过已安装的 Xray；升级保留已有 systemd 单元。
#           2. 仅在 Xray-install 成功后记录版本。
# 参数:
#   $1: xray_version - (可选) 要安装的 Xray 版本
#   $2: force_install - (可选) 是否强制安装 ('y' 表示强制)，默认为 'n'
#   $3: profile - (可选) mkcp 表示安装前检查 mKCP 所需的版本
# 返回值: 安装或写入版本失败时返回非零状态。
# =============================================================================
function handler_install() {
    local requested_version="${1:-}"
    local force_install="${2:-n}"
    local profile="${3:-}"
    local version installer
    local migrate_warp='n' restart_xray='n'
    local -a install_args=(install)
    if [[ "${profile}" == 'mkcp' ]]; then
        require_sni_encryption_disabled
    fi

    if cmd_exists 'xray' || [[ -f '/etc/systemd/system/xray.service' ]]; then
        if cmd_exists 'xray' && [[ "${force_install}" == 'n' ]]; then
            if [[ "${profile}" == 'mkcp' ]]; then
                require_installed_mkcp_core
            fi
            return 0
        fi
        install_args+=(--no-update-service)
    fi

    if [[ -z "${requested_version}" ]]; then
        requested_version="$(jq -r '.xray.version // empty' <<<"${SCRIPT_CONFIG}")" || return
    fi
    version="$(resolve_xray_version "${requested_version:-release}")" || _error "failed to resolve Xray version"
    if sni_encryption_enabled && ! sort -V -C <<<"$(printf '%s\n' 25.9.5 "${version#v}")"; then
        require_sni_encryption_disabled
    fi
    if [[ "${profile}" == 'mkcp' ]]; then
        require_mkcp_version "${version}"
        # 升级既有核心时，不让安装器提前重启仍使用旧配置的进程。
        install_args+=(--manually-restart-later)
    elif cmd_exists 'xray' && warp_is_enabled; then
        install_args+=(--manually-restart-later)
        migrate_warp='y'
        if systemctl -q is-active xray; then
            restart_xray='y'
        fi
    fi
    installer="$(curl -fsSL https://raw.githubusercontent.com/XTLS/Xray-install/main/install-release.sh)" \
        || _error "failed to download Xray installer"
    [[ -n "${installer//[[:space:]]/}" ]] || _error "empty Xray installer"
    bash -c "${installer}" @ "${install_args[@]}" --version "${version}" || return

    if [[ "${migrate_warp}" == 'y' ]]; then
        prepare_warp_config || return
        if [[ "${restart_xray}" == 'y' ]]; then
            systemctl -q restart xray || return
        fi
    fi
    SCRIPT_CONFIG="$(jq --arg version "${version}" '.xray.version = $version' <<<"${SCRIPT_CONFIG}")" || return
    persist_script_config
}

# =============================================================================
# 函数名称: handler_purge
# 功能描述: 卸载 Xray 核心及其配置。
# 参数: 无
# 返回值: 无 (通过调用外部脚本执行卸载)
# =============================================================================
function handler_purge() {
    require_sni_encryption_disabled
    # 调用 Xray-install 脚本进行卸载 (带 --purge 参数)
    bash -c "$(curl -L https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ remove --purge
    # 重置 xray 字段
    SCRIPT_CONFIG=$(reset_json_fields "${SCRIPT_CONFIG}" 'xray')
    # 将重置后的脚本配置写入文件
    echo "${SCRIPT_CONFIG}" >"${SCRIPT_CONFIG_PATH}" && sleep 2
}

# =============================================================================
# 函数名称: handler_start
# 功能描述: 启动 Xray 服务。
#           1. 检查 Xray 服务是否已在运行。
#           2. 如果未运行则启动服务。
#           3. 检查 Xray 服务是否已设置开机自启。
#           4. 如果未设置则启用开机自启。
# 参数: 无
# 返回值: 无 (通过 systemctl 命令执行操作)
# =============================================================================
function handler_start() {
    # 检查 Xray 服务是否活跃，如果不活跃则启动
    if ! systemctl -q is-active xray; then
        prepare_warp_config || return
        systemctl -q start xray || return
    fi
    # 检查 Xray 服务是否已启用，如果未启用则启用
    systemctl -q is-enabled xray || systemctl -q enable xray
}

# =============================================================================
# 函数名称: handler_stop
# 功能描述: 停止 Xray 服务。
#           1. 检查 Xray 服务是否正在运行。
#           2. 如果正在运行则停止服务。
#           3. 检查 Xray 服务是否已设置开机自启。
#           4. 如果已设置则禁用开机自启。
# 参数: 无
# 返回值: 无 (通过 systemctl 命令执行操作)
# =============================================================================
function handler_stop() {
    # 检查 Xray 服务是否活跃，如果活跃则停止
    systemctl -q is-active xray && systemctl -q stop xray
    # 检查 Xray 服务是否已启用，如果启用则禁用
    systemctl -q is-enabled xray && systemctl -q disable xray
}

# =============================================================================
# 函数名称: handler_restart
# 功能描述: 重启 Xray 服务。
#           1. 检查 Xray 服务是否正在运行。
#           2. 如果正在运行则重启服务，否则启动服务。
#           3. 检查 Xray 服务是否已设置开机自启。
#           4. 如果未设置则启用开机自启。
# 参数: 无
# 返回值: 无 (通过 systemctl 命令执行操作)
# =============================================================================
function handler_restart() {
    prepare_warp_config || return
    # systemctl restart 也会启动尚未运行的服务。
    systemctl -q restart xray || return
    # 检查 Xray 服务是否已启用，如果未启用则启用
    systemctl -q is-enabled xray || systemctl -q enable xray
}

# =============================================================================
# 函数名称: handler_share
# 功能描述: 调用 share.sh 脚本显示分享链接。
# 参数: 无
# 返回值: share.sh 脚本的输出
# =============================================================================
function handler_share() {
    # 执行 share.sh 脚本
    bash "${SHARE_PATH}"
}

# =============================================================================
# 函数名称: handler_traffic
# 功能描述: 调用 traffic.sh 脚本显示流量统计。
# 参数: 无
# 返回值: traffic.sh 脚本的输出
# =============================================================================
function handler_traffic() {
    # 执行 traffic.sh 脚本
    bash "${TRAFFIC_PATH}"
}

# =============================================================================
# 函数名称: handler_geodata_cron
# 功能描述: 管理 GeoData 更新的 Cron 任务。
#           1. 检查 Xray 是否已安装。
#           2. 如果是快速模式 (IS_QUICK=1)，则直接更新 GeoData。
#           3. 否则，检查 Cron 任务是否存在。
#           4. 如果存在则移除，如果不存在则添加，并立即执行一次更新。
# 参数:
#   $1: IS_QUICK - 是否为快速模式 (1 表示是, 0 表示否)，默认为 0
# 返回值: 定时任务设置或 GeoData 更新失败时返回非零状态。
# =============================================================================
function handler_geodata_cron() {
    local IS_QUICK="${1:-0}" # 获取快速模式参数，默认为 0
    # 从脚本配置中检查 Xray 状态 (版本)
    local XRAY_STATUS="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.version')"
    # 如果 Xray 已安装
    if ! [[ -z "${XRAY_STATUS}" ]]; then
        # 非快速模式下，已有定时任务时执行关闭操作。
        if (("${IS_QUICK}" == 0)) && crontab -l | grep -q "${GEODATA_PATH}"; then
            # 移除现有的 GeoData Cron 任务
            crontab -l | grep -v "${GEODATA_PATH}" | crontab - || return
            # 打印关闭 Cron 任务的提示
            echo -e "${GREEN}[$(echo "$I18N_DATA" | jq -r '.title.tip')] ${NC}$(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.geodata.close_cron")" >&2
        else
            # 设置 geodata.sh 脚本为可执行
            chmod a+x "${GEODATA_PATH}" || return
            # 添加新的 GeoData Cron 任务 (每天 6:30 执行)
            (
                crontab -l 2>/dev/null
                echo "30 6 * * * ${GEODATA_PATH} >/dev/null 2>&1"
            ) | awk '!x[$0]++' | crontab - || return
            # 定时任务已启用，与本次下载结果无关。
            echo -e "${GREEN}[$(echo "$I18N_DATA" | jq -r '.title.tip')] ${NC}$(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.geodata.open_cron")" >&2
            # 打印开启 Cron 任务的提示
            echo -e "${GREEN}[$(echo "$I18N_DATA" | jq -r '.title.tip')] ${NC}$(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.geodata.update")" >&2
            # 立即执行一次 GeoData 更新
            "${GEODATA_PATH}"
        fi
    fi
}

# =============================================================================
# 函数名称: handler_docker
# 功能描述: 确保 Docker 已安装。
#           1. 检查系统中是否存在 docker 命令。
#           2. 如果不存在，则调用 exec_docker 安装 Docker。
# 参数: 无
# 返回值: 无 (通过调用其他函数执行操作)
# =============================================================================
function handler_docker() {
    # 检查 docker 命令是否存在
    if ! cmd_exists 'docker'; then
        # 如果不存在，则调用 docker.sh 安装 Docker
        exec_docker '--install'
    fi
}

function warp_is_enabled() {
    jq -e '.xray.warp == 1 or .xray.warp == "1"' <<<"${SCRIPT_CONFIG}" >/dev/null
}

function xray_accepts_json() {
    xray run -test -format json -c stdin: <<<"$1" >/dev/null 2>&1
}

function validate_warp_xray_config() {
    xray_accepts_json "${XRAY_CONFIG}" \
        || _error "$(jq -r '.handler.warp.config_failed' <<<"${I18N_DATA}")"
}

# 选择当前二进制真正支持的格式，而不是依赖脚本记录的版本号。
# 上游 #7505 删除旧 servers 格式；较老核心只认识 servers。
function format_warp_outbound() {
    local address="${1:-}" probe format='legacy'
    probe="$(jq -nc '{outbounds: [{protocol: "socks", settings: {address: "127.0.0.1", port: 40001}}]}')" || return
    if xray_accepts_json "${probe}"; then
        format='flat'
    fi
    XRAY_CONFIG="$(jq -e --arg format "${format}" --arg address "${address}" '
        def settings($endpoint):
            if $format == "flat" then $endpoint else {servers: [$endpoint]} end;
        def simple_endpoint:
            type == "object" and keys == ["address", "port"]
            and (.address | type == "string" and length > 0)
            and (.port | type == "number" and . == floor and . >= 1 and . <= 65535);
        if $address != "" then
            if any(.outbounds[]?; .tag == "warp") then error("duplicate warp outbound")
            else .outbounds += [{tag: "warp", protocol: "socks", settings: settings({address: $address, port: 40001})}]
            end
        elif ([.outbounds[]? | select(.tag == "warp")] | length) == 1 then
            # 只转换脚本生成的单端点格式，不丢弃自定义字段或认证参数。
            (.outbounds[] | select(.tag == "warp" and .protocol == "socks") | .settings) |= (
                if type == "object" and keys == ["servers"]
                    and (.servers | type == "array" and length == 1 and (.[0] | simple_endpoint))
                then settings(.servers[0])
                elif simple_endpoint then settings(.)
                else . end
            )
        else . end
    ' <<<"${XRAY_CONFIG}")" || _error "$(jq -r '.handler.warp.config_failed' <<<"${I18N_DATA}")"

    if [[ "${format}" == 'flat' ]] && jq -e 'any(.outbounds[]?;
        .tag == "warp" and .protocol == "socks"
        and (.settings | objects | has("servers") and (.address | type != "string" or length == 0))
    )' <<<"${XRAY_CONFIG}" >/dev/null; then
        # 删除 servers 的核心会静默忽略这个字段，即使 run -test 成功也无法连接。
        # 给 servers 传入错误类型：仍识别该字段的核心会拒绝，忽略它的核心会接受。
        probe="$(jq -c '.outbounds[0].settings.servers = false' <<<"${probe}")" || return
        if xray_accepts_json "${probe}"; then
            _error "$(jq -r '.handler.warp.custom_legacy' <<<"${I18N_DATA}")"
        fi
    fi
}

function add_warp_outbound() {
    local container_ip
    if ! container_ip="$(exec_docker '--obtain-container-ip')" || [[ ! "${container_ip}" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
        _error "$(jq -r '.handler.warp.container_ip_failed' <<<"${I18N_DATA}")"
    fi
    format_warp_outbound "${container_ip}"
}

function prepare_warp_config() {
    warp_is_enabled || return 0
    local current_config
    current_config="$(jq -e '.' "${XRAY_CONFIG_PATH}")" || return
    XRAY_CONFIG="${current_config}"
    format_warp_outbound || return
    validate_warp_xray_config || return
    if [[ "${XRAY_CONFIG}" != "${current_config}" ]]; then
        printf '%s\n' "${XRAY_CONFIG}" >"${XRAY_CONFIG_PATH}" || return
    fi
}

# =============================================================================
# 函数名称: handler_warp
# 功能描述: 管理 WARP (WireGuard) 配置。
#           1. 确保 Docker 已安装。
#           2. 检查当前 WARP 状态。
#           3. 如果已启用，则禁用并从 Xray 配置中移除相关规则。
#           4. 如果未启用，则启用并添加 WARP 出站和路由规则到 Xray 配置。
#           5. 更新脚本配置中的 WARP 状态。
# 参数: 无
# 返回值: 无 (通过调用其他函数和脚本执行操作，修改配置文件)
# =============================================================================
function handler_warp() {
    # 确保 Docker 已安装
    handler_docker
    # 从脚本配置中读取当前 WARP 状态
    local WARP_STATUS="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.warp')"
    # 从 Xray 配置文件加载配置
    XRAY_CONFIG="$(jq -e '.' "${XRAY_CONFIG_PATH}")" || return
    # 如果 WARP 已启用 (状态为 1)
    if [[ ${WARP_STATUS} -eq 1 ]]; then
        WARP_STATUS=0 # 设置状态为禁用
        # 从 Xray 配置中删除 WARP 出站和相关路由规则
        XRAY_CONFIG="$(jq 'del(.outbounds[]? | select(.tag == "warp")) | del(.routing.rules[]? | select(.outboundTag == "warp"))' <<<"${XRAY_CONFIG}")" || return
        validate_warp_xray_config || return
        exec_docker '--disable-warp'
    else
        WARP_STATUS=1 # 设置状态为启用
        # 调用 docker.sh 构建并启用 WARP 容器
        exec_docker '--build-warp'
        exec_docker '--enable-warp' >/dev/null
        add_warp_outbound || return
        validate_warp_xray_config || return
    fi
    # 更新脚本配置中的 WARP 状态
    SCRIPT_CONFIG="$(jq --arg warp "${WARP_STATUS}" '.xray.warp = $warp | if $warp == "0" then del(.rules[]? | select(.outboundTag == "warp")) else . end' <<<"${SCRIPT_CONFIG}")" || return
    # 将更新后的脚本配置和 Xray 配置写入文件
    persist_script_config || return
    echo "${XRAY_CONFIG}" >"${XRAY_CONFIG_PATH}" && sleep 2
}

# =============================================================================
# 函数名称: handler_reset_warp
# 功能描述: 重新构建并启动 WARP 容器。
#           1. 确保 Docker 已安装。
#           2. 检查当前 WARP 状态。
#           3. 如果已启用，则执行清空容器日志，并重置 WARP 容器。
#           4. 如果未启用，则跳过。
# 参数: 无
# 返回值: 无 (通过调用其他函数和脚本执行操作)
# =============================================================================
function handler_reset_warp() {
    # 确保 Docker 已安装
    handler_docker
    # 从脚本配置中读取当前 WARP 状态
    local WARP_STATUS="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.warp')"
    # 从 Xray 配置文件加载配置
    XRAY_CONFIG="$(jq '.' "${XRAY_CONFIG_PATH}")"
    # 如果 WARP 已启用 (状态为 1)
    if [[ ${WARP_STATUS} -eq 1 ]]; then
        # 清空 WARP 容器日志数据
        exec_docker '--clean-container-logs'
        # 调用 docker.sh 禁用 WARP 容器
        exec_docker '--disable-warp'
        # 调用 docker.sh 构建并启用 WARP 容器
        exec_docker '--build-warp'
        exec_docker '--enable-warp'
    fi
}

# =============================================================================
# 函数名称: handler_nginx_install
# 功能描述: 安装 Nginx。
#           1. 检查系统中是否已安装 nginx 命令。
#           2. 如果未安装，则调用 nginx.sh 脚本安装 (带 --brotli 参数)。
#           3. 安装 SSL 证书管理工具。
#           4. 配置 Nginx。
#           5. 获取并保存 Nginx 版本到脚本配置。
# 参数: 无
# 返回值: 无 (通过调用其他脚本执行操作)
# =============================================================================
function handler_nginx_install() {
    # 检查 nginx 命令是否存在
    if ! cmd_exists 'nginx'; then
        # 调用 nginx.sh 脚本安装 Nginx (带 Brotli 支持)
        bash "${NGINX_PATH}" --install --brotli || _error "nginx install failed"
        # 安装 SSL 证书管理工具
        handler_ssl_install || _error "ssl install failed during nginx setup"
        # 配置 Nginx
        handler_nginx_config || _error "nginx config apply failed"
        # 获取 Nginx 版本
        local NGINX_VERSION="$(nginx -V 2>&1 | grep "^nginx version:.*" | cut -d / -f 2)"
        [[ -n "${NGINX_VERSION}" ]] || _error "failed to detect nginx version"
        # 更新脚本配置中的 Nginx 版本
        SCRIPT_CONFIG=$(echo "${SCRIPT_CONFIG}" | jq --arg version "${NGINX_VERSION}" '.nginx.version = $version')
        # 将更新后的脚本配置写入文件
        echo "${SCRIPT_CONFIG}" >"${SCRIPT_CONFIG_PATH}" && sleep 2 || _error "failed to persist nginx version"
    fi
}

# =============================================================================
# 函数名称: handler_nginx_update
# 功能描述: 更新 Nginx。
# 参数: 无
# 返回值: 无 (通过调用 nginx.sh 脚本执行更新)
# =============================================================================
function handler_nginx_update() {
    # 调用 nginx.sh 脚本更新 Nginx (带 Brotli 支持)
    bash "${NGINX_PATH}" --update --brotli
}

# =============================================================================
# 函数名称: handler_nginx_purge
# 功能描述: 卸载 Nginx，并重置脚步配置。
# 参数: 无
# 返回值: 无 (通过调用 nginx.sh 脚本执行卸载)
# =============================================================================
function handler_nginx_purge() {
    require_sni_encryption_disabled
    # 调用 nginx.sh 脚本卸载 Nginx
    bash "${NGINX_PATH}" --purge
    # 重置 nginx 字段
    SCRIPT_CONFIG=$(reset_json_fields "${SCRIPT_CONFIG}" 'nginx')
    # 将重置后的脚本配置写入文件
    echo "${SCRIPT_CONFIG}" >"${SCRIPT_CONFIG_PATH}" && sleep 2
}

# =============================================================================
# 函数名称: handler_nginx_cron
# 功能描述: 管理 Nginx 更新的 Cron 任务。
#           1. 检查 Nginx 是否已安装。
#           2. 检查 Cron 任务是否存在。
#           3. 如果存在则移除。
#           4. 如果不存在则添加 (每天 3:00 执行更新)。
# 参数: 无
# 返回值: 无 (通过 crontab 命令管理任务)
# =============================================================================
function handler_nginx_cron() {
    # 从脚本配置中检查 Nginx 状态 (版本)
    local NGINX_STATUS="$(echo "${SCRIPT_CONFIG}" | jq -r '.nginx.version')"
    # 如果 Nginx 已安装
    if [[ -n "${NGINX_STATUS}" ]]; then
        # 检查是否存在 Nginx 更新的 Cron 任务
        if crontab -l | grep -q "${NGINX_PATH}"; then
            # 移除现有的 Nginx Cron 任务
            crontab -l | grep -v "${NGINX_PATH}" | crontab -
            # 打印关闭 Cron 任务的提示
            echo -e "${GREEN}[$(echo "$I18N_DATA" | jq -r '.title.tip')] ${NC}$(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.nginx.close_cron")" >&2
        else
            # 设置 nginx.sh 脚本为可执行
            chmod a+x "${NGINX_PATH}"
            # 添加新的 Nginx 更新 Cron 任务 (每天 3:00 执行)
            (
                crontab -l 2>/dev/null
                echo "0 3 * * * ${NGINX_PATH} --update --brotli >/dev/null 2>&1"
            ) | awk '!x[$0]++' | crontab -
            # 打印开启 Cron 任务的提示
            echo -e "${GREEN}[$(echo "$I18N_DATA" | jq -r '.title.tip')] ${NC}$(echo "$I18N_DATA" | jq -r ".${CUR_FILE}.nginx.open_cron")" >&2
        fi
    fi
}

# =============================================================================
# 函数名称: handler_nginx_start
# 功能描述: 启动 nginx 服务。
#           1. 检查 nginx 服务是否已在运行。
#           2. 如果未运行则启动服务。
#           3. 检查 nginx 服务是否已设置开机自启。
#           4. 如果未设置则启用开机自启。
# 参数: 无
# 返回值: 无 (通过 systemctl 命令执行操作)
# =============================================================================
function handler_nginx_start() {
    ensure_nginx_support_files || return 1
    # 检查 nginx 服务是否活跃，如果不活跃则启动
    systemctl -q is-active nginx || systemctl -q start nginx
    # 检查 nginx 服务是否已启用，如果未启用则启用
    systemctl -q is-enabled nginx || systemctl -q enable nginx
}

# =============================================================================
# 函数名称: handler_nginx_stop
# 功能描述: 停止 nginx 服务。
#           1. 检查 nginx 服务是否正在运行。
#           2. 如果正在运行则停止服务。
#           3. 检查 nginx 服务是否已设置开机自启。
#           4. 如果已设置则禁用开机自启。
# 参数: 无
# 返回值: 无 (通过 systemctl 命令执行操作)
# =============================================================================
function handler_nginx_stop() {
    # 检查 nginx 服务是否活跃，如果活跃则停止
    systemctl -q is-active nginx && systemctl -q stop nginx
    # 检查 nginx 服务是否已启用，如果启用则禁用
    systemctl -q is-enabled nginx && systemctl -q disable nginx
}

# =============================================================================
# 函数名称: handler_nginx_restart
# 功能描述: 重启 nginx 服务。
#           1. 检查 nginx 服务是否正在运行。
#           2. 如果正在运行则重启服务，否则启动服务。
#           3. 检查 nginx 服务是否已设置开机自启。
#           4. 如果未设置则启用开机自启。
# 参数: 无
# 返回值: 无 (通过 systemctl 命令执行操作)
# =============================================================================
function handler_nginx_restart() {
    ensure_nginx_support_files || return 1
    systemctl -q restart nginx || return
    # 检查 nginx 服务是否已启用，如果未启用则启用
    systemctl -q is-enabled nginx || systemctl -q enable nginx
}

# =============================================================================
# 函数名称: handler_ssl_install
# 功能描述: 安装 SSL 证书管理工具 (acme.sh)。
#           1. 检查 acme.sh 是否已安装。
#           2. 如果未安装，则从脚本配置中读取 CA 邮箱。
#           3. 调用 ssl.sh 脚本安装 acme.sh。
# 参数: 无
# 返回值: 无 (通过调用 ssl.sh 脚本执行安装)
# =============================================================================
function handler_ssl_install() {
    # 检查 acme.sh 脚本是否存在
    if [[ ! -e "${ACME_PATH}" ]]; then
        # 从脚本配置中读取 CA 邮箱
        local CA_EMAIL="$(echo "${SCRIPT_CONFIG}" | jq -r '.nginx.ca')"
        local CA_SERVER="$(echo "${SCRIPT_CONFIG}" | jq -r '.nginx.ca_server')"
        [[ -z "${CA_SERVER}" || "${CA_SERVER}" == 'null' ]] && CA_SERVER='zerossl'
        # 调用 ssl.sh 脚本安装 acme.sh
        exec_ssl '--install' "--email=${CA_EMAIL}" "--ca=${CA_SERVER}" || exit 1
    fi
}

# =============================================================================
# 函数名称: handler_change_domain
# 功能描述: 更改 Nginx 配置中的域名 (包括 SSL 证书)。
#           1. 获取旧域名。
#           2. 读取新域名 (如果未提供)。
#           3. 如果旧域名存在，则停止其证书续签并删除配置文件。
#           4. 复制并修改新的站点配置模板。
#           5. 申请新的 SSL 证书。
#           6. 更新脚本配置中的域名。
#           7. 调用 handler_nginx_restart 重启 Nginx 服务。
# 参数:
#   $1: target_domain - 目标域名类型 ("domain" 或 "cdn")
#   $2: stop_cert_service - 管理停止证书签发服务类型 ("n", 或默认的 "y")
# 返回值: 无 (通过文件操作和调用其他脚本执行)
# =============================================================================
function handler_change_domain() {
    # 获取 XHTTP PATH
    local XHTTP_PATH="$(echo "${SCRIPT_CONFIG}" | jq -r '.xray.path')"
    # 获取目标域名类型参数
    local target_domain="$1"
    # 获取管理停止证书签发服务参数
    local stop_cert_service="${2:-y}"
    # 从脚本配置中获取旧域名
    local old_domain="$(echo "${SCRIPT_CONFIG}" | jq -r --arg key "${target_domain}" '.nginx[$key]')"
    local peer_key='domain' peer_domain
    [[ "${target_domain}" == 'domain' ]] && peer_key='cdn'
    peer_domain=$(jq -r --arg key "${peer_key}" '.nginx[$key] // empty' <<<"${SCRIPT_CONFIG}")
    # 如果 CONFIG_DATA 中没有新域名，且 stop_cert_service 为 "y"，则读取用户输入
    if [[ -z "${CONFIG_DATA["${target_domain}"]}" && "${stop_cert_service}" == "y" ]]; then
        [[ "${old_domain}" ]] && exec_read 'only-change-domain'
        exec_read "${target_domain}" "${peer_domain}"
    else
        CONFIG_DATA["${target_domain}"]="${old_domain}"
    fi
    if sni_domains_conflict "${CONFIG_DATA["${target_domain}"]}" "${peer_domain}"; then
        _error "$(jq -r '.handler.sni.duplicate_domain' <<<"${I18N_DATA}")"
    fi
    ensure_nginx_support_files || _error "failed to sync nginx support files"
    # 证书签发失败时，ssl.sh 要能重载原配置。签发成功前不启用引用新证书的站点，
    # 也不删除仍在服务的旧站点。
    local new_domain="${CONFIG_DATA["${target_domain}"]}"
    local site_template="${CONFIG_DIR}/nginx/conf/sites-available/${target_domain}.example.com.conf"
    local new_site="${NGINX_CONFIG_DIR}/sites-available/${new_domain}.conf"
    local pq_site='' pq_path socket_dir
    socket_dir="$(get_sni_xray_socket_dir)" || return
    if [[ "${target_domain}" == 'cdn' ]] && sni_encryption_enabled; then
        pq_path="$(sni_encryption_path)" || return
        if [[ "${CONFIG_DATA['only-change-domain'],,}" == 'y' ]]; then
            # 仅更换域名时沿用原站点，同时确认受管入口会被保留。
            render_sni_encryption_site "${NGINX_CONFIG_DIR}/sites-available/${old_domain}.conf" \
                "${pq_path}" "${pq_path}" "${socket_dir}" >/dev/null ||
                _error "$(jq -r '.handler.sni.encryption_cdn_site' <<<"${I18N_DATA}")"
        else
            pq_site="$(render_sni_encryption_site "${site_template}" '' "${pq_path}" "${socket_dir}")" || return
        fi
    fi
    exec_ssl '--issue' "--domain=${new_domain}" || _error "failed to issue certificate for ${new_domain}"

    if [[ -e ${NGINX_CONFIG_DIR}/sites-available/${old_domain}.conf ]]; then
        cp -f ${NGINX_CONFIG_DIR}/sites-available/${old_domain}.conf ${SCRIPT_CONFIG_DIR}/${old_domain}.conf
        # 删除旧域名的 Nginx 配置文件
        rm -rf ${NGINX_CONFIG_DIR}/sites-{available,enabled}/${old_domain}.conf
    fi
    # 复制站点配置模板到 available 目录
    if [[ -n "${pq_site}" ]]; then
        printf '%s\n' "${pq_site}" >"${new_site}" || return
    else
        cp -f -- "${site_template}" "${new_site}" || return
    fi
    if [[ "${socket_dir}" == '/dev/shm/nginx' ]]; then
        sed -i "s|${XRAY_SNI_SOCKET_DIR}/to_xray_xhttp.sock|/dev/shm/nginx/to_xray_xhttp.sock|" \
            "${NGINX_CONFIG_DIR}/sites-available/${CONFIG_DATA["${target_domain}"]}.conf" || return
    fi
    # 替换配置文件中的 example.com 为实际域名
    sed -i "s|example.com|${CONFIG_DATA["${target_domain}"]}|g" "${NGINX_CONFIG_DIR}/sites-available/${CONFIG_DATA["${target_domain}"]}.conf"
    # 替换配置文件中的 /yourpath 为 xhttp path
    sed -i "s|/yourpath|${XHTTP_PATH}|g" "${NGINX_CONFIG_DIR}/sites-available/${CONFIG_DATA["${target_domain}"]}.conf"
    # 创建从 available 到 enabled 的软链接
    ln -sf "${NGINX_CONFIG_DIR}/sites-available/${CONFIG_DATA["${target_domain}"]}.conf" "${NGINX_CONFIG_DIR}/sites-enabled/${CONFIG_DATA["${target_domain}"]}.conf"
    # 更新脚本配置中的域名
    SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg key "${target_domain}" --arg domain "${CONFIG_DATA["${target_domain}"]}" '.nginx[$key] = $domain')"
    SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg key "${target_domain}" --arg domain "${old_domain}" 'if $key == "domain" then del(.target[$key]) else . end')"
    SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg key "${target_domain}" --arg domain "${CONFIG_DATA["${target_domain}"]}" 'if $key == "domain" then .xray.target = $domain else . end')"
    SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg key "${target_domain}" --arg domain "${CONFIG_DATA["${target_domain}"]}" 'if $key == "domain" then .xray.serverNames = [$domain] else . end')"
    rebuild_stream_config "${SCRIPT_CONFIG}"
    # 将更新后的脚本配置写入文件
    persist_script_config
    # 如果仅更新域名
    if [[ "${CONFIG_DATA['only-change-domain'],,}" == "y" ]]; then
        # 恢复备份的 Nginx 配置文件
        mv -f ${SCRIPT_CONFIG_DIR}/${old_domain}.conf ${NGINX_CONFIG_DIR}/sites-available/${CONFIG_DATA["${target_domain}"]}.conf
        rm -rf "${NGINX_CONFIG_DIR}/sites-enabled/${CONFIG_DATA["${target_domain}"]}.conf"
        # 更新域名
        sed -i "s|${old_domain}|${CONFIG_DATA["${target_domain}"]}|g" "${NGINX_CONFIG_DIR}/sites-available/${CONFIG_DATA["${target_domain}"]}.conf"
        # 创建从 available 到 enabled 的软链接
        ln -sf "${NGINX_CONFIG_DIR}/sites-available/${CONFIG_DATA["${target_domain}"]}.conf" "${NGINX_CONFIG_DIR}/sites-enabled/${CONFIG_DATA["${target_domain}"]}.conf"
        rebuild_stream_config "${SCRIPT_CONFIG}"
    fi
    # 重启或启动 Nginx
    handler_nginx_restart || return 1
    if [[ -n "${old_domain}" && "${old_domain,,}" != "${new_domain,,}" && "${stop_cert_service}" == 'y' ]] &&
        exec_ssl '--status' "--domain=${old_domain}"; then
        exec_ssl '--stop-renew' "--domain=${old_domain}"
    fi
}

# =============================================================================
# 函数名称: handler_renew_ssl
# 功能描述: 强制续期所有由 acme.sh 管理的 SSL 证书。
# 参数: 无
# 返回值: 无 (通过文件操作和调用其他脚本执行)
# =============================================================================
function handler_renew_ssl() {
    exec_ssl '--renew' || _error "ssl renew failed"
    handler_nginx_restart || _error "nginx restart failed after renew"
    handler_restart || _error "xray restart failed after renew"
}

# =============================================================================
# 函数名称: handler_nginx_config
# 功能描述: 配置 Nginx。
#           1. 创建 sites-enabled 目录。
#           2. 备份并复制 Nginx 主配置文件和站点配置模板。
#           3. 从脚本配置中读取域名和 CDN。
#           4. 调用 handler_change_domain 为域名和 CDN 配置 SSL。
# 参数: 无
# 返回值: 无 (通过文件操作执行)
# =============================================================================
function handler_nginx_config() {
    # 创建 Nginx sites-enabled 目录 (如果不存在)
    mkdir -vp ${NGINX_CONFIG_DIR}/sites-enabled || return 1
    if [[ -f "${NGINX_CONFIG_DIR}/nginx.conf" ]]; then
        mv "${NGINX_CONFIG_DIR}/nginx.conf" "${NGINX_CONFIG_DIR}/default.conf.bak" || return 1
    fi
    # 复制项目中的 Nginx 配置文件到目标目录
    cp -af ${CONFIG_DIR}/nginx/conf/* ${NGINX_CONFIG_DIR} || return 1

    local CA_SERVER="$(echo "${SCRIPT_CONFIG}" | jq -r '.nginx.ca_server')"
    handler_update_ocsp_config "${CA_SERVER}" || return 1
}

# =============================================================================
# 函数名称: handler_cloudreve_v3
# 功能描述: 管理 Cloudreve v3 Docker 容器。
#           1. 确保 Docker 已安装。
#           2. 根据传入参数调用 docker.sh 执行对应操作。
# 参数:
#   $1: action - 要执行的操作 (install, get, token, reset, purge, start, stop)
# 返回值: 无 (通过调用 docker.sh 脚本执行操作)
# =============================================================================
function handler_cloudreve_v3() {
    # 确保 Docker 已安装
    handler_docker
    # 根据传入的操作参数执行对应动作
    case "${1}" in
    install) exec_docker '--install-cloudreve-v3' ;;   # 安装 Cloudreve v3
    get) exec_docker '--get-cloudreve-v3-admin' ;;     # 获取 Cloudreve v3 管理员信息
    token) exec_docker '--get-aria2-token' ;;          # 获取 Aria2 Token
    reset) exec_docker '--reset-cloudreve-v3-admin' ;; # 重置 Cloudreve v3 管理员
    purge) exec_docker '--purge-cloudreve-v3' ;;       # 卸载 Cloudreve v3
    start) exec_docker '--start-cloudreve-v3' ;;       # 启动 Cloudreve v3
    stop) exec_docker '--stop-cloudreve-v3' ;;         # 停止 Cloudreve v3
    esac
}

# =============================================================================
# 函数名称: handler_cloudreve_v4
# 功能描述: 管理 Cloudreve v4 Docker 容器。
#           1. 确保 Docker 已安装。
#           2. 根据传入参数调用 docker.sh 执行对应操作。
# 参数:
#   $1: action - 要执行的操作 (install, update, purge, start, stop)
# 返回值: 无 (通过调用 docker.sh 脚本执行操作)
# =============================================================================
function handler_cloudreve_v4() {
    # 确保 Docker 已安装
    handler_docker
    # 根据传入的操作参数执行对应动作
    case "${1}" in
    install) exec_docker '--install-cloudreve-v4' ;; # 安装 Cloudreve v4
    update) exec_docker '--update-cloudreve-v4' ;;   # 更新 Cloudreve v4
    purge) exec_docker '--purge-cloudreve-v4' ;;     # 卸载 Cloudreve v4
    start) exec_docker '--start-cloudreve-v4' ;;     # 启动 Cloudreve v4
    stop) exec_docker '--stop-cloudreve-v4' ;;       # 停止 Cloudreve v4
    esac
}

# =============================================================================
# 函数名称: handler_web
# 功能描述: 配置和管理 Web 服务 (Cloudreve) 与 Nginx 的集成。
#           1. 根据 Web 类型启动/停止对应的 Cloudreve 容器。
#           2. 修改 Nginx 配置文件以包含或排除 Cloudreve 配置片段。
#           3. 调用 handler_nginx_restart 重启 Nginx 服务。
#           4. 调用 handler_restart 重启 Xray 服务。
#           5. 更新脚本配置中的 Web 类型。
# 参数:
#   $1: web - Web 服务类型 ("v3", "v4", 或默认的 "normal")
# 返回值: 无 (通过调用其他函数执行操作)
# =============================================================================
function handler_web() {
    local web="${1:-normal}" # 获取 Web 类型参数，默认为 normal
    # 从脚本配置中读取域名和 CDN
    local domain="$(echo "${SCRIPT_CONFIG}" | jq -r '.nginx.domain')"
    local cdn="$(echo "${SCRIPT_CONFIG}" | jq -r '.nginx.cdn')"
    # 根据 Web 类型启动/停止 Cloudreve 容器
    case "${web}" in
    v3)
        # 启动 v3，停止 v4
        handler_cloudreve_v4 'stop'
        handler_cloudreve_v3 'start'
        ;;
    v4)
        # 启动 v4，停止 v3
        handler_cloudreve_v3 'stop'
        handler_cloudreve_v4 'start'
        ;;
    *)
        # 停止 v3 和 v4
        handler_cloudreve_v3 'stop'
        handler_cloudreve_v4 'stop'
        ;;
    esac
    # 根据 Web 类型修改 Nginx 配置以包含或排除 Cloudreve
    case "${web}" in
    v3 | v4)
        # 启用 Cloudreve 配置 (取消注释)
        sed -i "s|# include web/cloudreve.conf;|include web/cloudreve.conf;|" "${NGINX_CONFIG_DIR}/sites-available/${domain}.conf"
        sed -i "s|# include web/cloudreve.conf;|include web/cloudreve.conf;|" "${NGINX_CONFIG_DIR}/sites-available/${cdn}.conf"
        sed -i "s|include web/normal.conf;|# include web/normal.conf;|" "${NGINX_CONFIG_DIR}/sites-available/${cdn}.conf"
        ;;
    *)
        # 禁用 Cloudreve 配置 (添加注释)
        sed -i "s|[^#] include web/cloudreve.conf;|  # include web/cloudreve.conf;|" "${NGINX_CONFIG_DIR}/sites-available/${domain}.conf"
        sed -i "s|[^#] include web/cloudreve.conf;|  # include web/cloudreve.conf;|" "${NGINX_CONFIG_DIR}/sites-available/${cdn}.conf"
        sed -i "s|# include web/normal.conf;|include web/normal.conf;|" "${NGINX_CONFIG_DIR}/sites-available/${cdn}.conf"
        ;;
    esac
    # 重启或启动 Nginx 与 xray 服务
    handler_nginx_restart || return
    handler_restart || return
    # 更新脚本配置中的 Web 类型
    SCRIPT_CONFIG="$(echo "${SCRIPT_CONFIG}" | jq --arg web "${web}" '.nginx.web = $web')"
    # 将更新后的脚本配置写入文件
    echo "${SCRIPT_CONFIG}" >"${SCRIPT_CONFIG_PATH}" && sleep 2
}

# =============================================================================
# 函数名称: handler_quick_install
# 功能描述: 执行一键快速安装流程。
#           1. 调用 handler_install 安装 Xray。
#           2. 调用 handler_script_config 配置脚本。
#           3. 调用 handler_xray_config 配置 Xray。
#           4. 添加默认的阻止规则 (BT, CN IP, AD Domain)。
#           5. 调用 handler_geodata_cron 更新 GeoData 并设置 Cron。
#           6. 调用 handler_restart 重启 Xray 服务。
#           7. 调用 handler_share 显示分享链接。
# 参数:
#   $1: quick_install_type - 速安装类型 (例如 Vision, XHTTP, Fallback)，默认为 Vision
# 返回值: 无 (通过调用一系列处理器函数执行完整安装流程)
# =============================================================================
function handler_quick_install() {
    require_sni_encryption_disabled
    local quick_install_type="${1:-Vision}" # 获取快速安装类型参数，默认为 Vision
    # 安装 Xray (使用 release 版本)
    handler_install 'release' 'n' "${quick_install_type,,}" || return
    # 配置脚本 (设置各种参数)
    handler_script_config "${quick_install_type}" || return
    # 生成 x25519 配置
    if [[ "${quick_install_type,,}" != 'mkcp' ]]; then
        handler_x25519_config || return
    fi
    # 配置 Xray (生成并写入 config.json)
    handler_xray_config || return
    # 添加默认的阻止规则
    add_rule "bt" "protocol" "bittorrent" "block" 1 || return
    add_rule "cn-ip" "ip" "geoip:cn" "block" "after" "private-ip" || return
    add_rule "ad-domain" "domain" "geosite:category-ads-all" "block" || return
    echo "${XRAY_CONFIG}" >"${XRAY_CONFIG_PATH}" || return
    # 更新 GeoData 并设置 Cron 任务 (快速模式)
    handler_geodata_cron 1 || return
    # 重启 Xray 服务
    handler_restart || return
    # 显示分享链接
    handler_share
}

# =============================================================================
# 函数名称: main
# 功能描述: 脚本的主入口函数。
#           1. 加载国际化数据。
#           2. 根据传入的第一个参数 ($1) 调用对应的处理器函数。
#           3. 将剩余参数传递给处理器函数。
# 参数:
#   $@: 命令行参数，第一个参数决定要调用的处理器函数
# 返回值: 无 (通过调用其他函数执行具体操作)
# =============================================================================
function main() {
    # 加载国际化数据
    load_i18n

    local option="$1" # 获取第一个参数作为操作选项
    shift             # 移除第一个参数，剩下的参数留给具体函数处理

    # 根据第一个参数调用对应的处理器函数
    case "${option}" in
    --quick) handler_quick_install "$1" ;;    # 一键快速安装
    --install) handler_install "$@" ;;        # 安装 Xray
    --purge) handler_purge ;;                 # 卸载 Xray
    --nginx-install) handler_nginx_install ;; # 安装 Nginx
    --nginx-update) handler_nginx_update ;;   # 更新 Nginx
    --nginx-purge) handler_nginx_purge ;;     # 卸载 Nginx
    --migrate-nginx-templates) handler_migrate_nginx_templates ;;
    --script-config)
        require_sni_encryption_disabled
        local previous_tag
        previous_tag="$(jq -r '.xray.tag // "" | ascii_downcase' <<<"${SCRIPT_CONFIG}")" || return
        handler_read_xray_config "$1" || return
        handler_script_config || return
        if [[ "${1,,}" == 'mkcp' ]]; then
            handler_xray_config "${previous_tag}" # 校验通过后再写入两份配置。
        else
            persist_script_config
        fi
        ;;
    --xray-config)
        local tag
        tag="$(jq -r '.xray.tag // "" | ascii_downcase' <<<"${SCRIPT_CONFIG}")" || return
        if [[ "${tag}" == 'mkcp' ]]; then
            handler_xray_config
            return
        fi
        handler_sni_config || return
        handler_x25519_config || return
        handler_xray_config || return
        if [[ "${tag}" == 'sni' ]]; then
            handler_web "$1" # 先写入 Xray 配置，再启动 Web 和 Xray。
        fi
        ;;
    --sni-ports) handler_check_sni_ports ;;
    --sni-encryption) handler_sni_encryption "$1" ;;
    --routing) handler_routing "$@" ;; # 处理路由规则
    --change-domain)
        handler_change_domain "$1" || return # 处理域名配置
        handler_xray_config || return        # 更新 Xray 配置
        handler_restart || return            # 重启 Xray
        if ! [[ "${CONFIG_DATA['only-change-domain'],,}" == "y" ]]; then
            # 还原 Web 服务
            handler_web "$(echo "${SCRIPT_CONFIG}" | jq -r '.nginx.web')"
        fi
        ;;                                      # 更改域名
    --renew-certificate) handler_renew_ssl ;;   # 强制证书续签
    --web) handler_web "$1" ;;                  # 配置 Web 服务
    --v3-reset) handler_cloudreve_v3 'reset' ;; # 重置 Cloudreve v3
    --ca-server) handler_ca_server "$1" ;;
    --custom-sites) handler_custom_sites "$1" ;;
    --share) handler_share ;;                   # 显示分享链接
    --nginx-cron) handler_nginx_cron ;;         # 管理 Nginx Cron
    --geodata-cron) handler_geodata_cron ;;     # 管理 GeoData Cron
    --warp) handler_warp ;;                     # 管理 WARP
    --reset-warp) handler_reset_warp ;;         # 重置 WARP
    --traffic) handler_traffic ;;               # 显示流量统计
    --change-port)
        handler_change_xray_port || return
        handler_xray_config || return
        handler_restart || return
        handler_share             # 显示分享链接
        ;;                        # 修改 Xray 端口
    --start) handler_start ;;     # 启动 Xray
    --stop) handler_stop ;;       # 停止 Xray
    --restart) handler_restart ;; # 重启 Xray
    esac
}

# --- 脚本执行入口 ---
# 将脚本接收到的所有参数传递给 main 函数开始执行
main "$@"
