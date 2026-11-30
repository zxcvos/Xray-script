#!/usr/bin/env bash

set -euo pipefail

readonly XRAY_DIR="${XRAY_DIR:-/usr/local/share/xray}"
readonly XRAY_CONFIG="${XRAY_CONFIG:-/usr/local/etc/xray/config.json}"
readonly XRAY_BIN="${XRAY_BIN:-/usr/local/bin/xray}"
readonly RELEASE_API='https://api.github.com/repos/Loyalsoldier/v2ray-rules-dat/releases/latest'
readonly RELEASE_URL='https://github.com/Loyalsoldier/v2ray-rules-dat/releases/download'
readonly -a FILES=(geoip.dat geosite.dat)

log() {
    printf 'geodata: %s\n' "$*" >&2
    if command -v logger >/dev/null 2>&1; then
        logger -t xray-geodata -- "$*" || true
    fi
}

fail() {
    log "$*"
    exit 1
}

download() {
    curl --fail --location --silent --show-error --retry 3 \
        --connect-timeout 15 --max-time 120 --output "$2" "$1" || fail "download failed: $1"
}

verify_file() {
    local path="$1" file="$2" digest name extra actual
    [[ -s "$path" ]] || return 1
    read -r digest name extra <"$STAGE/$file.sha256sum" || return 1
    [[ "$digest" =~ ^[[:xdigit:]]{64}$ && "$name" == "$file" && -z "$extra" ]] || return 1
    actual=$(sha256sum <"$path") || return 1
    [[ "${actual%% *}" == "${digest,,}" ]]
}

restart_xray() {
    systemctl restart xray || return 1
    # Type=simple can report a successful restart before configuration is loaded.
    sleep 2
    systemctl -q is-active xray
}

cleanup() {
    local status=$? file rollback_failed=0
    trap - EXIT
    trap '' HUP INT TERM
    if ((status != 0 && installing)); then
        for file in "${FILES[@]}"; do
            if [[ -f "$STAGE/previous/$file" ]]; then
                if ! cp -p -- "$STAGE/previous/$file" "$STAGE/$file.restore" ||
                    ! mv -fT -- "$STAGE/$file.restore" "$XRAY_DIR/$file"; then
                    rollback_failed=1
                fi
            elif ! rm -f -- "$XRAY_DIR/$file"; then
                rollback_failed=1
            fi
        done
        if ((rollback_failed)); then
            log "rollback failed; backups retained in $STAGE/previous"
            exit "$status"
        fi
        log 'update failed; restored previous GeoData'
        if ((restart_attempted)); then
            # Automatic retries may have exhausted the unit's start limit.
            systemctl reset-failed xray || log 'could not reset Xray start limit'
            restart_xray || log 'could not restart Xray with previous GeoData'
        fi
    fi
    rm -rf -- "$STAGE"
    exit "$status"
}

mkdir -p -- "$XRAY_DIR"
umask 077
# Manual and scheduled updates must not replace the same files concurrently.
command -v flock >/dev/null || fail 'flock is required for GeoData updates'
exec 9>>"$XRAY_DIR/.geodata.lock"
flock -n -E 75 9 || {
    [[ $? == 75 ]] || fail 'could not lock GeoData directory'
    log 'another GeoData update is running'
    exit 0
}
STAGE=$(mktemp -d "$XRAY_DIR/.geodata.XXXXXXXX")
installing=0
restart_attempted=0
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

# Pin both data files and their checksums to the same release snapshot.
download "$RELEASE_API" "$STAGE/release.json"
release=$(jq -er '.tag_name | strings | select(test("^[A-Za-z0-9][A-Za-z0-9._-]*$"))' "$STAGE/release.json") ||
    fail 'invalid GeoData release metadata'
for file in "${FILES[@]}"; do
    download "$RELEASE_URL/$release/$file" "$STAGE/$file"
    download "$RELEASE_URL/$release/$file.sha256sum" "$STAGE/$file.sha256sum"
    verify_file "$STAGE/$file" "$file" || fail "invalid checksum or empty data for $file"
done

# Validate the actual routing rules before changing any installed files.
config_hash=$(sha256sum <"$XRAY_CONFIG") || fail 'could not read the Xray configuration'
if ! XRAY_LOCATION_ASSET="$STAGE" "$XRAY_BIN" run -test -config "$XRAY_CONFIG" >"$STAGE/config-test.log" 2>&1; then
    fail 'candidate GeoData failed Xray configuration validation; keeping installed files'
fi

mkdir -- "$STAGE/previous"
changed=0
for file in "${FILES[@]}"; do
    target="$XRAY_DIR/$file"
    if [[ -L "$target" || ( -e "$target" && ! -f "$target" ) ]]; then
        fail "not a regular file: $target"
    fi
    if ! cmp -s -- "$STAGE/$file" "$target"; then
        changed=1
    fi
done
if ((!changed)); then
    log "release $release already installed"
    exit 0
fi
for file in "${FILES[@]}"; do
    if [[ -f "$XRAY_DIR/$file" ]]; then
        cp -p -- "$XRAY_DIR/$file" "$STAGE/previous/$file" || fail "could not back up $file"
    fi
    chmod 0644 "$STAGE/$file"
done
was_active=0
if systemctl -q is-active xray; then was_active=1; fi
[[ $(sha256sum <"$XRAY_CONFIG") == "$config_hash" ]] || fail 'Xray configuration changed during update'

installing=1
for file in "${FILES[@]}"; do
    mv -fT -- "$STAGE/$file" "$XRAY_DIR/$file" || fail "could not install $file"
    verify_file "$XRAY_DIR/$file" "$file" || fail "installed $file failed checksum verification"
done
if ((was_active)); then
    restart_attempted=1
    restart_xray || fail 'Xray failed to restart after updating GeoData'
fi
installing=0
log "installed validated release $release"
