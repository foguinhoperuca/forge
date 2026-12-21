#!/bin/bash

genesis() {
    # Prepare the *REPOSITORY* to be used with forge. Also show which requirements is already set.
    # [OPTIONAL] $FORGE_DRY_RUN :: define if generated files will be deployed to each target

    declare -a FILES_GENESIS=(
        # Credentials
        "/etc/${FORGE_SYSTEM_ACRONYM}/cp_tests/.gitignore"
        ".credentials/cp_tests/.gitignore"
        ".credentials/secure/cp_tests/.gitignore"
        ".credentials/samples"
        ".credentials/secure"
        ".credentials/upstream/.gitignore"

        # FORGE
        "forge/.gitgnore"

        # DOC
        "doc/.gitgnore"

        # DATABASE
        "database/bigbang.sql"
        "database/hypernova.sql"
        "database/supernova.sql"
        "database/terraform.sql"

        "database/initialize.sql"
        "database/independent.sql"
        "database/ddl.sql"
        "database/permissions.sql"

        "database/migrate.sql"

        "database/delete.sql"
        "database/drop.sql"

        "database/seeds.sql"
        "database/fixtures.sql"
        "database/populate.py"

        # Python Projects
        "backoffice/.gitignore"
        "api/.gitignore"
        "bot/.gitignore"

        # Web server
        "webserver/*/app_server/${FORGE_SYSTEM_BASE_DNS}.${FORGE_ORGANIZATION_BASEDNS}.conf"
        "webserver/*/proxy_server/${FORGE_SYSTEM_BASE_DNS}.${FORGE_ORGANIZATION_BASEDNS}.conf"

        # Git && Basic Files
        "git-hooks/.gitignore"
        ".gitignore"

        ".ctags"
        "README.md"
        "CHANGELOG.md"
        "LICENSE"
        "todo.org"
        "Makefile"
        "mount_etna.sh"
        "cron.sh"
        "deployment_conf/logrotate.conf"
    )

    FORGE_DRY_RUN=${FORGE_DRY_RUN:-0}
    for filename in ${FILES_GENESIS[@]}; do
        echo "${filename} testing..."
        if [[ ! -e $filename ]];
        then
            echo "---------------------------------------"
            echo "DO NOT exists! Creating ${filename} ..."
            echo "---------------------------------------"

            echo "TODO implement DRY RUN return and then implement create folder and the the file"
            [ "$FORGE_DRY_RUN" == "1" ] && return 0 || :
            # mkdir -p $(dirname $filename)
            # touch "${filename}"
        fi
    done

    # TODO set default git deployment remote for edge as git remote add deployment file://$APP_PATH_BARE
    cd $APP_PATH_EDGE
    git remote add deployment file://$APP_PATH_BARE
}

