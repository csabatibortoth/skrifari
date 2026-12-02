#!/usr/bin/env bash
# Copyright 2026 Csaba Tóth
# SPDX-License-Identifier: Apache-2.0
# Creates an administrator on an installed Skrifari. The password is asked twice (hidden) or read from one line of standard input.
#   sudo deploy/create-admin.sh you@example.com ["Your Name"]
set -Eeuo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
[ $# -ge 1 ] && [ $# -le 2 ] || die "usage: sudo deploy/create-admin.sh <e-mail> [name]"
need_root
[ -L "$OPT/current" ] && [ -f "$ENV_FILE" ] || die "Skrifari is not installed: use deploy/install.sh"
password=''
ask_password password "$1"
printf '%s' "$password" | run_in_release "$(readlink -f "$OPT/current")" node apps/api/src/cli/create-admin.js "$1" "${2:-Administrator}"
