#!/bin/bash

export FORGE_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
echo "Setted FORGE_PATH to $FORGE_PATH"
if [[ "$FORGE_PATH" == "." ]];
then
    export FORGE_PATH="$FORGE_PATH/forge"
    echo "Setted FORGE_PATH to $FORGE_PATH **INSTEAD OF** ."
fi

source "$FORGE_PATH"/lib/var.sh
source "$FORGE_PATH"/lib/utils.sh
source "$FORGE_PATH"/commands/env.sh
source "$FORGE_PATH"/commands/database.sh
source "$FORGE_PATH"/commands/deployment.sh
source "$FORGE_PATH"/commands/monitoring.sh

show_help() {
    print_banner "[FORGE] Help Usage:"
    echo "TODO implement it!"

    # TODO better usage message - USE A HEREDOC
    echo "-----------"
    echo "[FORGE] DIRNAME......: $(dirname "$0")"
    echo "[FORGE] BASH_SOURCE..: $("${BASH_SOURCE[0]}")"
    echo "[FORGE] FORGE_PATH...: $FORGE_PATH"
    echo "-----------"

    echo "[FORGE] USAGE: [show | unenv | env | githook | terraform]. $1 *NOT* found!!"
    echo "- show with parameters -p -> show sensitive (password) data; -b -> do a break in the end"
    echo "- unenv"
    echo "- env [local | dev | stage | prod] <OPTIONAL_GIT_REPOS> <OPTIONAL_GIT_BRANCH>. GIT_REPOS default is backend; GIT_BRANCH default is same as TARGET_ENV: (now is $TARGET_ENV)."
    echo "- genenv [local | dev | stage | prod | all]"
    # echo "- githook - only used by post-receive script"
    echo "- deploy"
    echo "- terraform - prepare devops"
    echo "- is_mounted - validate if mount point is online"
    echo "- db_script <DB_SCRIPT> [admin|adm|""] - execute <DB_SCRIPT> as admin or not"
    echo "- db_backup_full - create a backup full from database"
}

# TODO use _forge inside mount_etna.sh to add custom completation
_forge_completation() {
    local cur prev opts

    COMPREPLY=()

    cur="${COMP_WORDS[COMP_CWORD]}"
    prev="${COMP_WORDS[COMP_CWORD-1]}"

    cmd="${COMP_WORDS[1]}"
    opts="option1 option2 --help --version"

    local commands="show unenv env genenv cp-secrets encrypt_multiple python_deploy deploy etc_terraform apache_terraform dev_terraform terraform genesis is_mounted db_script db_backup"

    COMPREPLY=($(compgen -W "${commands}"))
}
complete -F _forge_completation erupt