terraform_app_path_etc() {
    local old_opts=$(set +o)
    set -eu

    print_banner "Terraforming APP_PATH_ETC: $APP_PATH_ETC"

    FORGE_DRY_RUN=${FORGE_DRY_RUN:-0}
    if [[ "$FORGE_DRY_RUN" == "1" ]]; then
        echo "[DRY-RUN] Would remove and recreate: $APP_PATH_ETC"
        echo "[DRY-RUN] Would copy files from: $APP_PATH_ORIGIN_EDGE/.credentials"

        eval "$old_opts"
        return 0
    fi

    if ! validate_safe_path "$APP_PATH_ETC"; then
        echo "[FATAL] Unsafe APP_PATH_ETC: '$APP_PATH_ETC'"
        eval "$old_opts"
        return 1
    fi

    if [[ -z "${APP_PATH_ETC:-}" || "$APP_PATH_ETC" == "/" || "$APP_PATH_ETC" == "/etc" ]]; then
        echo "[FATAL] ERROR: Invalid APP_PATH_ETC='$APP_PATH_ETC'" >&2
        eval "$old_opts"
        return 1
    fi

    case "$APP_PATH_ETC" in
        /etc/*) : ;;
        *)
            echo "APP_PATH_ETC must BE **UNDER** /etc";
            eval "$old_opts"
            return 1
            ;;
    esac

    generate_conf_file "${TARGET_ENV}" "gpg"

    export TARGET_SERVER_USER=$(PROCPS_USERLEN=32 w -h | awk 'NR==1 {print $1}' | uniq | head -n 1) # FIXME should get the first only (something like) --> | cut -d " " -f 1
    sudo rm -rf -- "${APP_PATH_ETC:?}/".*
    sudo mkdir -p "$APP_PATH_ETC"
    # TODO copy each file - this way gnu core utils 8.32 will complain
    sudo cp "${APP_PATH_ORIGIN_EDGE}/.credentials/${APP_PATH_CREDENTIALS_GENERATED_OUTPUT}/".*"${TARGET_ENV}" "$APP_PATH_ETC/"
    sudo rm -f -- "${APP_PATH_ETC:?}/".mise-en-place*
    sudo chown -R "${TARGET_SERVER_USER}:${TARGET_SERVER_USER}" "$APP_PATH_ETC/"
    sudo chmod 600 -R "$APP_PATH_ETC"/.*
    sudo chown "${TARGET_SERVER_USER}:www-data" "$APP_PATH_ETC"/.env.api.* "$APP_PATH_ETC"/.env.backoffice.*
    sudo chmod 640 -R "$APP_PATH_ETC"/.env.api.* "$APP_PATH_ETC"/.env.backoffice.*

    echo "${NOW}" | sudo tee "$APP_PATH_ETC"/deployment_datetime.txt > /dev/null
    eval "$old_opts"
}

# TODO implement security checks as in terraform_app_path_etc
terraform_app_path_opt() {
    set -eu

    print_banner "Terraforming APP_PATH_OPT -> $APP_PATH_OPT"
    sudo rm -rf "${APP_PATH_OPT:?}"
    sudo mkdir -p "$APP_PATH_WORKTREE"
    sudo chown -R "${TARGET_SERVER_USER}:${TARGET_SERVER_USER}" /opt/"${FORGE_SYSTEM_ACRONYM}"/

    print_banner "[FORGE] Preparing EDGE"
    ln -s "${APP_PATH_ORIGIN_EDGE}" "${APP_PATH_WORKTREE}"/edge
    # TODO test creation forge in bare.git
    cd $APP_PATH_WORKTREE/edge
    git submodule update --init --recursive
    cd -

    print_banner "[FORGE] Preparing BARE"
    git init --bare "$APP_PATH_BARE"
    cd "$APP_PATH_BARE" && git config receive.advertisePushOptions true
    rm "$APP_PATH_BARE"/hooks/*
    ln -s "$APP_PATH_WORKTREE"/edge/.credentials/.mise-en-place.conf "$APP_PATH_BARE"/hooks/.mise-en-place.conf
    ln -s "$APP_PATH_WORKTREE"/edge/mount_etna.sh "$APP_PATH_BARE"/hooks/mount_etna.sh
    # TODO test creation forge in bare.git
    ln -s "$APP_PATH_WORKTREE"/edge/forge "$APP_PATH_BARE"/hooks/forge

    print_banner "[FORGE] Preparing DOCUMENT_ROOT"
    for env_available in ${ENVS_AVAILABLE[@]};
    do
        if [[ "$env_available" != @(edge|upstream) ]]
        then
            mkdir "$APP_PATH_WORKTREE"/"$env_available"
        fi
    done
    # TODO on deploy set correct APP_PATH_WORKTREE/TARGET_ENV for $APP_PATH_DOCUMENT_ROOT
    ln -s "$APP_PATH_UPSTREAM" "$APP_PATH_DOCUMENT_ROOT"

    print_banner "[FORGE] Preparing UPSTREAM"
    git -c credential.helper='!f() { sleep 1; echo "password=${GIT_PASSWORD}"; }; f' clone --recurse-submodules "${GIT_PROTOCOL}${GIT_USER}@${GIT_BASE_URL}/${FORGE_SYSTEM_BASE_DNS}.git" $APP_PATH_UPSTREAM
    cd "$APP_PATH_UPSTREAM" && git config credential.helper store
    git fetch -a "$APP_PATH_UPSTREAM"
    [[ "$GIT_BRANCH" != "master" ]] && git checkout -b "$GIT_BRANCH" origin/"$GIT_BRANCH"
    git remote add deployment file://"$APP_PATH_BARE"
    git push deployment "$GIT_BRANCH"
    ln -s "$APP_PATH_WORKTREE"/edge/git-hooks/post-receive $APP_PATH_BARE/hooks/post-receive

    git submodule update --init --recursive

    cd -

    # TODO install the binary along side with services in OS
    # sudo ln -sf "${APP_PATH_DOCUMENT_ROOT}/forge/resources/templates/systemd/db-backup.service" "/etc/systemd/system/db-backup_${FORGE_SYSTEM_ACRONYM}@.service"
    # sudo ln -sf "${APP_PATH_DOCUMENT_ROOT}/forge/resources/templates/systemd/db-backup.timer" "/etc/systemd/system/db-backup_${FORGE_SYSTEM_ACRONYM}@.timer"
    #     sudo mkdir -p /etc/systemd/system/db-backup@${FORGE_SYSTEM_ACRONYM}.service.d
    #     cat << 'EOF' | sudo tee /etc/systemd/system/db-backup@${FORGE_SYSTEM_ACRONYM}.service.d/override.conf
    # [Service]
    # User="${TARGET_SERVER_USER}"
    # Group="${TARGET_SERVER_USER}"
    # EOF
    #     sudo systemctl daemon-reload
    # TODO remove the path to binary when unset symlink?
    sudo ln -sf "${APP_PATH_DOCUMENT_ROOT}/mount_etna.sh" "/usr/local/bin/${FORGE_SYSTEM_ACRONYM}.sh"

    echo "${NOW}" > $APP_PATH_UPSTREAM/deployment_datetime.txt
}

terraform_app_path_mnt() {
    echo ""
    echo "|-----------------------|"
    echo "| Creating APP_PATH_MNT |"
    echo "|-----------------------|"
    echo "$APP_PATH_MNT"
    # umount -q $APP_PATH_MNT*
    # rm -f $APP_PATH_MNT
    # for env_available in ${ENVS_AVAILABLE[@]};
    # do
    #     if [[ "$env_available" != @(edge|upstream) ]]
    #     then
    #         for media_file_available in ${DJANGO_MEDIA_FILE_AVAILABLE[@]};
    #         do
    #             sudo mkdir -p /mnt/storage_sistemas/"$FORGE_SYSTEM_BASE_DNS"-"$env_available"/media/"$media_file_available"/
    #         done
    #     fi
    # done
    # sudo chown -R $TARGET_SERVER_USER:www-data $APP_PATH_MNT*
    # sudo chmod 775 $APP_PATH_MNT*

    # if [ "$TARGET_ENV" != "local" ];
    # then
    #     mount /mnt/storage_sistemas/"$FORGE_SYSTEM_BASE_DNS"-"$TARGET_ENV"
    # fi
    # # TODO implement a function to manage /etc/fstab - maybe use 999_adc-<ENV>.fstab
    # # sudo mount -a -fstab deployment_conf/999_adc.fstab
    # ln -sf $APP_PATH_MNT-$TARGET_ENV $APP_PATH_MNT
}

terraform_app_path_var_www_app() {
    # TODO implement load balance apache
    echo ""
    echo "|---------------------------|"
    echo "| Creating APP_PATH_VAR_WWW |"
    echo "|---------------------------|"
    FORGE_DEBUG=${FORGE_DEBUG:-0}
    echo "${APP_PATH_VAR_WWW} - APP WEBSERVER :: ${FORGE_SYSTEM_BASE_DNS} :: ${FORGE_SYSTEM_ACRONYM} :: DEBUG ${FORGE_DEBUG}"

    if [[ -e "/etc/apache2/sites-enabled/${FORGE_SYSTEM_BASE_DNS:?}.${FORGE_ORGANIZATION_BASEDNS}.conf" || -e "/etc/apache2/sites-enabled/${FORGE_SYSTEM_BASE_DNS:?}-api.${FORGE_ORGANIZATION_BASEDNS}.conf" ]]; then
        if [[ "$FORGE_DEBUG" == "1" ]];
        then
            echo ""
            echo "------------------------------------------- <DEBUG>  -------------------------------------------"
            echo "[DEBUG] $(ls /etc/apache2/sites-enabled/${FORGE_SYSTEM_BASE_DNS:?}*)"
            echo "------------------------------------------- </DEBUG> -------------------------------------------"
        fi
        sudo a2dissite "${FORGE_SYSTEM_BASE_DNS:?}"*
    fi

    if grep -q "^export ${FORGE_SYSTEM_ACRONYM^^}_ENV_APP=" /etc/apache2/envvars; then
        sudo sed -i.bkp "s/^export ${FORGE_SYSTEM_ACRONYM^^}_ENV_APP=.*/export ${FORGE_SYSTEM_ACRONYM^^}_ENV_APP=\"-${TARGET_ENV}\"/" /etc/apache2/envvars
    else
        echo "export ${FORGE_SYSTEM_ACRONYM^^}_ENV_APP=\"-${TARGET_ENV}\"" | sudo tee -a /etc/apache2/envvars > /dev/null
    fi

    for django_project in ${DJANGO_PROJECTS_AVAILABLE[@]}
    do
        SYSTEM_DJANGO_PROJECT="$([[ "${django_project}" == "backoffice" ]] && echo "${FORGE_SYSTEM_BASE_DNS}" || echo "${FORGE_SYSTEM_BASE_DNS}-${django_project}")"

        if [ -f "${APP_PATH_DOCUMENT_ROOT}/webserver/apache/app_server/${SYSTEM_DJANGO_PROJECT}.${FORGE_ORGANIZATION_BASEDNS}.conf" ];
        then
            sudo rm -f "/var/www/${SYSTEM_DJANGO_PROJECT}"
            sudo ln -s "${APP_PATH_DOCUMENT_ROOT}/${django_project}" "/var/www/${SYSTEM_DJANGO_PROJECT}"

            sudo rm -f "/etc/apache2/sites-available/${SYSTEM_DJANGO_PROJECT}.${FORGE_ORGANIZATION_BASEDNS}.conf"
            sudo ln -s "${APP_PATH_DOCUMENT_ROOT}/webserver/apache/app_server/${SYSTEM_DJANGO_PROJECT}.${FORGE_ORGANIZATION_BASEDNS}.conf" "/etc/apache2/sites-available/${SYSTEM_DJANGO_PROJECT}.${FORGE_ORGANIZATION_BASEDNS}.conf"
        fi

        if [[ "$FORGE_DEBUG" == "1" ]];
        then
            echo "*** ${SYSTEM_DJANGO_PROJECT} --> ${APP_PATH_DOCUMENT_ROOT}/webserver/apache/app_server/${SYSTEM_DJANGO_PROJECT}.${FORGE_ORGANIZATION_BASEDNS}.conf ***"
            echo "ln -s ${APP_PATH_DOCUMENT_ROOT}/${django_project} /var/www/${SYSTEM_DJANGO_PROJECT}"
            echo "ln -s ${APP_PATH_DOCUMENT_ROOT}/webserver/apache/app_server/${SYSTEM_DJANGO_PROJECT}.${FORGE_ORGANIZATION_BASEDNS}.conf" "/etc/apache2/sites-available/${SYSTEM_DJANGO_PROJECT}.${FORGE_ORGANIZATION_BASEDNS}.conf"
            echo ""
            echo "envvars: $(cat /etc/apache2/envvars | grep 'ENV_APP')" 
            echo "---"
        fi
    done
    # TODO move www-data and other defaults from ubuntu to conf var
    sudo chown -R "${TARGET_SERVER_USER:?}":www-data "${APP_PATH_VAR_WWW:?}"*
    sudo chown -R "${TARGET_SERVER_USER:?}":www-data /etc/apache2/sites-available/"${FORGE_SYSTEM_BASE_DNS:?}"*
    sudo a2ensite "${FORGE_SYSTEM_BASE_DNS:?}"*
    # TODO validate return of configtest and restart
    sudo apachectl configtest
    sudo service apache2 restart
}

