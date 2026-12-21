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

db_disaster_recovery() {
    # Run an backup or restoration of determined db. Backup logic is the hierarchy: /var/backups/postgresql/${DB_HOSTNAME}/${DB_DBNM}/${DB_SCHEMA}
    # [MANDATORY] $1 action             :: choose between [backup | restore]. Default: backup
    # [MANDATORY] $2 action_type        :: choose between [full | partial]. If partial, you should set the schema or it uses the default. Default: full
    # [MANDATORY] $3 server_hostname    :: specific name used in in the hierarchy
    # [OPTIONAL]  $4 schema             :: Need to be setted if action_type is partial. If not provided, uses the default value $FORGE_SYSTEM_NAME
    # ...
    # [OPTIONAL]  $DB_JOBS              ::
    # [OPTIONAL]  $DB_BACKUP_TARGET_DIR ::

    local action="${1:-backup}"
    [[ $action == backup || $action == restore ]] || { print_banner "Action '${action}' not found. DO NOTHING." >&2; return 1; }

    local action_type="${2:-full}"
    [[ $action_type == full || $action_type == partial ]] || { print_banner "Type '${action_type}' invalid (use full|partial)." >&2; return 1; }

    local server_hostname="${3:-$FORGE_TRGSRV_TARGET_SERVER_DB_HOSTNAME}"
    if [[ -z "${server_hostname// /}" ]]; then
        echo "Error: server_hostname cannot be empty or whitespace." >&2
        return 1
    fi

    local schema="${4:-$FORGE_SYSTEM_NAME}"  # FIXME: could be FORGE_SYSTEM_ACRONYM (see env.sh:L51)
    local host="${5:-$FORGE_PGPASS_PRIMARY_ADM_HOST}"
    local port="${6:-$FORGE_PGPASS_PRIMARY_ADM_PORT}"
    local db="${7:-$FORGE_PGPASS_PRIMARY_ADM_DBNM}"
    local user="${8:-$FORGE_PGPASS_PRIMARY_ADM_USER}"
    local -a pw=()
    [[ -z $PGPASSFILE ]] && pw=(env "PGPASSWORD=${9:-$FORGE_PGPASS_PRIMARY_ADM_PASS}")
    local -a conn=(-U "$user" -w -h "$host" -p "$port" -d "$db")

    local jobs="${DB_JOBS:-4}"

    local BASE_TARGET_DIR="${DB_BACKUP_TARGET_DIR:-$APP_PATH_BASE_DB_BACKUP}/${server_hostname}"
    local BASE_BACKUP_MNT="${APP_PATH_BASE_DB_BACKUP_SYNC}/${server_hostname}"
    
    # local TARGET_DIR="${BASE_TARGET_DIR}/${db}"
    # local BACKUP_MNT="${BASE_BACKUP_MNT}/${db}"
    local -a scope=()
    local prefix="full"
    local SCOPE_FOLDER="${db}"
    if [[ $action_type == partial ]]; then
        scope=(-n "$schema")
        prefix="partial"
        SCOPE_FOLDER="${db}/${schema}"
        
        # TARGET_DIR="${BASE_TARGET_DIR}/${db}/${schema}"
        # BACKUP_MNT="${BASE_BACKUP_MNT}/${db}/${schema}"
    fi

    # TODO validate TARGET_DIR and implement correct logic to do the backup and backup pg_hba.conf & others
    if [[ "$FORGE_DEBUG" == "1" ]]; then
        print_banner "[FORGE] Debugging variables"
        echo "action          -> ${action}"
        echo "action_type     -> ${action_type}"
        echo "server_hostname -> ${server_hostname}"
        echo "schema          -> ${schema}"
        echo "DB_JOBS         -> ${DB_JOBS}"
        echo "SCOPE_FOLDER    -> ${SCOPE_FOLDER}"
        echo "TARGET_DIR      -> ${TARGET_DIR}"
        echo "jobs            -> ${jobs}"
        echo "prefix          -> ${prefix}"
        echo "conn[@]         -> ${conn[*]}"
        echo "scope[@]        -> ${scope[*]}"
        [[ "$FORGE_DRY_RUN" == "1" ]] && return 0
    fi

    case $action in
        backup)
            # mkdir -p "$TARGET_DIR" || return 1
            # mkdir -p "$BACKUP_MNT" || return 1
            mkdir -p "${BASE_TARGET_DIR}/${SCOPE_FOLDER}" || return 1
            mkdir -p "${BASE_BACKUP_MNT}/${SCOPE_FOLDER}" || return 1
            local ts; printf -v ts '%(%Y-%m-%dT%H-%M-%S)T' -1
            local dest="${BASE_TARGET_DIR}/${SCOPE_FOLDER}/${prefix}_${ts}.bak"

            echo "[FORGE] EXECUTING $action $action_type to $dest"

            "${pw[@]}" pg_dump "${conn[@]}" "${scope[@]}" -F c -Z 6 -f "$dest" || { rm -f "$dest"; return 1; }   # don't leave a broken dump behind
            # TODO implement as rsync
            [[ ! -z "$dest" ]] && cp "$dest" "$BACKUP_MNT"
            pg_dumpall "${conn[@]}" --globals-only -f "${BASE_TARGET_DIR}/roles_and_users_${ts}.bak"
            ;;
        restore)
            # Use DB_BACKUP_FILE if given, otherwise the newest matching dump
            local dest="${DB_BACKUP_FILE:-}"
            if [[ -z $dest ]]; then
                local -a files=("${TARGET_DIR}/${prefix}_"*.bak)   # ISO timestamps sort chronologically
                dest="${files[-1]}"
            fi
            [[ -f $dest ]] || { print_banner "No backup file found: ${dest}" >&2; return 1; }

            "${pw[@]}" pg_restore --clean --if-exists -j "$jobs" "${conn[@]}" "${scope[@]}" -F c "$dest"
            ;;
    esac
}

