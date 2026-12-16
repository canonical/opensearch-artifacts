#!/usr/bin/env bash

set -eu


# source "${OPS_ROOT}"/helpers/snap-logger.sh "daemon"
source "${OPS_ROOT}"/helpers/snap-interfaces.sh
source "${OPS_ROOT}"/sys/set-sys-config.sh


usage() {
cat << EOF
usage: start.sh --init-security yes --admin-password ...
To be ran / setup once per cluster.
--init-security   (Optional)    Enum of either: yes (default), no . Should be ran ONCE per cluster IF security enabled.
--admin-password  (Optional)    Passphrase of the admin key
--help                          Shows help menu
EOF
}


# Args
init_security=""
admin_password=""


# Args handling
function parse_args () {
    # init-security boolean - from the charm, this should be based on a flag on the app data bag.
    init_security="$(snapctl get init-security)"
    admin_password="$(snapctl get admin-password)"
}

function set_defaults () {
    if [ -z "${init_security}" ] || [ "${init_security}" != "no" ]; then
        init_security="yes"
    fi
}

# Since the daemon is running under snap_daemon:snap_daemon
# It cannot access the QAT VFIO devices that are owned by
# root:qat.
# One solution would be adding the group qat to the user
# snap_daemon but as of now, snapd does not allow to do that.
# The solution is to give the group snap_daemon this access
# by ACL.
# All VFIO devices owned by the group qat will be configured
# to allow RW access for snap_daemon group.
function configure_qat() {
    [ "${SNAP_ARCH}" = "amd64" ] || return 0

    qat_group="qat"
    if $(getent group "${qat_group}" >/dev/null); then
      find /dev/vfio/ -maxdepth 1 -group "${qat_group}" \
        -exec ${SNAP}/usr/bin/setfacl -m group:snap_daemon:rw {} \;
    fi
}

# Optional plugins ship in the snap but stay out of the live plugin tree until
# their snap config key is exactly "true". This runs at every daemon start, so
# a snap refresh (which rebuilds the live tree from the snap) cannot change
# what the node loads.
OPTIONAL_PLUGINS=(analysis-icu)

apply_optional_plugins() {
    local args=() plugin state
    for plugin in "${OPTIONAL_PLUGINS[@]}"; do
        state="$(snapctl get "plugins.${plugin}.enabled")"
        if [ "${state}" != "true" ]; then
            state="false"
        fi
        args+=("${plugin}=${state}")
    done
    "${SNAP}"/usr/bin/setpriv \
        --clear-groups \
        --reuid snap_daemon \
        --regid snap_daemon -- \
        "${OPS_ROOT}"/optional-plugins.sh reconcile \
            --payload-root "${SNAP}/usr/share/opensearch/optional-plugins" \
            --plugins-dir "${OPENSEARCH_PLUGINS}" \
            "${args[@]}"
}

function start_opensearch () {
    exit_if_missing_perm "log-observe"
    exit_if_missing_perm "mount-observe"
    exit_if_missing_perm "sys-fs-cgroup-service"
    exit_if_missing_perm "system-observe"

    warn_if_missing_perm "process-control"

    configure_qat

    # Revert skips post-refresh, so select this revision's bundled CAs before Java starts.
    bash "${OPS_ROOT}/helpers/refresh-trust-store.sh"

    # A start interrupted while OpenSearch creates its keystore (e.g. a restart
    # right after install) leaves this file behind, and every later start then
    # fails on it. No other OpenSearch process runs at this point.
    rm -f "${OPENSEARCH_PATH_CONF}/opensearch.keystore.tmp"

    # A plugin the snap did not manage must never stop the node from starting.
    apply_optional_plugins || echo "optional plugin reconcile failed; starting without it" >&2

    "${SNAP}"/usr/bin/setpriv \
        --clear-groups \
        --reuid snap_daemon \
        --regid snap_daemon -- \
        "${OPENSEARCH_BIN}"/opensearch
}


parse_args
set_defaults

start_opensearch