terraform_app_path_var_www_proxy() {
    echo ""
    echo "|---------------------------|"
    echo "| Creating APP_PATH_VAR_WWW |"
    echo "|---------------------------|"
    echo "$APP_PATH_VAR_WWW - Setting the proxy server."
    # ssh $FORGE_TRGSRV_TARGET_SERVER_PROXY_USER@$FORGE_TRGSRV_TARGET_SERVER_PROXY_ADDR "sudo a2dissite $FORGE_SYSTEM_BASE_DNS*"
    # ssh $FORGE_TRGSRV_TARGET_SERVER_PROXY_USER@$FORGE_TRGSRV_TARGET_SERVER_PROXY_ADDR "sudo rm -f /etc/apache2/sites-available/$FORGE_SYSTEM_BASE_DNS*"
    # ssh $FORGE_TRGSRV_TARGET_SERVER_PROXY_USER@$FORGE_TRGSRV_TARGET_SERVER_PROXY_ADDR "
    #     if grep -q '^export ${FORGE_SYSTEM_ACRONYM^^}_ENV_APP=' /etc/apache2/envvars; then
    #         sudo sed -i.bkp 's/^export ${FORGE_SYSTEM_ACRONYM^^}_ENV_APP=.*/export ${FORGE_SYSTEM_ACRONYM^^}_ENV_APP=\"-$TARGET_ENV\"/' /etc/apache2/envvars
    #     else
    #         echo 'export ${FORGE_SYSTEM_ACRONYM^^}_ENV_APP=\"-$TARGET_ENV\"' | sudo tee -a /etc/apache2/envvars > /dev/null
    #     fi
    # "
    # ssh $FORGE_TRGSRV_TARGET_SERVER_PROXY_USER@$FORGE_TRGSRV_TARGET_SERVER_PROXY_ADDR "sudo rm -rf $APP_PATH_OPT"
    # ssh $FORGE_TRGSRV_TARGET_SERVER_PROXY_USER@$FORGE_TRGSRV_TARGET_SERVER_PROXY_ADDR "sudo mkdir -p $APP_PATH_DOCUMENT_ROOT/webserver/apache/proxy_server/"
    # ssh $FORGE_TRGSRV_TARGET_SERVER_PROXY_USER@$FORGE_TRGSRV_TARGET_SERVER_PROXY_ADDR "sudo chown $FORGE_TRGSRV_TARGET_SERVER_PROXY_USER:$FORGE_TRGSRV_TARGET_SERVER_PROXY_USER -R /opt/$FORGE_SYSTEM_ACRONYM"
    # scp webserver/apache/proxy_server/$FORGE_SYSTEM_BASE_DNS* $FORGE_TRGSRV_TARGET_SERVER_PROXY_USER@$FORGE_TRGSRV_TARGET_SERVER_PROXY_ADDR:$APP_PATH_DOCUMENT_ROOT/webserver/apache/proxy_server/
    # ssh $FORGE_TRGSRV_TARGET_SERVER_PROXY_USER@$FORGE_TRGSRV_TARGET_SERVER_PROXY_ADDR "sudo chown $FORGE_TRGSRV_TARGET_SERVER_PROXY_USER:www-data -R $APP_PATH_DOCUMENT_ROOT"
    # unset ITER
    # ITER=0
    # for django_project in ${DJANGO_PROJECTS_AVAILABLE[@]}
    # do
    #     if [ "${ITER}" == "0" ];
    #     then
    #         ssh $FORGE_TRGSRV_TARGET_SERVER_PROXY_USER@$FORGE_TRGSRV_TARGET_SERVER_PROXY_ADDR "sudo ln -sf $APP_PATH_DOCUMENT_ROOT/webserver/apache/proxy_server/$FORGE_SYSTEM_BASE_DNS.$FORGE_ORGANIZATION_BASEDNS.conf /etc/apache2/sites-available/$FORGE_SYSTEM_BASE_DNS.$FORGE_ORGANIZATION_BASEDNS.conf"
    #     else
    #         ssh $FORGE_TRGSRV_TARGET_SERVER_PROXY_USER@$FORGE_TRGSRV_TARGET_SERVER_PROXY_ADDR "sudo ln -sf $APP_PATH_DOCUMENT_ROOT/webserver/apache/proxy_server/$FORGE_SYSTEM_BASE_DNS-$django_project.$FORGE_ORGANIZATION_BASEDNS.conf /etc/apache2/sites-available/$FORGE_SYSTEM_BASE_DNS-$django_project.$FORGE_ORGANIZATION_BASEDNS.conf"
    #     fi
    #     ITER=$(expr $ITER + 1)
    # done
    # ssh $FORGE_TRGSRV_TARGET_SERVER_PROXY_USER@$FORGE_TRGSRV_TARGET_SERVER_PROXY_ADDR "sudo a2ensite $FORGE_SYSTEM_BASE_DNS*"
    # ssh $FORGE_TRGSRV_TARGET_SERVER_PROXY_USER@$FORGE_TRGSRV_TARGET_SERVER_PROXY_ADDR "sudo apachectl configtest"
    # ssh $FORGE_TRGSRV_TARGET_SERVER_PROXY_USER@$FORGE_TRGSRV_TARGET_SERVER_PROXY_ADDR "sudo service apache2 restart"
}

