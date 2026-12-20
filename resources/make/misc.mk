# .PHONY:
# 	init clean-db-dev

# Env stuffs

# FIXME the TARGET_SERVER_USER when point to env do not work: I am in local (jeff) and want path in dev (ubuntu) - the user resolution TARGET_SERVER_USER mismatch (resolution is forcing to jeff 'cause there is no ubuntu username in local dev machine)
patch:
	@clear
	@date
	@rm -rf $(GIT_BRANCH).patch
	@git diff --ignore-submodules HEAD . >> $(GIT_BRANCH).patch
	scp $(GIT_BRANCH).patch $(FORGE_TRGSRV_TARGET_SERVER_USER)@$(FORGE_TRGSRV_TARGET_SERVER_ADDR):$(PATCH_GIT_DIFF_FILE_LOCATION)

patch-diffutils: patch
	ssh $(FORGE_TRGSRV_TARGET_SERVER_USER)@$(FORGE_TRGSRV_TARGET_SERVER_ADDR) "cd $(APP_PATH_DOCUMENT_ROOT)/; git --work-tree=$(APP_PATH_DOCUMENT_ROOT) --git-dir=$(APP_PATH_BARE) checkout -f $(GIT_BRANCH); patch --forward < $(APP_PATH_WORKTREE)/$(GIT_BRANCH).patch"
	@date

patch-git: patch
	ssh $(FORGE_TRGSRV_TARGET_SERVER_USER)@$(FORGE_TRGSRV_TARGET_SERVER_ADDR) "cd $(PATCH_GIT_TARGET); git restore .; git clean -fd; git pull origin $(GIT_BRANCH); git apply $(PATCH_GIT_DIFF_FILE_LOCATION)/$(GIT_BRANCH).patch"
	@date

patch-git-edge: PATCH_GIT_TARGET=$(APP_PATH_ORIGIN_EDGE)
patch-git-edge: PATCH_GIT_DIFF_FILE_LOCATION=$(APP_PATH_ORIGIN_EDGE)
patch-git-edge: patch-git

patch-git-upstream: PATCH_GIT_TARGET=$(APP_PATH_UPSTREAM)
patch-git-upstream: PATCH_GIT_DIFF_FILE_LOCATION=$(APP_PATH_WORKTREE)
patch-git-upstream: patch-git

