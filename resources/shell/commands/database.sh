#!/bin/bash

db_script() {
    local DBHOST=$1
    local DBPORT=$2
    local DBDATABASE=$3
    local DBUSER=$4
    local DBSCRIPT=$5
    local FORGESYS_SCRIPT=$6
    local FORGESYSPATH
    FORGESYSPATH=$(pwd)

    print_banner "[FORGE] db vars: forgesyspath=$FORGESYSPATH -h $DBHOST -p $DBPORT -d $DBDATABASE -U $DBUSER -f $DBSCRIPT"
    psql -v forgesyspath="$FORGESYSPATH" -v forgesys_script="$FORGESYS_SCRIPT" -h "$DBHOST" -p "$DBPORT" -d "$DBDATABASE" -U "$DBUSER" -f "$DBSCRIPT"
}

db_backup_resotre() {
    # local ACTION="${1:-backup}"
    # local ACTION_TYPE="${2:-full}"
    # local DBHOST=${3:-$FORGE_PGPASS_PRIMARY_ADM_HOST}
    # local DBPORT=${4:-$FORGE_PGPASS_PRIMARY_ADM_PORT}
    # local DBDATABASE=${5:-$FORGE_PGPASS_PRIMARY_ADM_DBNM}
    # local DBUSER=${6:-$FORGE_PGPASS_PRIMARY_ADM_USER}
    # if [ -z "$PGPASSFILE" ]; then
    #     local DBPASS=${7:-$FORGE_PGPASS_PRIMARY_ADM_PASS}
    #     local PGPASSFILE=<(echo "${DBHOST}:${DBPORT}:${DBDATABASE}:${DBUSER}:${DBPASS}")
    # fi
    # local DBSCHEMA=${8:-$FORGE_SYSTEM_NAME} # FIXME can be replaced by FORGE_SYSTEM_ACRONYM (see discussion in env.sh:L51)
    # local BACKUP_TIMESTAMP=""
    # BACKUP_TIMESTAMP=$(date +"%Y-%m-%dT%H-%M-%S")
    # local BACKUP_PATH="../data/dump/${DBSCHEMA}"
    # mkdir -p "${BACKUP_PATH}"

    # local DESTINY=""
    # if [[ "${ACTION_TYPE}" == "full" ]]; then
    #     DESTINY="${BACKUP_PATH}/full_${BACKUP_TIMESTAMP}.bak"
    # else
    #     DESTINY="${BACKUP_PATH}/partial_${DBSCHEMA}_${BACKUP_TIMESTAMP}.bak"
    # fi

    # case "$ACTION" in
    #     "backup")
    #         if [[ "${ACTION_TYPE}" == "full" ]]; then
    #             pg_dump -U "$DBUSER" -w -h "$DBHOST" -p "$DBPORT" -d "$DBDATABASE" -c -C -F c -f "${DESTINY}"
    #         else
    #             pg_dump -U "$DBUSER" -w -h "$DBHOST" -p "$DBPORT" -d "$DBDATABASE" -n "$DBSCHEMA" -c -C -F c -f "${DESTINY}"
    #         fi
    #         ;;
    #     "restore")
    #         if [[ "${ACTION_TYPE}" == "full" ]]; then
    #             pg_restore --clean --if-exists -U "$DBUSER" -w -h "$DBHOST" -p "$DBPORT" -d "$DBDATABASE" -F c "${DESTINY}"
    #         else
    #             pg_restore --clean --if-exists -U "$DBUSER" -w -h "$DBHOST" -p "$DBPORT" -d "$DBDATABASE" -n "$DBSCHEMA" -F c "${DESTINY}"
    #         fi
    #         ;;
    #     *)
    #         print_banner "Action ${ACTION} not found. DO NOTHING."
    #         ;;
    # esac

    local action="${1:-backup}"
    local type="${2:-full}"                 # full | partial
    local host="${3:-$FORGE_PGPASS_PRIMARY_ADM_HOST}"
    local port="${4:-$FORGE_PGPASS_PRIMARY_ADM_PORT}"
    local db="${5:-$FORGE_PGPASS_PRIMARY_ADM_DBNM}"
    local user="${6:-$FORGE_PGPASS_PRIMARY_ADM_USER}"
    local schema="${8:-$FORGE_SYSTEM_NAME}"  # FIXME: could be FORGE_SYSTEM_ACRONYM (see env.sh:L51)
    local dir="${DB_BACKUP_DIR:-../data/dump}/${schema}"
    local jobs="${DB_JOBS:-4}"

    # Validate early
    [[ $action == backup || $action == restore ]] || {
        print_banner "Action '${action}' not found. DO NOTHING." >&2; return 1; }
    [[ $type == full || $type == partial ]] || {
        print_banner "Type '${type}' invalid (use full|partial)." >&2; return 1; }

    # Password: only inject PGPASSWORD for the child process if no PGPASSFILE is set
    local -a pw=()
    [[ -z $PGPASSFILE ]] && pw=(env "PGPASSWORD=${7:-$FORGE_PGPASS_PRIMARY_ADM_PASS}")

    # Shared arguments
    local -a conn=(-U "$user" -w -h "$host" -p "$port" -d "$db")
    local -a scope=()
    [[ $type == partial ]] && scope=(-n "$schema")

    local prefix="full"
    [[ $type == partial ]] && prefix="partial_${schema}"

    case $action in
        backup)
            mkdir -p "$dir" || return 1
            local ts; printf -v ts '%(%Y-%m-%dT%H-%M-%S)T' -1   # no fork to `date`
            local dest="${dir}/${prefix}_${ts}.bak"

            "${pw[@]}" pg_dump "${conn[@]}" "${scope[@]}" -F c -Z 6 -f "$dest" \
                || { rm -f "$dest"; return 1; }   # don't leave a broken dump behind
            ;;
        restore)
            # Use DB_BACKUP_FILE if given, otherwise the newest matching dump
            local dest="${DB_BACKUP_FILE:-}"
            if [[ -z $dest ]]; then
                local -a files=("${dir}/${prefix}_"*.bak)   # ISO timestamps sort chronologically
                dest="${files[-1]}"
            fi
            [[ -f $dest ]] || { print_banner "No backup file found: ${dest}" >&2; return 1; }

            "${pw[@]}" pg_restore --clean --if-exists -j "$jobs" \
                "${conn[@]}" "${scope[@]}" -F c "$dest"
            ;;
    esac
}