app_path_base_backup_database() {
    # TODO plan about: ln -s /var/backups/postgresql/$FORGE_PGPASS_PRIMARY_SYS_DBNM /mnt/storage_sistemas/$FRG_SYSTEM_ACRONYM/backups/db/
    echo "TODO implement create and mount an datbase backup folder"
}

# TODO transform terraform fn into case branch in main.sh
terraform() {
    # Assume there is no env yet! Just basic vars (without file's dependent values)
    # $1 :: set the target env

    # Tasks to deploy - perform more tasks like migrate and run test, the output of these commands will be shown on the push screen
    # * filesystem /mnt/storage_sistemas
    # ** se certificar que as pastas /mnt/storage_sistemas/alerta-defesa-civil-<ENV>/media/pedido_ajuda e /mnt/storage_sistemas/alerta-defesa-civil-<ENV>/media/photo_guia_atendimento/ existem!
    # * /etc/hosts

    TERRAFORM_TARGET_ENV="${1:-local}" # FIXME shouldn't fall back to DEFAULT_TARGET_SERVER
    print_banner "Terraforming for env $TERRAFORM_TARGET_ENV (original value: $1)"

    set_vars $TERRAFORM_TARGET_ENV "" ""
    terraform_app_path_etc
    set_vars_by_env

    terraform_app_path_opt
    set_symbolic_link

    # # TODO move it for deploy() fn and TEST IT
    # terraform_app_path_mnt

    terraform_app_path_var_www_app
    # terraform_app_path_var_www_proxy

    # echo ""
    # echo "|---------------------------|"
    # echo "| Creating APP_PATH_VAR_LOG |"
    # echo "|---------------------------|"
    # echo "$APP_PATH_VAR_LOG"
    # echo "TODO implement log file for app"
}