cp-secrets:
	@clear
	@echo "|+--------------------+|"
	@echo "|  FORGE COPY SECRETS  |"
	@echo "|+--------------------+|"
	@date
	rm -f .*~
	rm -f *~
	rm -f .credentials/$(APP_PATH_CREDENTIALS_GENERATED_OUTPUT)/.*~
	rm -f .credentials/$(APP_PATH_CREDENTIALS_GENERATED_OUTPUT)/*~
	@./mount_etna.sh genenv all gpg
	@tree -a .credentials/$(APP_PATH_CREDENTIALS_GENERATED_OUTPUT)/
	@echo "---"
	@cat .credentials/$(APP_PATH_CREDENTIALS_GENERATED_OUTPUT)/deployment_datetime.txt
	@./mount_etna.sh cp-secrets $(TARGET_ENV) etc
	@tree -a $(APP_PATH_ETC)
	@echo "==="
	@cat $(APP_PATH_ETC)/deployment_datetime.txt
	@date

encrypt-secrets:
	@clear
	@date
	@rm -f $(APP_PATH_CREDENTIALS_GENERATED_INPUT)/.*.gpg
	@./mount_etna.sh encrypt_multiple
	@ls -lah $(APP_PATH_CREDENTIALS_GENERATED_INPUT)
	@cat $(APP_PATH_CREDENTIALS_GENERATED_INPUT)/deployment_datetime.txt

encrypt-add-keys:
	@clear
	@date
	@find . -name "*.asc" -type f -exec sh -c 'for f; do fpr=$(gpg --with-colons --show-keys "$f" | awk -F: '\''$1=="fpr" {print $10; exit}'\''); [ ! -z "$fpr" ] && echo "${fpr}:6:" | gpg --import-ownertrust; done' _ {} +

decrypt-miseenplace:
	@clear
	@date
	@gpg --yes -o .credentials/.mise-en-place.conf -d .credentials/secure/.mise-en-place.conf.gpg
	@date

DR_PATH ?= $(TARGET_ENV)
document-root:
	@clear
	@date
	@rm "$(APP_PATH_DOCUMENT_ROOT)"
	ln -sf "$(APP_PATH_WORKTREE)/$(DR_PATH)" "$(APP_PATH_DOCUMENT_ROOT)"
	@ls -lah --color=auto "$(APP_PATH_WORKTREE)"

# FIXME task for doc deploy trigger
post-receive:
	@clear
	@date
	cd "$(APP_PATH_EDGE)/deployment/"
	git commit --allow-empty -m "test: git hook post receive trigger"
	# git push deployment $(TARGET_ENV)
	# git config alias.deploy-force push deployment HEAD:refs/triggers/deploy --force
	# git push deployment :refs/triggers/deploy --force && git push deployment HEAD:refs/triggers/deploy --force # DELETE and RE-CREATE namespace
	# clear; date; [[ -z "$POINTER" ]] && POINTER="HEAD" || POINTER=""; git push deployment "$POINTER":refs/triggers/deploy --force -o FORCE_REINSTALL_VENV=0 -o FORCE_REINSTALL_DOCUMENT_ROOT=0 -o TARGET_ENV=local -o FORGE_DEBUG=1 -o bla=blargh -o lala="lele" -o lili -o DARTH=VADER # change between HEAD and "" for $POINTER that will simplify when deploy HEAD or clean that refs
	echo "abcdef123 fedcba987 refs/heads/$(TARGET_ENV)" | ./git-hooks/post-receive
	@date

# TODO implement a .gitignore or --exclude-from=.grep-exclude-from or use ripgrep
# --exclude-dir=forge
SEARCH_FORGE ?= "FORGE_SYSTEM_NAME"
search-src:
	@clear
	@date
	@echo "SEARCH_FORGE = $(SEARCH_FORGE)"
	@grep -rn "$(SEARCH_FORGE)" * --exclude-dir=tmp --exclude-dir=venv --exclude-dir=.venv --exclude-dir=__pycache__ --exclude-dir=.mypy* --exclude=dev.patch --exclude=TAGS | awk '{print $$1}' | sort | uniq | wc -l
	@echo "------- WORD COUNT -------"
	@echo ""
	@grep -rn "$(SEARCH_FORGE)" * --exclude-dir=tmp --exclude-dir=venv --exclude-dir=.venv --exclude-dir=__pycache__ --exclude-dir=.mypy* --exclude=dev.patch --exclude=TAGS | awk "-F:" '{print $$1}' | sort -u
	@echo "------- RESUME -------"
	@echo ""

search-src-summary: search-src
	@grep -rn "$(SEARCH_FORGE)" * --exclude-dir=tmp --exclude-dir=venv --exclude-dir=.venv --exclude-dir=__pycache__ --exclude-dir=.mypy* --exclude=dev.patch --exclude=TAGS | awk -F: '{print $$1 ":L" $$2}' | sort -u
	@echo ""
	@echo "------- FILES AFFECTED -------"
	@date

search-src-full: search-src
	@grep -rn "$(SEARCH_FORGE)" * --exclude-dir=tmp --exclude-dir=venv --exclude-dir=.venv --exclude-dir=__pycache__ --exclude-dir=.mypy*  --exclude=dev.patch --exclude=TAGS | awk '{print $$0}' | grep -v "~" | grep -v ":from" | sort -u
	@echo ""
	@echo "------- FILES AFFECTED -------"
	@date

search-encrypted:
	@find . -type f -name "*.gpg" | while read -r file; do \
		gpg -d -q "$$file" 2>/dev/null | grep --label="$$file" -H "$(SEARCH_FORGE)" || true; \
	done

build-ctags:
	# @ctags -e -R --exclude=.git --exclude=__pycache__ --exclude=tests --exclude=venv --exclude=static --exclude=media --exclude=.mypy_cache --exclude=*~ .
	@clear
	@date
	@ctags -e -R --options=.ctags -o backoffice/TAGS backoffice/
	@ctags -e -R --options=.ctags -o api/TAGS api/
	@ctags -e -R --options=.ctags -o bot/TAGS bot/

APP_KILL ?= "chrome"
kill-app:
	@clear
	@date
	ps aux | grep $(APP_KILL) | grep -v grep | awk '{print $$2}' | sudo xargs kill -9
	@date

DIAGRAM ?= "doc/diagrams/model.puml"
doc-plantuml:
	@clear
	@date
	plantuml -charset UTF-8 -o build/ $(DIAGRAM)

AUDIOFILE ?= "deployment_conf/countdown.wav"
COUNTDOWN_MESSAGE ?= "DISPARANDO em 3.. 2.. 1.. AGORA!! BOOOM!!"
create-countdown:
	@clear
	@date
	espeak-ng -v pt-br -s 135 -p 35 -g 12 -w $(AUDIOFILE) $(COUNTDOWN_MESSAGE)

# deploy-apache-conf:
# 	@echo "|+-------------+|"
# 	@echo "| DEPLOY APACHE |"
# 	@echo "|+-------------+|"
# 	@date
# 	@rm -f webserver/apache/$(TARGET_SERVER_TYPE)_server/*~*
# 	@ssh $(FORGE_TRGSRV_TARGET_SERVER_USER)@$(FORGE_TRGSRV_TARGET_SERVER_ADDR) "rm /home/$(FORGE_TRGSRV_TARGET_SERVER_USER)/tmp/$(APP_NAME)/*; mkdir -p /home/$(FORGE_TRGSRV_TARGET_SERVER_USER)/tmp/$(APP_NAME)/"
# ifeq ($(TARGET_ENV),prod)
# 	scp webserver/apache/$(TARGET_SERVER_TYPE)_server/$(APP_NAME).$FORGE_ORGANIZATION_BASEDNS.conf $(FORGE_TRGSRV_TARGET_SERVER_USER)@$(FORGE_TRGSRV_TARGET_SERVER_ADDR):/home/$(FORGE_TRGSRV_TARGET_SERVER_USER)/tmp/$(APP_NAME)/$(APP_NAME).$FORGE_ORGANIZATION_BASEDNS.conf
# 	scp webserver/apache/$(TARGET_SERVER_TYPE)_server/$(APP_NAME)-api.$FORGE_ORGANIZATION_BASEDNS.conf $(FORGE_TRGSRV_TARGET_SERVER_USER)@$(FORGE_TRGSRV_TARGET_SERVER_ADDR):/home/$(FORGE_TRGSRV_TARGET_SERVER_USER)/tmp/$(APP_NAME)/$(APP_NAME)-api.$FORGE_ORGANIZATION_BASEDNS.conf
# else
# 	scp webserver/apache/$(TARGET_SERVER_TYPE)_server/$(APP_NAME).$FORGE_ORGANIZATION_BASEDNS.conf $(FORGE_TRGSRV_TARGET_SERVER_USER)@$(FORGE_TRGSRV_TARGET_SERVER_ADDR):/home/$(FORGE_TRGSRV_TARGET_SERVER_USER)/tmp/$(APP_NAME)/$(APP_NAME)-$(TARGET_ENV).$FORGE_ORGANIZATION_BASEDNS.conf
# 	scp webserver/apache/$(TARGET_SERVER_TYPE)_server/$(APP_NAME)-api.$FORGE_ORGANIZATION_BASEDNS.conf $(FORGE_TRGSRV_TARGET_SERVER_USER)@$(FORGE_TRGSRV_TARGET_SERVER_ADDR):/home/$(FORGE_TRGSRV_TARGET_SERVER_USER)/tmp/$(APP_NAME)/$(APP_NAME)-api-$(TARGET_ENV).$FORGE_ORGANIZATION_BASEDNS.conf
# endif
# 	@ssh $(FORGE_TRGSRV_TARGET_SERVER_USER)@$(FORGE_TRGSRV_TARGET_SERVER_ADDR) "sudo cp /home/$(FORGE_TRGSRV_TARGET_SERVER_USER)/tmp/$(APP_NAME)/$(APP_NAME)* /etc/apache2/sites-available/; sudo apachectl configtest"
# 	@ssh $(FORGE_TRGSRV_TARGET_SERVER_USER)@$(FORGE_TRGSRV_TARGET_SERVER_ADDR) "sudo a2ensite $(APP_NAME)*"
# 	@echo "[MAKEFILE] Restarting apache server..."
# 	@ssh $(FORGE_TRGSRV_TARGET_SERVER_USER)@$(FORGE_TRGSRV_TARGET_SERVER_ADDR) "sudo service apache2 restart"

# umount:
# 	@echo "|+--------------+|"
# 	@echo "| UMOUNT FILESYS |"
# 	@echo "|+--------------+|"
# 	@echo "using: TARGET_ENV=$(TARGET_ENV) APP_NAME=$(APP_NAME)"
# ifneq ($(TARGET_ENV),local)
# 	@echo "umounting TARGET_ENV=$(TARGET_ENV)"
# 	@-umount -q /mnt/storage_sistemas/$(APP_NAME)-$(TARGET_ENV)
# else
# 	@echo "--- IGNORING umount $(TARGET_ENV) --> /mnt/storage_sistemas/$(APP_NAME)-$(TARGET_ENV)"
# endif
# 	@rm -f /mnt/storage_sistemas/$(APP_NAME)
# 	@df -h
# 	@ls --color=auto -lah /mnt/storage_sistemas/

# mount: umount
# 	@echo "|+-------------+|"
# 	@echo "| MOUNT FILESYS |"
# 	@echo "|+-------------+|"
# 	@echo "using: TARGET_ENV=$(TARGET_ENV) APP_NAME=$(APP_NAME) APP_PATH=$(APP_PATH)"
# ifneq ($(TARGET_ENV),local)
# 	@mount /mnt/storage_sistemas/$(APP_NAME)-$(TARGET_ENV)/
# else
# 	@echo "--- IGNORING mount $(TARGET_ENV) --> /mnt/storage_sistemas/$(APP_NAME)-$(TARGET_ENV)"
# endif
# 	@ln -s  /mnt/storage_sistemas/$(APP_NAME)-$(TARGET_ENV) /mnt/storage_sistemas/$(APP_NAME)
# 	@sudo chown -R www-data:www-data /mnt/storage_sistemas/$(APP_NAME)
# 	@df -h
# 	@echo ""
# 	@echo "--- MOUNTED AT:"
# 	@ls --color=auto -lah /mnt/storage_sistemas/$(APP_NAME)
# 	@echo ""
# 	@echo "--- INSIDE /mnt/storage_sistemas/$(APP_NAME)/:"
# 	@ls --color=auto -lah /mnt/storage_sistemas/$(APP_NAME)/

# sshx:
# 	clear
# 	date
# 	ssh -X $(SERVER) "cd /opt/gecon_bot; source /opt/gecon_bot/.venv/bin/activate; python3 /opt/gecon_bot/gecon_bot/app.py --no-headless --log normal --debug NORMAL --bot_browser FIREFOX cpfl_low --routine obtain"
# 	date
