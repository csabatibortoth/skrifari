#!/usr/bin/env bash
# Copyright 2026 Csaba Tóth
# SPDX-License-Identifier: Apache-2.0
# Installs Skrifari from the directory it is in (an unpacked release archive or a checkout) as a systemd service.
set -Eeuo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"

usage() {
  cat <<'HELP'
Usage: sudo deploy/install.sh [options]
  --host ADDRESS        address the API listens on (default 127.0.0.1; the LAN address when a proxy on another machine reaches it)
  --port N              (default 3000)
  --mongo-uri URI       use this MongoDB (external or already secured); nothing is installed or changed for the database
  --mongo-auth          turn on authentication of the LOCAL MongoDB and create an administrator and a user for Skrifari
  --redis-url URL       use this Redis; otherwise a local one is installed with a password
  --admin-email E       create the first administrator (the password is asked, or read from standard input)
  --admin-name NAME     (default Administrator)
  -y, --yes             do not ask (also: replace another Node.js version with the one needed)
An existing local MongoDB is used as it is. HTTPS is the job of a reverse proxy: the session cookie is Secure.
HELP
}

HOST=127.0.0.1 PORT=3000 MONGO_URI='' MONGO_AUTH=0 REDIS_URL='' ADMIN_EMAIL='' ADMIN_NAME=Administrator
while [ $# -gt 0 ]; do
  case "$1" in
    --host) HOST=${2:?}; shift 2 ;;
    --port) PORT=${2:?}; shift 2 ;;
    --mongo-uri) MONGO_URI=${2:?}; shift 2 ;;
    --mongo-auth) MONGO_AUTH=1; shift ;;
    --redis-url) REDIS_URL=${2:?}; shift 2 ;;
    --admin-email) ADMIN_EMAIL=${2:?}; shift 2 ;;
    --admin-name) ADMIN_NAME=${2:?}; shift 2 ;;
    -y | --yes) ASSUME_YES=1; shift ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
done
[[ "$HOST" =~ ^[0-9a-fA-F.:]+$ ]] || die "--host must be an IP address"
[[ "$PORT" =~ ^[0-9]+$ ]] && [ "$PORT" -ge 1024 ] && [ "$PORT" -le 65535 ] || die "--port must be from 1024 to 65535"
[ -z "$MONGO_URI" ] || [ "$MONGO_AUTH" = 0 ] || die "--mongo-auth is for the local MongoDB, not together with --mongo-uri"
need_root
# the password is asked FIRST, before anything is installed: a wrong one must not leave a half finished installation
password=''
[ -z "$ADMIN_EMAIL" ] || ask_password password "$ADMIN_EMAIL"
[ ! -e "$OPT/current" ] || die "Skrifari is installed already: use deploy/update.sh"
. /etc/os-release
case "$ID:$VERSION_CODENAME" in debian:trixie | debian:bookworm | ubuntu:noble) ;; *) die "supported: Debian 12 and 13, Ubuntu 24.04 (found $ID $VERSION_CODENAME)" ;; esac
export DEBIAN_FRONTEND=noninteractive

info "base packages"
apt-get update -qq
apt-get install -y -qq ca-certificates curl gnupg openssl >/dev/null

add_repo() { # add_repo name key-url "deb line after the signed-by option"
  install -m 0755 -d /usr/share/keyrings
  curl -fsSL "$2" | gpg --dearmor --yes -o "/usr/share/keyrings/$1.gpg"
  chmod 644 "/usr/share/keyrings/$1.gpg"
  printf 'deb [signed-by=/usr/share/keyrings/%s.gpg] %s\n' "$1" "$3" >"/etc/apt/sources.list.d/$1.list"
  apt-get update -qq
}

found=$(node_major)
if [ "$found" != "$NODE_MAJOR" ]; then
  if [ "$found" != none ]; then
    confirm "Node.js $found is installed. Replace it with Node.js $NODE_MAJOR (other programs on this server would use it too)?" || die "Node.js $NODE_MAJOR is needed"
  fi
  info "Node.js $NODE_MAJOR"
  add_repo skrifari-nodesource https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key "https://deb.nodesource.com/node_$NODE_MAJOR.x nodistro main"
  # this major version must win over a newer one: also one from NodeSource itself (its other series are the same origin)
  printf 'Package: nodejs\nPin: version %s.*\nPin-Priority: 1001\n' "$NODE_MAJOR" >/etc/apt/preferences.d/skrifari-nodejs
  apt-get update -qq
  apt-get install -y -qq --allow-downgrades nodejs >/dev/null
  [ "$(node_major)" = "$NODE_MAJOR" ] || die "Node.js $NODE_MAJOR did not become the node in use ($(command -v node): $(node -v))"
fi
[ -x /usr/bin/node ] || die "/usr/bin/node is missing (the service uses it)"

if [ -z "$MONGO_URI" ]; then
  if ! command -v mongod >/dev/null 2>&1; then
    grep -qw avx /proc/cpuinfo || die "this processor shows no AVX: MongoDB $MONGODB_SERIES cannot run (or use --mongo-uri)"
    info "MongoDB $MONGODB_SERIES"
    dist=$ID suite=$VERSION_CODENAME component=main
    [ "$ID" = ubuntu ] && component=multiverse
    add_repo skrifari-mongodb "$MONGODB_KEY_URL" "https://repo.mongodb.org/apt/$dist $suite/mongodb-org/$MONGODB_SERIES $component"
    apt-get install -y -qq mongodb-org >/dev/null
  else
    info "using the MongoDB that is installed: $(mongod --version | head -n 1)"
  fi
  systemctl enable mongod >/dev/null 2>&1
  systemctl start mongod
  for _ in $(seq 1 60); do mongosh --quiet --eval 'db.adminCommand({ping:1}).ok' >/dev/null 2>&1 && break; sleep 1; done