db_pg_dump_roles_users() {
    echo "TODO implement it with pg_dumpall --globals-only"

    local host="${5:-$FORGE_PGPASS_PRIMARY_ADM_HOST}"
    local port="${6:-$FORGE_PGPASS_PRIMARY_ADM_PORT}"
    local db="${7:-$FORGE_PGPASS_PRIMARY_ADM_DBNM}"
    local user="${8:-$FORGE_PGPASS_PRIMARY_ADM_USER}"
    local -a pw=()
    [[ -z $PGPASSFILE ]] && pw=(env "PGPASSWORD=${9:-$FORGE_PGPASS_PRIMARY_ADM_PASS}")
    local -a conn=(-U "$user" -w -h "$host" -p "$port" -d "$db")

    # pg_dumpall -h localhost -U postgres --globals-only -f roles_and_users.sql
    pg_dumpall "${conn[@]}" --globals-only -f roles_and_users.sql
    
}

db_backup_os_packages() {
    # TODO implement it!
    dpkg-query -W -f='${Package}=${Version}\n' 'postgresql*'
}

db_backup_wal() {
    # Run as a systemd service or background worker pointing to an offsite/mounted backup path
    "${pw[@]}" pg_receivewal "${conn[@]}" -D /mnt/offsite_backups/wal_archive --synchronous -Z 6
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
    # FIXME backup full is without -n $DBSCHEMA option
    pg_dump -U "$DBUSER" -w -h "$DBHOST" -p "$DBPORT" -d "$DBDATABASE" -n "$DBSCHEMA" -c -C -F c -f "${BACKUP_PATH}/partial_${DBSCHEMA}_${BACKUP_TIMESTAMP}.bak"
}

db_encrypt() {
    echo "TODO implement encryptation of generated files"
}

db_restore() {
    echo "TODO restore"
    # pg_restore --clean --if-exists -U "$DBUSER" -w -h "$DBHOST" -p "$DBPORT" -d "$DBDATABASE" -n "$DBSCHEMA" -F c "${DESTINY}"

    # TODO implement a health_check query to asses that backup & restore is ok (run before, collect metrics and run after restore to compare and warn)
}

db_backup_incremental() {
    echo "TODO implement a incremental backup by schema - use pg_basebackup"


}

db_pgconf() {
    echo "TODO separate main confs"
    CONF_FILE_PATH=$(sudo -u postgres psql -t -P format=unaligned -c "SHOW config_file;")
    
    # postgresql.conf
    # max_wal_size
    # min_wal_size
    # archive_mode = on
    # archive_command = 'cp %p <path_backup_wal>\<destiny_%f>'
    # wal_level = replica
    # checkpoint_timeout = 60
    # archive_timeout = 60
}

# TODO implement backup incremental between daily backup full - keep 2 day of incremental (backup full can be corrupted)
# TODO apply Grandfather-Father-Son backup schema: Grandfather (6 or 12 months - monthly backup) - Father (4 weeks - weekly backup) - Son (7 days - daily backup)