db_backup_full() {
    local BACKUP_TIMESTAMP=$(date +"%Y-%m-%dT%H-%M-%S")
    local DBHOST=${1:-$FORGE_PGPASS_PRIMARY_ADM_HOST}
    local DBPORT=${2:-$FORGE_PGPASS_PRIMARY_ADM_PORT}
    local DBDATABASE=${3:-$FORGE_PGPASS_PRIMARY_ADM_DBNM}
    local DBUSER=${4:-$FORGE_PGPASS_PRIMARY_ADM_USER}
    if [ -z "$PGPASSFILE" ]; then
        local DBPASS=${5:-$FORGE_PGPASS_PRIMARY_ADM_PASS}
        local PGPASSFILE=<(echo "${DBHOST}:${DBPORT}:${DBDATABASE}:${DBUSER}:${DBPASS}")
    fi
    local BACKUP_PATH="../data/dump/full/"
    mkdir -p "${BACKUP_PATH}"
    echo "Backup full postgres from database ${DBDATABASE}"
    pg_dump -U "$DBUSER" -w -h "$DBHOST" -p "$DBPORT" -d "$DBDATABASE" -c -C -F c -f "${BACKUP_PATH}/full_${BACKUP_TIMESTAMP}.bak"
}

db_backup_partial() {
    # $1 :: database
    # $2 :: schema

    local BACKUP_TIMESTAMP=$(date +"%Y-%m-%dT%H-%M-%S")
    local DBHOST=${1:-$FORGE_PGPASS_PRIMARY_ADM_HOST}
    local DBPORT=${2:-$FORGE_PGPASS_PRIMARY_ADM_PORT}
    local DBDATABASE=${3:-$FORGE_PGPASS_PRIMARY_ADM_DBNM}
    local DBUSER=${4:-$FORGE_PGPASS_PRIMARY_ADM_USER}
    if [ -z "$PGPASSFILE" ]; then
        local DBPASS=${5:-$FORGE_PGPASS_PRIMARY_ADM_PASS}
        local PGPASSFILE=<(echo "${DBHOST}:${DBPORT}:${DBDATABASE}:${DBUSER}:${DBPASS}")
    fi
    local DBSCHEMA=${6:-$FORGE_SYSTEM_NAME} # FIXME can be replaced by FORGE_SYSTEM_ACRONYM (see discussion in env.sh:L51)
    local BACKUP_PATH="../data/dump/${DBSCHEMA}"
    mkdir -p "${BACKUP_PATH}"

    echo "Backup partial by schema: $DBSCHEMA"
    pg_dump -U "$DBUSER" -w -h "$DBHOST" -p "$DBPORT" -d "$DBDATABASE" -n "$DBSCHEMA" -c -C -F c -f "${BACKUP_PATH}/partial_${DBSCHEMA}_${BACKUP_TIMESTAMP}.bak"
}

db_backup_restore() {
    echo "TODO restore"

    # TODO implement a health_check query to asses that backup & restore is ok (run before, collect metrics and run after restore to compare and warn)
}

db_backup_incremental() {
    echo "TODO implement a incremental backup by schema - use pg_basebackup"


}


pgconf() {
    echo "TODO separate main confs"
    # postgresql.conf
    # max_wal_size
    # min_wal_size
    # archive_mode = on
    # archive_command = 'cp %p <path_backup_wal>\<destiny_%f>'
    # wal_level = replica
    # checkpoint_timeout = 60
    # archive_timeout = 60
}

# TODO implement backup incremental between daily backup full - keep 2 day of uincremental (backup full can be corrupted)