fi

REDIS_PASSWORD=''
if [ -z "$REDIS_URL" ]; then
  if command -v redis-server >/dev/null 2>&1; then
    die "a Redis is installed already: give Skrifari its address with --redis-url (its settings are not changed)"
  fi
  info "Redis (local, with a password)"
  apt-get install -y -qq redis-server >/dev/null
  REDIS_PASSWORD=$(openssl rand -hex 24)
  (umask 027 && printf 'bind 127.0.0.1 -::1\nrequirepass %s\n' "$REDIS_PASSWORD" >/etc/redis/skrifari.conf)
  chown root:redis /etc/redis/skrifari.conf
  grep -q '^include /etc/redis/skrifari.conf' /etc/redis/redis.conf || printf '\ninclude /etc/redis/skrifari.conf\n' >>/etc/redis/redis.conf
  systemctl enable redis-server >/dev/null 2>&1
  systemctl restart redis-server
  REDIS_URL="redis://:$REDIS_PASSWORD@127.0.0.1:6379"
fi

if [ -z "$MONGO_URI" ] && [ "$MONGO_AUTH" = 1 ]; then
  grep -qE '^[[:space:]]*authorization:[[:space:]]*enabled' /etc/mongod.conf && die "authentication is on already: pass the connection string with --mongo-uri"
  grep -qE '^security:' /etc/mongod.conf && die "/etc/mongod.conf has a security section: turn authentication on there yourself and use --mongo-uri"
  confirm "Turn on MongoDB authentication? Every other program that uses this MongoDB without a password stops working." || die "not changed"
  info "MongoDB authentication"
  admin_password=$(openssl rand -hex 24) app_password=$(openssl rand -hex 24)
  mkdir -p "$ETC" && chmod 755 "$ETC"
  (umask 077 && printf 'MongoDB administrator "skrifari-admin": %s\n' "$admin_password" >"$ETC/mongodb-admin.txt")
  # the passwords go to mongosh on standard input, not on a command line
  mongosh --quiet >/dev/null <<JS
db.getSiblingDB('admin').createUser({ user: 'skrifari-admin', pwd: '$admin_password', roles: ['userAdminAnyDatabase', 'readWriteAnyDatabase', 'backup', 'restore'] });
db.getSiblingDB('skrifari').createUser({ user: 'skrifari', pwd: '$app_password', roles: [{ role: 'readWrite', db: 'skrifari' }] });
JS
  printf '\nsecurity:\n  authorization: enabled\n' >>/etc/mongod.conf
  systemctl restart mongod
  MONGO_URI="mongodb://skrifari:$app_password@127.0.0.1:27017/skrifari?authSource=skrifari"
fi
[ -n "$MONGO_URI" ] || MONGO_URI=mongodb://127.0.0.1:27017/skrifari

info "user, folders and settings"
id "$SERVICE_USER" >/dev/null 2>&1 || useradd --system --home-dir "$OPT" --no-create-home --shell /usr/sbin/nologin "$SERVICE_USER"
install -d -m 755 "$OPT" "$OPT/releases" "$ETC"
install -d -m 700 "$BACKUPS"
(
  umask 027
  cat >"$ENV_FILE" <<ENV
# Skrifari settings. Contains secrets: root and the service group only.
NODE_ENV=production
SKRIFARI_HOST=$HOST
SKRIFARI_PORT=$PORT
SKRIFARI_MONGODB_URI=$MONGO_URI
SKRIFARI_REDIS_URL=$REDIS_URL
SKRIFARI_SESSION_SECRET=$(openssl rand -hex 48)
ENV
)
chown "root:$SERVICE_USER" "$ENV_FILE"
chmod 640 "$ENV_FILE"

dir=$(build_release "$(dirname "$HERE")")
info "database setup"
run_in_release "$dir" node apps/api/src/database/migrate-cli.js
switch_to "$dir"
install -m 644 "$HERE/skrifari.service" "$UNIT"
systemctl daemon-reload
systemctl enable "$SERVICE" >/dev/null 2>&1
systemctl restart "$SERVICE"
healthy 60 || die "the service does not become ready: journalctl -u $SERVICE -n 50"

if [ -n "$ADMIN_EMAIL" ]; then
  if printf '%s' "$password" | run_in_release "$dir" node apps/api/src/cli/create-admin.js "$ADMIN_EMAIL" "$ADMIN_NAME"; then
    :
  else
    warn "the administrator was NOT created. Everything else is installed: run   sudo $HERE/create-admin.sh $ADMIN_EMAIL"
  fi
  unset password
else
  warn "no administrator yet: run   sudo $HERE/create-admin.sh <e-mail>"
fi
info "installed: http://$HOST:$PORT/ready answers. Settings: $ENV_FILE"
[ "$HOST" = 127.0.0.1 ] || warn "the API is reachable on $HOST:$PORT over plain HTTP: allow that port only from your reverse proxy (firewall)"