deploy_app_path_opt() {
    # Deploy default $TARGET_ENV and set it as main depository to run the project
    # [MANDATORY][0|DEFAULTS to 1] $FORCE_REINSTALL_DOCUMENT_ROOT :: define if force the re-createation of venv or just install libs

    # FIXME if $APP_PATH_DOCUMENT_ROOT is empty it should force to re-deploy

    FORCE_REINSTALL_DOCUMENT_ROOT=${FORCE_REINSTALL_DOCUMENT_ROOT:-1}
    print_banner "[FORGE] Deploying APP_PATH_OPT: $APP_PATH_OPT :: APP_PATH_DOCUMENT_ROOT -> $APP_PATH_DOCUMENT_ROOT :: FORCE_REINSTALL_DOCUMENT_ROOT -> $FORCE_REINSTALL_DOCUMENT_ROOT"

    if [ "$FORCE_REINSTALL_DOCUMENT_ROOT" == "1" ]; then
        # FIXME should protect rm -rf !!
        rm -rf "${APP_PATH_WORKTREE:?}/${GIT_BRANCH:?}"
    fi

    if [ -d "$APP_PATH_WORKTREE/$GIT_BRANCH" ]; then
        # Alternative A: (cd "$APP_PATH_DOCUMENT_ROOT" && git pull origin "$GIT_BRANCH" --recurse-submodules) or Alternative B: pushd "$APP_PATH_DOCUMENT_ROOT" && git pull origin "$GIT_BRANCH" --recurse-submodules && popd
        git -C "$APP_PATH_DOCUMENT_ROOT" pull origin "$GIT_BRANCH" --recurse-submodules
    else
        # git --work-tree=$APP_PATH_WORKTREE/$GIT_BRANCH --git-dir=$APP_PATH_BARE checkout -f $GIT_BRANCH
        git clone --recurse-submodules -b "$GIT_BRANCH" "$APP_PATH_BARE" "$APP_PATH_WORKTREE/$GIT_BRANCH"
    fi

    # FIXME analyze if maybe can be an error with master != prod for symlink
    ln -sfn "$APP_PATH_WORKTREE/$GIT_BRANCH" "$APP_PATH_DOCUMENT_ROOT"
    set_symbolic_link
    # TODO test creation forge in bare.git
    # TODO give back to backoffice and api to www-data user - temp workarround: git config --global --add safe.directory "$APP_PATH_DOCUMENT_ROOT"
    # TODO chown -R "${APP_PATH_DOCUMENT_ROOT}/backoffice" www-data:www-data
    # TODO chown -R "${APP_PATH_DOCUMENT_ROOT}/api" www-data:www-data

    deployment_stats "$APP_PATH_DOCUMENT_ROOT"
}

