#!/usr/bin/env bash
# Copyright 2026 Csaba Tóth
# SPDX-License-Identifier: Apache-2.0
# Removes the Skrifari service and its files. The database, the settings and the backups stay; MongoDB, Redis and Node.js are not touched.
set -Eeuo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
case "${1:-}" in -y | --yes) ASSUME_YES=1 ;; "") ;; *) die "usage: sudo deploy/uninstall.sh [-y]" ;; esac
need_root
confirm "Remove the Skrifari service and $OPT? The database, $ETC and $BACKUPS stay." || die "nothing removed"
systemctl disable --now "$SERVICE" 2>/dev/null || true
rm -f "$UNIT" /usr/local/sbin/skrifari-deploy /etc/sudoers.d/skrifari-deploy
rm -rf /usr/local/lib/skrifari-deploy
systemctl daemon-reload
rm -rf "${OPT:?}"
info "removed. Kept: the database, $ETC (settings with secrets), $BACKUPS. Delete them yourself when you are sure."
