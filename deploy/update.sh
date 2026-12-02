#!/usr/bin/env bash
# Copyright 2026 Csaba Tóth
# SPDX-License-Identifier: Apache-2.0
# Updates an installation to the version in the directory it is in: backup, build beside the running one, switch, check, roll back by itself.
set -Eeuo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
SKIP_BACKUP=0
SOURCE=$(dirname "$HERE")
while [ $# -gt 0 ]; do
  case "$1" in
    --skip-backup) SKIP_BACKUP=1; shift ;;
    --source) SOURCE=${2:?}; shift 2 ;; # the new version, when this script is installed apart from it (automatic deployment)
    -h | --help) echo "Usage: sudo deploy/update.sh [--skip-backup] [--source DIR]"; exit 0 ;;
    *) die "unknown option: $1" ;;
  esac
done
need_root
[ -L "$OPT/current" ] && [ -f "$ENV_FILE" ] || die "Skrifari is not installed: use deploy/install.sh"
exec 9>/run/skrifari-update.lock
flock -n 9 || die "another update is running"
[ "$(node_major)" = "$NODE_MAJOR" ] || die "Node.js $NODE_MAJOR is needed, found $(node_major)"

previous=$(readlink -f "$OPT/current")
if [ "$SKIP_BACKUP" = 0 ]; then
  command -v mongodump >/dev/null 2>&1 || die "mongodump is missing: install mongodb-database-tools, or --skip-backup if you have another backup"
  target="$BACKUPS/before-update-$(date -u +%Y%m%d-%H%M%S).gz"
  info "backup to $target"
  config=$(mktemp)
  chmod 600 "$config"
  printf 'uri: "%s"\n' "$(env_get SKRIFARI_MONGODB_URI)" >"$config" # the connection string stays off the command line
  mongodump --config="$config" --archive="$target" --gzip --quiet || { rm -f "$config"; die "the backup failed: nothing was changed"; }
  rm -f "$config"
  chmod 600 "$target"
  find "$BACKUPS" -maxdepth 1 -name 'before-update-*.gz' | sort -r | tail -n +11 | while read -r old; do rm -f "$old"; done
fi

dir=$(build_release "$SOURCE")
info "database migrations"
run_in_release "$dir" node apps/api/src/database/migrate-cli.js || { rm -rf "${dir:?}"; die "the migration failed: the running version was not touched"; }
switch_to "$dir"
install -m 644 "$HERE/skrifari.service" "$UNIT"
systemctl daemon-reload
# a restart that fails counts as a failed update: the old process may still answer the health check
if systemctl restart "$SERVICE" && healthy 60; then
  prune_releases
  info "updated: $dir"
else
  warn "the new version does not become ready: going back"
  switch_to "$previous"
  systemctl restart "$SERVICE" || true # the health check below decides, with its own message
  healthy 60 || die "the previous version does not become ready either: journalctl -u $SERVICE -n 50"
  die "update failed, the previous version runs again (database migrations are not undone; the failed release is kept in $dir)"
fi