_deploy_single_project() {
    # Helper function to handle a single project in parallel
    local python_project="$1"
    local force_reinstall="$2"
    local python_root_project="${APP_PATH_DOCUMENT_ROOT:?}/$python_project"

    if [[ ! -f "${python_root_project}/requirements.txt" ]]; then
        echo "[FORGE] Project ${python_project} does not have requirements.txt. Skipping..."
        return 0
    fi

    echo "[FORGE] Starting setup for ${python_project} (Force: ${force_reinstall})..."

    if [[ "$force_reinstall" == "1" ]]; then
        rm -rf "${python_root_project}/.venv"
    fi

    if [[ ! -d "${python_root_project}/.venv" ]]; then
        python3 -m venv "${python_root_project}/.venv"
    fi

    if "${python_root_project}/.venv/bin/pip" install --upgrade pip && \
       "${python_root_project}/.venv/bin/pip" install -r "${python_root_project}/requirements.txt"; then
        echo "[FORGE] [SUCCESS] ${python_project} dependencies installed."
        return 0
    else
        echo "[FORGE] [ERROR] ${python_project} failed installation!" >&2
        return 1
    fi
}

deploy_venv() {
    # Deploy venv environment for each python project for prepare it to run with libs
    # [MANDATORY] $FORCE_REINSTALL_VENV :: define if force the re-createation of venv or just install libs
    # [OPTIONAL]  $FORGE_DEBUG          :: show debug info

    deactivate 2>/dev/null || true

    # PYTHON_PROJECTS_AVAILABLE+=('forge')
    local projects=("${PYTHON_PROJECTS_AVAILABLE[@]}" "forge")
    local force_reinstall=${FORCE_REINSTALL_VENV:-1}
    local pids=()
    for python_project in "${projects[@]}"; do
        _deploy_single_project "$python_project" "$force_reinstall" &
        pids+=($!)
    done

    local errors=0
    for pid in "${pids[@]}"; do
        if ! wait "$pid"; then
            ((errors++))
        fi
    done
    if (( errors > 0 )); then
        echo "[FORGE] [CRITICAL] Parallel deployment completed with $errors failure(s)." >&2
        return 1
    else
        print_banner "[FORGE] [SUCCESS] All python environments deployed successfully!"
        return 0
    fi
}