# TODO use getopts to transform the recurring cases into one command with parameters like -p and so on
erupt() {
    case $1 in
        "show")
            local MAIN_SHOW_SENSITIVE=false
            local MAIN_PERSIST=false
            local MAIN_DO_BREAK=false
            shift
            OPTIND=1
            while getopts ":spbh" opt "$@"; do
                case ${opt} in
                    h )
                        show_help "$@"
                        exit 0
                        ;;
                    s )
                        MAIN_SHOW_SENSITIVE=true
                        ;;
                    p )
                        MAIN_PERSIST=true
                        ;;
                    b )
                        MAIN_DO_BREAK=true
                        ;;
                    \? )
                        echo "Invalid option: -$OPTARG" >&2
                        exit 1
                        ;;
                    : )
                        echo "Error: Option -$OPTARG requires an argument value" >&2
                        ;;
                esac
            done
            show_env $MAIN_SHOW_SENSITIVE $MAIN_PERSIST $MAIN_DO_BREAK
            shift $((OPTIND -1))
            ;;
        "unenv")
            unset_symbolic_link
            unset_vars
            [[ -n "$VIRTUAL_ENV" ]] && deactivate
            show_env "true" "true"
            ;;
        "env")
            if [[ " ${WORKFLOW_ENVS_AVAILABLE[*]} " =~ [[:space:]]$2[[:space:]] ]]; then
                unset_vars
                set_vars "$2" "$3" "$4"
                set_vars_by_env
                set_symbolic_link
                [[ "$FORGE_DEBUG" == "1" ]] && show_env "PWD" || :
                echo "FIXME FORGE_DEBUG $FORGE_DEBUG"
            else
                echo "ENV USAGE: [${WORKFLOW_ENVS_AVAILABLE[*]}]. $2 *NOT* found!!"
            fi
            [[ -z "$VIRTUAL_ENV" ]] && source forge/.venv/bin/activate
            ;;
        "genenv")
            [[ "$FORGE_DEBUG" == "1" ]] && echo "${WORKFLOW_ENVS_AVAILABLE[@]}" || :
            for ENV_TRG in "${WORKFLOW_ENVS_AVAILABLE[@]}"; do
                # if [[ "$2" == @(local|dev|stage|prod) ]];
                if [[ " ${WORKFLOW_ENVS_AVAILABLE[*]} " =~ [[:space:]]$2[[:space:]] ]]; then
                    print_banner "Genereting env for valid: $2"
                    generate_conf_file "$2" "$3"
                    break
                fi

                if [[ "$ENV_TRG" != @(edge|upstream) && "$2" == @(all|ALL) ]]; then
                    print_banner "|| Genereting env files for $ENV_TRG"
                    generate_conf_file "$ENV_TRG" "$3"
                fi
            done
            ;;
		"persist_secrets")
			persist_secrets
			;;
        "cp-secrets")
            cp_secrets "$2" "$3"
            ;;
        "encrypt_multiple")
            encrypt_multiple;;
        # "githook") githook $2 $3 $4;;
        "python_deploy")
            deploy_venv
            deploy_collectstatic
            ;;
        "app_deploy")
            deploy_venv
            deploy_collectstatic
            deploy_db
            # TODO restart/deploy apache (web server)
            ;;
        "deploy")
            deploy
            ;;
        "etc_terraform")
            set_vars "$2" "" ""
            terraform_app_path_etc
            set_vars_by_env
            ;;
        "opt_terraform")
            set_vars "$2" "" ""
            set_vars_by_env
            terraform_app_path_opt
            set_symbolic_link
            ;;
        "apache_terraform")
            set_symbolic_link
            terraform_app_path_var_www_app
            ;;
        "dev_terraform")
            CHOOSED_TARGET_ENV=$2
            CUSTOM_USER="$(PROCPS_USERLEN=32 w -h | awk 'NR==1 {print $1}' | uniq | head -n 1)"
            echo "--- CHOOSED_TARGET_ENV --> ${CHOOSED_TARGET_ENV} :: CUSTOM_USER --> ${CUSTOM_USER} ---"
            sed -i.bkp "s|DEFAULT_TARGET_SERVER_USER=.*|DEFAULT_TARGET_SERVER_USER=${CUSTOM_USER}|" ".credentials/.mise-en-place.conf"
            set_vars "$CHOOSED_TARGET_ENV" "" ""
            terraform_app_path_etc
            # FIXME DEFAULT_TARGET_SERVER_USER can be helpfull instead change .target-server.${TARGET_ENV}
            sed -i.bkp "s|TARGET_SERVER_USER=.*|TARGET_SERVER_USER=${CUSTOM_USER}|" "${APP_PATH_ETC}/.target-server.${CHOOSED_TARGET_ENV}"
            set_vars_by_env
            terraform_app_path_opt
            rm "${APP_PATH_DOCUMENT_ROOT}"
            ln -sf "${APP_PATH_WORKTREE}/edge" "${APP_PATH_DOCUMENT_ROOT}"
            set_symbolic_link
            ls -lah --color=auto "${APP_PATH_WORKTREE}"
            ;;
        "terraform")
            terraform "$2"
            ;;
        "launch")
            listen_button
            ;;
        "genesis")
            genesis
            ;;
        "is_mounted")
            verify_mounted_path_online "$2" "$3"
            ;;
        "db_script")
			# TODO pass FORGESYS_SCRIPT ($6) to call db_script
            case $3 in
                "postgres")
                    db_script "$FORGE_PGPASS_POSTGRES_ADM_HOST" "$FORGE_PGPASS_POSTGRES_ADM_PORT" "$FORGE_PGPASS_POSTGRES_ADM_DBNM" "$FORGE_PGPASS_POSTGRES_ADM_USER" "" "$2"
                    ;;
                "admin" | "adm")
                    db_script "$FORGE_PGPASS_PRIMARY_ADM_HOST" "$FORGE_PGPASS_PRIMARY_ADM_PORT" "$FORGE_PGPASS_PRIMARY_ADM_DBNM" "$FORGE_PGPASS_PRIMARY_ADM_USER" "" "$2"
                    ;;
                *)
                    db_script "$FORGE_PGPASS_PRIMARY_SYS_HOST" "$FORGE_PGPASS_PRIMARY_SYS_PORT" "$FORGE_PGPASS_PRIMARY_SYS_DBNM" "$FORGE_PGPASS_PRIMARY_SYS_USER" "" "$2"
                    ;;
            esac
            ;;
        "db_disaster")
            case $2 in
                "full")
                    # FIXME Implement a "$FORGE_PGPASS_PRIMARY_SYS_HSNM"
                    db_disaster_recovery "backup" "full" "$FORGE_TRGSRV_TARGET_SERVER_DB_HOSTNAME"
                    ;;
                "partial")
                    print_banner "[FORGE] Starting PARTIAL Backup using FORGE_PATH ${FORGE_PATH}"

                    jobs_dir="${FORGE_PATH}/../../../deployment_conf/db_disaster_recovery_jobs"
                    while IFS= read -r -d '' conf_file; do
                        [[ -f "$conf_file" ]] || continue

                        unset DB_HOSTNAME DB_DBNM DB_SCHEMAS DB_HOST DB_PORT DB_USER DB_PASS DB_JOBS DB_BACKUP_TARGET_DIR
                        source "${conf_file}"
                        print_banner "[FORGE] Executing backup for db HOSTNAME ${DB_HOSTNAME} DBNAME ${DB_DBNM}"

                        [[ $FORGE_DEBUG == "1" ]] && echo "[DEBUG] conf ${conf_file}"
                        for schema in "${DB_SCHEMAS[@]}"; do
                            echo "[FORGE] running for SCHEMA ${schema}"
                            [[ $FORGE_DEBUG == "1" ]] && echo "[DEBUG] DB_HOSTNAME $DB_HOSTNAME :: DB_DBNM $DB_DBNM :: DB_HOST $DB_HOST :: DB_PORT $DB_PORT :: DB_USER $DB_USER :: DB_PASS $DB_PASS :: DB_JOBS $DB_JOBS :: DB_BACKUP_TARGET_DIR $DB_BACKUP_TARGET_DIR"
                            db_disaster_recovery "backup" "partial" "$DB_HOSTNAME" "$DB_DBNM" "${schema}" "$DB_HOST" "$DB_PORT" "$DB_USER"
                        done
                    done < <(find "${jobs_dir}" -type f -name "*.conf.old" -print0) # FIXME use correct .conf instead of .conf.old
                    ;;
                "project")
                    # FIXME Implement a "$FORGE_PGPASS_PRIMARY_SYS_HSNM" not only DB_HOSTNAME
                    print_banner "[FORGE] Running partial backup for SCHEMA ${FORGE_SYSTEM_NAME} on HOSTNAME ${FORGE_TRGSRV_TARGET_SERVER_DB_HOSTNAME}"
                    db_disaster_recovery "backup" "partial" "$FORGE_TRGSRV_TARGET_SERVER_DB_HOSTNAME"
                    ;;
                "incremental")
                    echo "TODO implement incremental"
                    ;;
                "diferential")
                    echo "TODO implement diferential"
                    ;;
                *)
                    echo "No backup was recognized: $3"
                    ;;
            esac
            ;;
        "db_recovery")
            case $2 in
                "full")
                    echo "TODO restore full"
                    ;;
                "partial")
                    echo "TODO restore partial"
                    ;;
            esac
            ;;
        "db_rotate_backup")
            rotate_and_sync_backup "$2";
        ;;
        *)
            show_help
            # return 1 # FIXME should return an error here?!
    esac

    return 0
}
