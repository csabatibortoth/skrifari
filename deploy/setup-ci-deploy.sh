#!/usr/bin/env bash
# Copyright 2026 Csaba Tóth
# SPDX-License-Identifier: Apache-2.0
# One-time setup of automatic deployment on a server that already runs Skrifari: the command /usr/local/sbin/skrifari-deploy, a sudo rule
# that lets ONE user start exactly that command without arguments, and a read-only repository token that only root can read.
#   sudo deploy/setup-ci-deploy.sh --repo URL [--branch develop] [--runner-user gitea-runner]      (the token is asked, or read from stdin)
set -Eeuo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
REPO='' BRANCH=develop RUNNER_USER=gitea-runner
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO=${2:?}; shift 2 ;;
    --branch) BRANCH=${2:?}; shift 2 ;;
    --runner-user) RUNNER_USER=${2:?}; shift 2 ;;
    -h | --help) echo "usage: sudo deploy/setup-ci-deploy.sh --repo URL [--branch develop] [--runner-user gitea-runner]"; exit 0 ;;
    *) die "unknown option: $1" ;;
  esac
done
need_root
[[ "$REPO" =~ ^(https|file)://[A-Za-z0-9./_:-]+$ ]] || die "--repo must be an https address without a user name or token"
[[ "$BRANCH" =~ ^[A-Za-z0-9._/-]+$ ]] || die "invalid branch"
[[ "$RUNNER_USER" =~ ^[a-z_][a-z0-9_-]*$ ]] && id "$RUNNER_USER" >/dev/null 2>&1 || die "no such user: $RUNNER_USER"
export DEBIAN_FRONTEND=noninteractive
command -v git >/dev/null && command -v sudo >/dev/null || { apt-get update -qq && apt-get install -y -qq git sudo >/dev/null; }
if [ -t 0 ]; then read -r -s -p "Read-only repository token: " token; echo; else read -r token; fi
[ -n "$token" ] || die "no token given"
install -d -m 755 "$ETC"
(umask 077 && printf '%s\n' "$token" >"$ETC/deploy-token")
unset token
chown root:root "$ETC/deploy-token" && chmod 600 "$ETC/deploy-token"
printf 'REPO=%s\nBRANCH=%s\n' "$REPO" "$BRANCH" >"$ETC/deploy.conf"
chmod 644 "$ETC/deploy.conf"
install -o root -g root -m 755 "$HERE/skrifari-deploy" /usr/local/sbin/skrifari-deploy
# the scripts that run as root are installed here, owned by root: a push cannot change them
install -d -o root -g root -m 755 /usr/local/lib/skrifari-deploy
install -o root -g root -m 755 "$HERE/update.sh" /usr/local/lib/skrifari-deploy/update.sh
install -o root -g root -m 644 "$HERE/lib.sh" "$HERE/skrifari.service" /usr/local/lib/skrifari-deploy/
rule=$(mktemp)
# the "" means: only without arguments
printf '%s ALL=(root) NOPASSWD: /usr/local/sbin/skrifari-deploy ""\n' "$RUNNER_USER" >"$rule"
visudo -cqf "$rule" || { rm -f "$rule"; die "the sudo rule is not valid"; }
install -o root -g root -m 440 "$rule" /etc/sudoers.d/skrifari-deploy
rm -f "$rule"
info "ready: user $RUNNER_USER may run: sudo -n /usr/local/sbin/skrifari-deploy"