deploy_collectstatic() {
    # Re-compile assets for frontend apps (with api too!!)
    # [OPTIONAL]  $FORGE_DEBUG :: show debug info
    for django_project in "${DJANGO_PROJECTS_AVAILABLE[@]}";
    do
        print_banner "[FORGE] Collect static files for ${django_project}"
        if [[ "$FORGE_DEBUG" == "1" ]];
        then
            echo "EXIST? ... ${django_project} ::: ${APP_PATH_DOCUMENT_ROOT}"
        fi

        if [[ ! -e $APP_PATH_DOCUMENT_ROOT/$django_project/manage.py ]];
        then
            echo "Project ${django_project} do not have manage.py. Skipping..."
            continue
        fi
        # FIXME it is better to execute it in a sub-sheel (no need to deactivate)?
        source "$APP_PATH_DOCUMENT_ROOT/$django_project/.venv/bin/activate"
        python3 "$APP_PATH_DOCUMENT_ROOT/$django_project/manage.py" collectstatic -c --no-input
        deactivate
    done
}

complement_deploy_db() {
    # Is expected that the host project implemented the main db related to make target. This function can be rewrote in mount_etna.sh script to use a custom action

    # FIXME When fix the ./mount_etna.sh show to use correct fragment of real var name (defined in var.sh) need pass the SHOW_SENSITIVE - this need be tested into var.sql

    print_banner "[FORGE] running DEFAULT task for tear down and rebuild DB -> TARGET_ENV is $TARGET_ENV"
    cd "${APP_PATH_DOCUMENT_ROOT:?}"
    source "${APP_PATH_DOCUMENT_ROOT:?}/mount_etna.sh" env "$TARGET_ENV" 2>/dev/null && make db-start || { echo "❌ Critical Error: Venv activation failed! Aborting."; exit 1; }
    deactivate
    cd -
}

deploy_db() {
    print_banner "[FORGE] Tear down and rebuild DB"

    # CRITICAL_SYSTEMS=('prod' 'staging' 'finance')
    print_banner "[FORGE] Analysys for running DB deploy on CRITICAL system: ${CRITICAL_SYSTEMS[@]}"
    is_critical=true
    matches=0
    for sys in "${CRITICAL_SYSTEMS[@]}"; do
        [[ "$sys" == "$TARGET_ENV" ]] && ((matches++))
    done
    if (( matches == 0 )); then
        is_critical=false
    fi
    if [ "$is_critical" = true ]; then
        print_banner "⚠️ [FORGE] ATTENTION: The environment :: $TARGET_ENV :: is critical! Not running commands for DB."
    else
        print_banner "✅ [FORGE] Environment $TARGET_ENV safe for tests. Running DB tear down and rebuild..."
        complement_deploy_db
    fi
}

complement_deploy() {
    print_banner "[FORGE] COMPLEMENT Deploy"
}

