#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# init.d/homeproxy prepares the directory the dashboard is served from. The
# jailed sing-box (user sing-box) exits when it cannot read it, so it has to be
# readable whatever the umask was and whatever an earlier run left behind.

ROOT="${1:-.}"
WORK="${2:-/tmp/hp-dashboard-prepare-test}"

ROOT="$(cd "$ROOT" && pwd)"
FAILED=0

rm -rf "$WORK"
mkdir -p "$WORK"

for name in dashboard_prepare dashboard_readable; do
	sed -n "/^$name() {/,/^}/p" "$ROOT/root/etc/init.d/homeproxy"
done > "$WORK/functions.sh"
. "$ROOT/root/etc/homeproxy/scripts/defaults.sh"
. "$WORK/functions.sh"

config_get() { eval "$1=\"\$4\""; }

HP_DIR="$WORK/etc"
RUN_DIR="$WORK/run"
DASHBOARD_DIR="$RUN_DIR/dashboard"
WEB="$DASHBOARD_DIR/web"

mode() { ls -ld "$1" | cut -c1-10; }

check() {
	if eval "$2"; then
		echo "PASS: dashboard directory: $1"
	else
		echo "FAIL: dashboard directory: $1"
		ls -laR "$RUN_DIR" | sed 's/^/	/'
		FAILED=1
	fi
}

prepare() { ( umask 077; dashboard_prepare && dashboard_readable ); }

reset() {
	rm -rf "$HP_DIR" "$RUN_DIR"
	mkdir -p "$HP_DIR" "$RUN_DIR"
}

served_readable() {
	[ "$(mode "$DASHBOARD_DIR")" = "drwxr-xr-x" ] && [ "$(mode "$WEB/")" = "drwxr-xr-x" ] \
		&& [ "$(mode "$WEB/index.html")" = "-rw-r--r--" ]
}

reset
check "the placeholder page is readable" 'prepare && served_readable'

chmod 0700 "$DASHBOARD_DIR" "$WEB"
chmod 0600 "$WEB/index.html"
check "existing files are made readable" 'prepare && served_readable'

reset
mkdir -p "$HP_DIR/dashboard/web"
echo bundled > "$HP_DIR/dashboard/web/index.html"
check "the bundled files are linked and readable" 'prepare && [ -L "$WEB" ] && served_readable'

chmod 0700 "$DASHBOARD_DIR"
check "an existing directory with the link is made readable" 'prepare && [ -L "$WEB" ] && served_readable'

rm -rf "$HP_DIR/dashboard"
check "a link left dangling by the removed bundled files gives way to the placeholder page" \
	'prepare && [ ! -L "$WEB" ] && served_readable && grep -q "not downloaded yet" "$WEB/index.html" && [ ! -e "$DASHBOARD_DIR/archive.ver" ]'

exit $FAILED
