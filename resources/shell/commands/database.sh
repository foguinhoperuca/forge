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
    # Run a backup or restoration of determined db.
    # Hierarchy: ${APP_PATH_BASE_DB_BACKUP}/${server_hostname}/${db}[/${schema}]/daily/<action_type>_<ts>.bak
    # [MANDATORY] $1 action             :: choose between [backup | restore]. Default: backup
    # [MANDATORY] $2 action_type        :: choose between [full | partial]. If partial, you should set the schema or it uses the default. Default: full
    # [MANDATORY] $3 server_hostname    :: specific name used in in the hierarchy
    # [OPTIONAL]  $4 db                 :: Database name (dbnm). If not provided, uses the default value $FORGE_PGPASS_PRIMARY_ADM_DBNM
    # [OPTIONAL]  $5 schema             :: Need to be setted if action_type is partial. If not provided, uses the default value $FORGE_SYSTEM_NAME
    # [OPTIONAL]  $DB_HOST              :: Default: $FORGE_PGPASS_PRIMARY_ADM_HOST
    # [OPTIONAL]  $DB_PORT              :: Default: $FORGE_PGPASS_PRIMARY_ADM_PORT
    # [OPTIONAL]  $DB_USER              :: Default: $FORGE_PGPASS_PRIMARY_ADM_USER
    # [OPTIONAL]  $DB_PASS              :: Default: $FORGE_PGPASS_PRIMARY_ADM_PASS (used when PGPASSFILE is unset)
    # [OPTIONAL]  $DB_JOBS              :: Default: 4
    # [OPTIONAL]  $DB_BACKUP_TARGET_DIR :: Default: $APP_PATH_BASE_DB_BACKUP
    # [OPTIONAL]  $LOCAL_ROOT           :: Default: ${DB_BACKUP_TARGET_DIR:-$APP_PATH_BASE_DB_BACKUP}
    # [OPTIONAL]  $REMOTE_ROOT          :: Default: $APP_PATH_BASE_DB_BACKUP_SYNC
    # [OPTIONAL]  $BASE_TARGET_DIR      :: Default: ${LOCAL_ROOT}/${server_hostname}

    local ts; printf -v ts '%(%Y-%m-%dT%H-%M-%S)T' -1

    local action="${1:-backup}"
    [[ $action == backup || $action == restore ]] || { print_banner "Action '${action}' not found. DO NOTHING." >&2; return 1; }

    local action_type="${2:-full}"
    [[ $action_type == full || $action_type == partial ]] || { print_banner "Type '${action_type}' invalid (use full|partial)." >&2; return 1; }

    local server_hostname="${3:-$FORGE_TRGSRV_TARGET_SERVER_DB_HOSTNAME}"
    if [[ -z "${server_hostname// /}" ]]; then
        echo "Error: server_hostname cannot be empty or whitespace." >&2
        return 1
    fi

    local db="${4:-$FORGE_PGPASS_PRIMARY_ADM_DBNM}"
    local schema="${5:-$FORGE_SYSTEM_NAME}"

    local DB_JOBS="${DB_JOBS:-4}"
    local LOCAL_ROOT="${LOCAL_ROOT:-${DB_BACKUP_TARGET_DIR:-$APP_PATH_BASE_DB_BACKUP}}"
    local REMOTE_ROOT="${REMOTE_ROOT:-$APP_PATH_BASE_DB_BACKUP_SYNC}"
    local BASE_TARGET_DIR="${BASE_TARGET_DIR:-${LOCAL_ROOT}/${server_hostname}}"
    local -a pw=()
    [[ -z ${PGPASSFILE:-} ]] && pw=(env "PGPASSWORD=${DB_PASS:-$FORGE_PGPASS_PRIMARY_ADM_PASS}")
    local -a conn=(-U "${DB_USER:-$FORGE_PGPASS_PRIMARY_ADM_USER}" -w -h "${DB_HOST:-$FORGE_PGPASS_PRIMARY_ADM_HOST}" -p "${DB_PORT:-$FORGE_PGPASS_PRIMARY_ADM_PORT}")

    local -a scope=()
    local scope_folder="${db}"
    if [[ $action_type == partial ]]; then
        scope=(-n "$schema" -b)   # -b ensures Large Objects (BLOBs) are included in partial dumps
        scope_folder="${db}/${schema}"
    fi

    local target_dir="${BASE_TARGET_DIR}/${scope_folder}"
    local dest="${target_dir}/${action_type}_${ts}.bak"

    if [[ "${FORGE_DEBUG:-0}" == "1" ]]; then
        print_banner "[FORGE] Debugging variables"
        echo "action          -> ${action}"
        echo "action_type     -> ${action_type}"
        echo "server_hostname -> ${server_hostname}"
        echo "db              -> ${db}"
        echo "schema          -> ${schema}"

        echo "scope_folder    -> ${scope_folder}"
        echo "target_dir      -> ${target_dir}"
        echo "dest            -> ${dest}"
        echo "conn[@]         -> ${conn[*]}"
        echo "scope[@]        -> ${scope[*]}"

        [[ "${FORGE_DRY_RUN:-0}" == "1" ]] && { echo "----- [FORGE] DRY_RUN: ${FORGE_DRY_RUN} - EXITING DB DISASTER RECOVERY... -----"; return 0; }
    fi

    case $action in
        backup)
            mkdir -p "$target_dir" || return 1

            "${pw[@]}" pg_dump "${conn[@]}" -d "${db}" "${scope[@]}" -F c -Z 6 -f "$dest" || { rm -f "$dest"; return 1; }
            pg_restore --list "$dest" > /dev/null || { rm -f "$dest"; return 1; }
            rotate_and_sync_backup "$dest" "$REMOTE_ROOT" "$LOCAL_ROOT"
            ;;
        restore)
            local dest="${DB_BACKUP_FILE:-}"
            if [[ -z $dest ]]; then
                # Look inside daily/ first, fallback to target_dir root
                local -a files=("${target_dir}/daily/${action_type}_"*.bak)
                [[ -f "${files[0]}" ]] || files=("${target_dir}/${action_type}_"*.bak)
                dest="${files[-1]}"
            fi
            [[ -f $dest ]] || { print_banner "No backup file found: ${dest}" >&2; return 1; }

            "${pw[@]}" pg_restore --clean --if-exists -j "$DB_JOBS" "${conn[@]}" "${scope[@]}" -F c "$dest"
            echo "RESTORE success on ${ts}"
            ;;
    esac
}

