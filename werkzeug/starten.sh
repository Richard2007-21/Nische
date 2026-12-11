#!/bin/bash
# Startet Nische mit sauberer Umgebung.
#
# Wozu: Programme wie T3 Code oder Claude Code beenden nach ihrer Arbeit alles, was aus ihrer Shell
# gestartet wurde (SIGKILL, etwa zwei Minuten nach dem letzten Schritt). Sie erkennen diese Prozesse
# an ihren Umgebungsvariablen, und „open“ reicht die Umgebung an die App weiter. Mit leerer Umgebung
# bleibt Nische stehen. Von Hand im Terminal oder per Doppelklick gestartet braucht es das nicht.
#
# Aufruf: ./werkzeug/starten.sh [Pfad zur App]   (ohne Pfad: ~/Applications/Nische.app)
APP=${1:-$HOME/Applications/Nische.app}
[ -d "$APP" ] || { echo "Nicht gefunden: $APP" >&2; exit 1; }
exec env -i HOME="$HOME" USER="$USER" LOGNAME="$LOGNAME" PATH=/usr/bin:/bin:/usr/sbin:/sbin \
  TMPDIR="${TMPDIR:-/tmp}" /usr/bin/open "$APP"