deploy() {
    # [DECISION] Assume that set_vars was setted

    if [ "$GIT_BRANCH" == "edge" ] || [ "$GIT_BRANCH" == "upstream" ];
    then
        echo "CAN'T deploy on EDGE or UPSTREAM (do not deploy a remote worktree - only from bare.git) - stoping..."
        return 1
    fi

    echo "Deploying for env $TARGET_ENV branch $GIT_BRANCH"
    echo "================================================"

    FORCE_REINSTALL_DOCUMENT_ROOT=${FORCE_REINSTALL_DOCUMENT_ROOT:-1}
    [ "$FORCE_REINSTALL_DOCUMENT_ROOT" == "1" ] && FORCE_REINSTALL_VENV="1" || FORCE_REINSTALL_VENV=${FORCE_REINSTALL_VENV:-1}

    # TODO analyze if worth update the forge it self before the deploy of app: this action will not be unstable with deployment process? -> git -C "$APP_PATH_ORIGIN_EDGE" pull origin "$TARGET_ENV" --recurse-submodules

    # TODO implement deploy_etc to update the /etc/<target_sys>/
    
    deploy_app_path_opt "$FORCE_REINSTALL_DOCUMENT_ROOT"

    # app
    deploy_venv "$FORCE_REINSTALL_VENV"
    deploy_collectstatic
    deploy_db

    # TODO tasks to implement (security)
    # - Secret scan
    # - SCA (scan dependencies)
    # - SAST (statical code analisis)
    # - Build
    # - Unit/Integration tests
    # - DAST (dynamic test)

    # TODO
    # - run unittest/pytests
    # - restart apache

    # echo ""
    # echo "|------------------------|"
    # echo "| Deploying APP_PATH_MNT |"
    # echo "|------------------------|"
    # echo "$APP_PATH_MNT"
    # echo "FIXME using a simple version. Move it to use a function app_path_mnt 'cause in terraform and deploy all tasks is the same"
    # echo "TODO setar $APP_PATH_MNT para o $GIT_BRANCH que será trabalhado"
    # # umount -q $APP_PATH_MNT*
    # # rm -f $APP_PATH_MNT
    # # if [ "$TARGET_ENV" != "local" ];
    # # then
    # #     mount /mnt/storage_sistemas/"$FORGE_SYSTEM_BASE_DNS"-"$TARGET_ENV"
    # # fi
    # # ln -s /mnt/storage_sistemas/"$FORGE_SYSTEM_BASE_DNS"-"$TARGET_ENV" $APP_PATH_MNT

    complement_deploy
}

complement_listen_button() {
    # Complement the execution of listen_button and be intended to be rewrited in mount_etna.sh. If not defined, will execute the deploy function implemented in FORGE.
    # FORGE_DRY_RUN N/A :: Dry-run execution. Defaults to 1 and to execute any code. Otherwise (FORGE_DRY_RUN=0) execute the FORGE's deploy function.

    FORGE_DRY_RUN=${FORGE_DRY_RUN:-1}

    if [[ "${FORGE_DRY_RUN}" == "1" ]]; then
        print_banner "[FORGE] NO CUSTOM function implemented in project to deploy."
    else
        print_banner "[FORGE] Running default deploy function..."
        deploy
    fi
}

listen_button() {
    # Always listen a serial port to receive a command and execute a script. It is intended to hear the "launch button" hardware and execute a deploy script. Could be customized with implementaion of complement_listen_button function implemented into mount_etna.sh
    # [OPTIONAL]  $1  :: LAUNCH_FUNCTION -> complementary function to run. Defaults to complement_listen_button
    # [OPTIONAL]  $2  :: PORT -> serial port to listen. Default to udev rule /dev/launch_button
    # [OPTIONAL]  $3  :: AUDIO_FILE ->  audio file used before the execution
    # [OPTIONAL]  N/A :: FORGE_DEBUG -> for debug code purpose

    FORGE_DEBUG=${FORGE_DEBUG:-0}
    local LAUNCH_FUNCTION=${1:-"complement_listen_button"}
    local PORT=${2:-"/dev/launch_button"}
    local AUDIO_FILE=${3:-"${APP_PATH_DOCUMENT_ROOT}/deployment_conf/countdown.wav"}

    [[ "$FORGE_DEBUG" == "1" ]] && printf "LAUNCH_FUNCTION -> %s :: PORT -> %s :: AUDIO_FILE -> %s" "$LAUNCH_FUNCTION" "$PORT" "$AUDIO_FILE"

    if [ ! -e "$PORT" ]; then
        echo "Device $PORT not found."
        exit 1
    fi

    stty -F "$PORT" 115200 raw -echo
    echo "Listening for deploy button presses on $PORT..."
    while IFS= read -r line < "$PORT"; do
        command=$(echo "$line" | tr -d '\r')

        if [ "$command" = "LAUNCH" ]; then
            echo "[$(date '+%H:%M:%S')] Deploy button pressed! Starting countdown..."
            [ -f "$AUDIO_FILE" ] && paplay "$AUDIO_FILE"

            echo "[$(date '%Y-%m-%dT%H-%M-%S')] Executing deploy with function: ${LAUNCH_FUNCTION} ..."
            $LAUNCH_FUNCTION

            # Clean accidental clicks
            dd if="$PORT" iflag=nonblock of=/dev/null 2>/dev/null
        fi
    done
}