rotate_and_sync_backup() {
    # Generalized tier pruner: matches any file sharing the same "<prefix>_" and ".<ext>"
    # Example: "full_2026-12-28T13-00-00.bak" -> matches "full_*.bak"
    #          "roles_and_users_2026-12-28T13-00-00.sql" -> matches "roles_and_users_*.sql"
    #          "conf_2026-12-28T13-00-00.tar.gz" -> matches "conf_*.tar.gz"
    prune_tier() {
        local tier_dir="$1"
        local keep_count="$2"
        local glob_pattern="$3"
        local -a old_files=()

        # Enable nullglob locally so unmatched globs expand to empty instead of literal strings
        shopt -s nullglob
        local -a all_matches=("$tier_dir"/$glob_pattern)
        shopt -u nullglob

        (( ${#all_matches[@]} == 0 )) && return 0

        if (( keep_count <= 0 )); then
            [[ "${FORGE_DRY_RUN:-0}" != "1" ]] && rm -f "${all_matches[@]}"
            return 0
        fi

        mapfile -t old_files < <(ls -1t "${all_matches[@]}" 2>/dev/null | tail -n +"$((keep_count + 1))")

        if [[ "${FORGE_DEBUG:-0}" == "1" ]]; then
            print_banner "[FORGE] Prune tier"
            echo "tier_dir     -> ${tier_dir} (${glob_pattern})"
            echo "keep_count   -> ${keep_count}"
            echo "glob_pattern -> ${glob_pattern}"
            echo "old_files[*] -> ${old_files[*]:-none}"
        fi

        if (( ${#old_files[@]} > 0 )) && [[ "${FORGE_DRY_RUN:-0}" != "1" ]]; then
            rm -f "${old_files[@]}"
        fi
    }

    local local_file="$1"
    local remote_root="${2:-$APP_PATH_BASE_DB_BACKUP_SYNC}" # FIXME: for testing: /mnt/backups/pg_gfs
    local local_root="${3:-$APP_PATH_BASE_DB_BACKUP}"
    local local_keep_days="${4:-7}"     # Local disk: keep 7 daily backups
    local remote_daily="${5:-7}"        # 7 daily
    local remote_weekly="${6:-4}"       # 4 weekly (Sunday)
    local remote_monthly="${7:-12}"     # 12 monthly (1st of month)

    if [[ ! -s "$local_file" ]]; then
        echo "ERROR: Backup file '$local_file' is missing or empty." >&2
        return 1
    fi

    local local_dir filename rel_path remote_dir
    local_dir="$(dirname "$local_file")"
    filename="$(basename "$local_file")"

    # Normalize trailing slashes and extract relative path -> <HOSTNAME>/<DATABASE_NAME>[/<SCHEMA>]
    local_root="${local_root%/}"
    remote_root="${remote_root%/}"
    rel_path="${local_dir#${local_root}/}"
    remote_dir="${remote_root}/${rel_path}"

    # Derive generalized glob pattern from filename:
    # Splits "<prefix>_<YYYY-MM-DDTHH-MM-SS>.<ext>" into "<prefix>_*.<ext>"
    local file_prefix file_ext file_glob
    file_prefix="${filename%%_[0-9][0-9][0-9][0-9]-*}"
    file_ext="${filename#*.}"
    if [[ "$file_prefix" != "$filename" && "$file_ext" != "$filename" ]]; then
        file_glob="${file_prefix}_*.${file_ext}"
    else
        # Fallback if filename doesn't follow <prefix>_<YYYY-...>.<ext>
        file_glob="*.${filename##*.}"
    fi

    local day_of_week day_of_month
    day_of_week="$(date +%u)"   # 1=Monday ... 7=Sunday
    day_of_month="$(date +%d)"  # 01..31

    if [[ "${FORGE_DEBUG:-0}" == "1" ]]; then
        print_banner "[FORGE] show ROTATE BACKUP variables"
        echo "local_file      -> ${local_file}"
        echo "local_root      -> ${local_root}"
        echo "remote_root     -> ${remote_root}"
        echo "local_keep_days -> ${local_keep_days}"
        echo "remote_daily    -> ${remote_daily}"
        echo "remote_weekly   -> ${remote_weekly}"
        echo "remote_monthly  -> ${remote_monthly}"
        echo "---"
        echo "local_dir       -> ${local_dir}"
        echo "filename        -> ${filename}"
        echo "rel_path        -> ${rel_path}"
        echo "remote_dir      -> ${remote_dir}"
        echo "---"
        echo "file_prefix     -> ${file_prefix}"
        echo "file_ext        -> ${file_ext}"
        echo "file_glob       -> ${file_glob}"
        echo "---"
        echo "day_of_week     -> ${day_of_week}"
        echo "day_of_month    -> ${day_of_month}"

        [[ "${FORGE_DRY_RUN:-0}" == "1" ]] && { echo "----- [FORGE] DRY_RUN: ${FORGE_DRY_RUN} - EXITING... -----"; return 0; }
    fi

    # =========================================================================
    # STAGE 1: Offsite Copy & Full GFS Rotation on REMOTE Mount (/mnt/...)
    # =========================================================================
    if mountpoint -q "$remote_root" || [[ -d "$remote_root" ]]; then
        mkdir -p "$remote_dir/daily" "$remote_dir/weekly" "$remote_dir/monthly"

        if cp -f "$local_file" "$remote_dir/daily/$filename"; then
            [[ "$day_of_week" == "7" ]]   && cp -f "$remote_dir/daily/$filename" "$remote_dir/weekly/$filename"
            [[ "$day_of_month" == "01" ]] && cp -f "$remote_dir/daily/$filename" "$remote_dir/monthly/$filename"

            prune_tier "$remote_dir/daily"   "$remote_daily"   "$file_glob"
            prune_tier "$remote_dir/weekly"  "$remote_weekly"  "$file_glob"
            prune_tier "$remote_dir/monthly" "$remote_monthly" "$file_glob"
        else
            echo "WARNING: Failed to copy '$filename' to '$remote_dir'. Keeping local copy safe." >&2
        fi
    else
        echo "WARNING: Remote mount '$remote_root' is unavailable. Skipping offsite sync." >&2
    fi

    # =========================================================================
    # STAGE 2: Short 7-Day Local Retention on Database Disk (/var/backups/...)
    # =========================================================================
    mkdir -p "$local_dir/daily"
    ln -f "$local_file" "$local_dir/daily/$filename"
    rm -f "$local_file"

    prune_tier "$local_dir/daily" "$local_keep_days" "$file_glob"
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
