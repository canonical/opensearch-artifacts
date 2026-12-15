#!/usr/bin/env bash

# Reconcile the snap's optional plugins into the live OpenSearch plugin tree.
#
# OpenSearch loads every directory under OPENSEARCH_PLUGINS at JVM start, so a
# plugin the snap stages outside that tree is inert until this script links it
# in. start.sh runs this on every daemon start, which means a snap refresh --
# that rebuilds the live tree from the snap -- cannot lose or gain a plugin by
# accident.
#
# The script never removes anything it did not create: a real directory, or a
# symlink pointing outside the payload root, is left alone and reported.

set -eu

usage() {
    cat <<'EOF'
usage: optional-plugins.sh reconcile --payload-root DIR --plugins-dir DIR NAME=true|false ...

Links NAME from --payload-root into --plugins-dir when its state is exactly
"true", and unlinks it otherwise. A plugin is only ever enabled by the literal
value true. Never touches a real directory, and never replaces a symlink this
snap did not create.
EOF
}

log() {
    echo "optional-plugins: $*" >&2
}

# is_managed <link> <payload_root>
is_managed() {
    local link="$1" payload_root="$2" current root
    [ -L "${link}" ] || return 1
    current="$(readlink -f -- "${link}" 2>/dev/null)" || return 1
    root="$(readlink -f -- "${payload_root}" 2>/dev/null)" || return 1
    [ -n "${current}" ] && [ -n "${root}" ] || return 1
    case "${current}" in
        "${root}"/*) return 0 ;;
        *) return 1 ;;
    esac
}

apply() {
    local payload_root="$1" plugins_dir="$2" name="$3" state="$4"
    local source="${payload_root}/${name}"
    local link="${plugins_dir}/${name}"

    if [ "${state}" = "true" ]; then
        if [ ! -d "${source}" ]; then
            log "${name}: payload missing at ${source}; leaving it disabled"
            return 0
        fi
        if [ -L "${link}" ]; then
            if is_managed "${link}" "${payload_root}"; then
                return 0
            fi
            log "${name}: ${link} points at $(readlink "${link}"); leaving it alone"
            return 0
        fi
        if [ -e "${link}" ]; then
            log "${name}: ${link} exists and is not a symlink; leaving it alone"
            return 0
        fi
        ln -s "${source}" "${link}"
        log "${name}: linked ${link} -> ${source}"
        return 0
    fi

    if is_managed "${link}" "${payload_root}"; then
        rm -f "${link}"
        log "${name}: unlinked ${link}"
        return 0
    fi
    if [ -e "${link}" ]; then
        log "${name}: ${link} is not managed by this snap; leaving it alone"
    fi
    return 0
}

main() {
    if [ $# -eq 0 ]; then
        usage >&2
        exit 2
    fi
    case "$1" in
        reconcile) shift ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac

    local payload_root="" plugins_dir=""
    local -a pairs=()
    while [ $# -gt 0 ]; do
        case "$1" in
            --payload-root) shift; payload_root="${1:-}" ;;
            --plugins-dir) shift; plugins_dir="${1:-}" ;;
            -h|--help) usage; exit 0 ;;
            --*) usage >&2; exit 2 ;;
            *) pairs+=("$1") ;;
        esac
        shift
    done

    if [ -z "${payload_root}" ] || [ -z "${plugins_dir}" ]; then
        log "both --payload-root and --plugins-dir are required"
        exit 2
    fi
    if [ ${#pairs[@]} -eq 0 ]; then
        log "no plugins requested"
        exit 2
    fi

    local pair
    for pair in "${pairs[@]}"; do
        apply "${payload_root}" "${plugins_dir}" "${pair%%=*}" "${pair#*=}"
    done
}

main "$@"
