#!/usr/bin/env bash

set -eu

source "${OPS_ROOT}"/helpers/set-conf.sh

function fetch_exporter_args () {
    local conf="${OPENSEARCH_DASHBOARDS_PATH_CONF}/opensearch_dashboards.yml"

    DASHBOARDS_HOST=$( get_yaml_prop "${conf}" "server.host" )
    DASHBOARDS_PORT=$( get_yaml_prop "${conf}" "server.port" )
    DASHBOARDS_USER=$( get_yaml_prop "${conf}" "opensearch.username" )
    DASHBOARDS_PASSWORD=$( get_yaml_prop "${conf}" "opensearch.password" )
    DASHBOARDS_HOST="${DASHBOARDS_HOST:-localhost}"
    DASHBOARDS_PORT="${DASHBOARDS_PORT:-5601}"
    DASHBOARDS_USER="${DASHBOARDS_USER:-kibanaserver}"
    DASHBOARDS_PASSWORD="${DASHBOARDS_PASSWORD:-kibanaserver}"
    SCHEME=$(snapctl get scheme)
}

function start_exporter () {
    OPENSEARCH_DASHBOARDS_USER="${DASHBOARDS_USER}" \
    OPENSEARCH_DASHBOARDS_PASSWORD="${DASHBOARDS_PASSWORD}" \
    exec "${SNAP}"/usr/bin/setpriv \
        --clear-groups \
        --reuid snap_daemon \
        --regid snap_daemon -- \
        ${OPENSEARCH_DASHBOARDS_DEPS_BIN}/prometheus-opensearch-dashboards-exporter \
        --url ${SCHEME}://${DASHBOARDS_HOST}:${DASHBOARDS_PORT}
}


fetch_exporter_args
start_exporter
