# shellcheck shell=bash
# Copyright 2026 Csaba Tóth
# SPDX-License-Identifier: Apache-2.0
# Shared by install.sh, update.sh and uninstall.sh.
# shellcheck disable=SC2034 # the settings below are used by the scripts that source this file
OPT=/opt/skrifari
ETC=/etc/skrifari
ENV_FILE=$ETC/skrifari.env
BACKUPS=/var/backups/skrifari
SERVICE=skrifari
SERVICE_USER=skrifari
UNIT=/etc/systemd/system/skrifari.service
NODE_MAJOR=24
MONGODB_SERIES=9.0
MONGODB_KEY_URL=https://pgp.mongodb.com/server-9.asc
KEEP_RELEASES=3
ASSUME_YES=${ASSUME_YES:-0}
MIN_PASSWORD_LENGTH=12 # the same as the API's password policy

info() { printf '==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
need_root() { [ "$(id -u)" = 0 ] || die "run as root (sudo)"; }
confirm() { # confirm "question": yes, or -y; without a terminal and without -y it is no
  [ "$ASSUME_YES" = 1 ] && return 0
  [ -t 0 ] || return 1
  local answer
  read -r -p "$1 [y/N] " answer
  [ "$answer" = y ] || [ "$answer" = Y ]
}
ask_password() { # ask_password VARIABLE for-whom : hidden, twice and with the minimum length, or one line from standard input
  local __name=$1 first second
  if [ -t 0 ]; then
    while :; do
      read -r -s -p "Password for $2 (at least $MIN_PASSWORD_LENGTH characters): " first; echo
      if [ "${#first}" -lt "$MIN_PASSWORD_LENGTH" ]; then echo "Too short: at least $MIN_PASSWORD_LENGTH characters." >&2; continue; fi
      read -r -s -p "Again: " second; echo
      [ "$first" = "$second" ] && break
      echo "The two passwords differ." >&2
    done
  else
    read -r first
    [ "${#first}" -ge "$MIN_PASSWORD_LENGTH" ] || die "the password needs at least $MIN_PASSWORD_LENGTH characters"
  fi
  printf -v "$__name" '%s' "$first"
}
env_get() { sed -n "s/^$1=//p" "$ENV_FILE" | head -n 1; }
node_major() { command -v node >/dev/null 2>&1 && node -p 'process.versions.node.split(".")[0]' || echo none; }

# The release is built next to the running one. npm runs as the service user and runs NO package scripts; afterwards the files belong to
# root, so the service can read but not change its own code.
build_release() { # build_release SOURCE_DIR -> prints the new release directory
  local source=$1 dir file
  for file in package.json package-lock.json apps/api/src/server.js; do [ -f "$source/$file" ] || die "not a Skrifari source: $source/$file is missing"; done
  dir="$OPT/releases/$(date -u +%Y%m%d-%H%M%S)-$$"
  mkdir -p "$dir"
  tar -C "$source" --exclude=node_modules --exclude=.git --exclude='.env' --exclude='.env.*' --exclude=coverage --exclude=dist --exclude=test-results --exclude=tests --exclude='apps/*/test' -cf - . | tar -C "$dir" -xf -
  # the source may come from a repository: nothing in it is followed as a link by root
  if [ -f "$source/.env.example" ] && [ ! -L "$source/.env.example" ]; then cp "$source/.env.example" "$dir/"; fi
  chown -R "$SERVICE_USER:$SERVICE_USER" "$dir"
  info "installing the packages (production only)" >&2
  (cd "$dir" && runuser -u "$SERVICE_USER" -- env HOME="$dir/.home" npm ci --omit=dev --ignore-scripts --no-audit --no-fund >&2) || { rm -rf "${dir:?}"; die "npm ci failed"; }
  rm -rf "${dir:?}/.home"
  chown -R root:root "$dir"
  chmod -R go+rX,go-w "$dir"
  printf '%s\n' "$dir"
}

run_in_release() { # run_in_release DIR command... : as the service user, with the settings of the installation
  local dir=$1 line
  shift
  (
    cd "$dir" || exit 1
    # read line by line, as systemd does: the file is data, never shell code (a connection string may hold & ; $ and spaces)
    while IFS= read -r line; do
      [[ "$line" =~ ^[A-Z_]+= ]] && export "${line?}"
    done <"$ENV_FILE"
    runuser -u "$SERVICE_USER" -- "$@"
  )
}

switch_to() { ln -sfn "$1" "$OPT/current.new" && mv -T "$OPT/current.new" "$OPT/current"; }

healthy() { # healthy [seconds]
  local host port i
  host=$(env_get SKRIFARI_HOST); port=$(env_get SKRIFARI_PORT)
  [ "$host" = 0.0.0.0 ] && host=127.0.0.1
  for ((i = 0; i < ${1:-60}; i++)); do
    curl -fsS --max-time 3 "http://$host:$port/ready" >/dev/null 2>&1 && return 0
    sleep 1
  done
  return 1
}

prune_releases() {
  local current old
  current=$(readlink -f "$OPT/current")
  find "$OPT/releases" -mindepth 1 -maxdepth 1 -type d | sort -r | tail -n +$((KEEP_RELEASES + 1)) | while read -r old; do
    [ "$(readlink -f "$old")" = "$current" ] || rm -rf "${old:?}"
  done
}
