#!/bin/zsh
# Mantiene al día tu Editroom con los menús en español: trae lo nuevo del original (robbietilton/Editroom),
# lo junta con la traducción, compila e instala la app en /Applications.
#
#   scripts/actualizar.sh                 actualiza si hay algo nuevo
#   scripts/actualizar.sh --forzar        compila e instala aunque no haya nada nuevo
#   scripts/actualizar.sh --programar     lo ejecuta solo cada domingo a las 10:00 (o al despertar el Mac)
#   scripts/actualizar.sh --desprogramar  quita la ejecución automática
#
# La app que instala no busca actualizaciones del original: si lo hiciera, las instalaría encima, en inglés.
# Si el original cambia las mismas líneas que la traducción, se para sin instalar nada y avisa.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
UPSTREAM=https://github.com/robbietilton/Editroom.git
APP=Editroom
DESTINO=/Applications/$APP.app
TRABAJO="$HOME/Library/Caches/EditroomES"
MARCA="$TRABAJO/ultima-compilacion"
LOG="$HOME/Library/Logs/Editroom-actualizar.log"
AGENTE=com.luisnian.editroom.actualizar
PLIST="$HOME/Library/LaunchAgents/$AGENTE.plist"
# Archivos con menús traducidos: si el original los cambia, puede haber algún menú nuevo en inglés.
CON_MENUS=(Editroom/App/EditroomApp.swift Editroom/UI/TimelineCanvas.swift Editroom/UI/TimelinePanel.swift
           Editroom/UI/LibraryView.swift Editroom/UI/TabStrip.swift Editroom/UI/SettingsView.swift)

# Notificación del sistema y línea en Terminal (o en el log).
aviso() {
  print -r -- "$(date '+%Y-%m-%d %H:%M')  $1"
  osascript -e 'on run argv' -e 'display notification (item 1 of argv) with title "Editroom"' -e 'end run' "$1" \
    >/dev/null 2>&1 || true
}

case "${1:-}" in
  --programar)
    mkdir -p "${PLIST:h}" "${LOG:h}"
    cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>$AGENTE</string>
	<key>ProgramArguments</key>
	<array><string>/bin/zsh</string><string>$REPO/scripts/actualizar.sh</string></array>
	<key>StartCalendarInterval</key>
	<dict><key>Weekday</key><integer>0</integer><key>Hour</key><integer>10</integer><key>Minute</key><integer>0</integer></dict>
	<key>EnvironmentVariables</key>
	<dict><key>PATH</key><string>/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin</string></dict>
	<key>StandardOutPath</key><string>$LOG</string>
	<key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
EOF
    launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$PLIST"
    print "Programado: cada domingo a las 10:00. Lo que haga queda en $LOG"
    exit 0 ;;
  --desprogramar)
    launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
    rm -f "$PLIST"
    print "Ya no se actualiza solo."
    exit 0 ;;
  ""|--forzar) ;;
  *) print "Opción desconocida: $1"; exit 2 ;;
esac

cd "$REPO"
mkdir -p "$TRABAJO"

# Los commits de fusión necesitan un autor; si git no lo tiene configurado, se usa el tuyo de GitHub.
git config user.name >/dev/null || export GIT_AUTHOR_NAME="Luis Nieto" GIT_COMMITTER_NAME="Luis Nieto"
git config user.email >/dev/null || export GIT_AUTHOR_EMAIL="266697503+luisnian@users.noreply.github.com" \
                                          GIT_COMMITTER_EMAIL="266697503+luisnian@users.noreply.github.com"

if ! git diff --quiet || ! git diff --cached --quiet; then
  aviso "Hay cambios sin guardar en $REPO: no actualizo para no pisarlos."
  exit 1
fi

git remote get-url upstream >/dev/null 2>&1 || git remote add upstream "$UPSTREAM"
git checkout -q main
git pull -q --ff-only origin main || { aviso "Tu main local y el de GitHub han divergido; no actualizo."; exit 1 }
git fetch -q upstream main

ANTES=$(git rev-parse HEAD)
if ! git merge -q --no-edit upstream/main; then
  git merge --abort
  aviso "El original ha cambiado las mismas líneas que la traducción. No he instalado nada: hay que resolverlo a mano."
  exit 1
fi
if [[ $(git rev-parse HEAD) != "$ANTES" ]]; then
  git push -q origin main || print "No he podido subir main a GitHub; se intentará la próxima vez."
  if [[ -n "$(git diff --name-only "$ANTES" HEAD -- $CON_MENUS)" ]]; then
    aviso "El original ha cambiado archivos con menús: puede que algún menú nuevo salga en inglés."
  fi
fi

COMMIT=$(git rev-parse HEAD)
if [[ "${1:-}" != --forzar && -d "$DESTINO" && -f "$MARCA" && "$(<"$MARCA")" == "$COMMIT" ]]; then
  print "$(date '+%Y-%m-%d %H:%M')  Editroom ya está al día."
  exit 0
fi

print "Compilando…"
xcodebuild -quiet -project "$REPO/$APP.xcodeproj" -scheme "$APP" -configuration Release \
  -derivedDataPath "$TRABAJO/DerivedData" \
  CODE_SIGN_IDENTITY="-" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="" ENABLE_HARDENED_RUNTIME=NO build \
  || { aviso "La compilación ha fallado; sigues con la versión que tenías."; exit 1 }

NUEVA="$TRABAJO/DerivedData/Build/Products/Release/$APP.app"
# Sin dirección de actualizaciones la app no busca las del original. Cambiar Info.plist rompe la firma: se vuelve a firmar.
/usr/libexec/PlistBuddy -c "Delete :SUFeedURL" "$NUEVA/Contents/Info.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Set :SUEnableAutomaticChecks false" "$NUEVA/Contents/Info.plist" 2>/dev/null || true
codesign --force --deep --sign - "$NUEVA"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$NUEVA/Contents/Info.plist")

# Con Editroom abierto no se sustituye: se espera a que lo cierres. No cuenta `Editroom --mcp`, el puente que
# Claude Desktop deja en marcha para usar Editroom: no es la app abierta y puede seguir mientras se instala.
abierto() {
  local pid
  for pid in $(pgrep -x "$APP"); do
    [[ "$(ps -o args= -p "$pid")" == *--mcp* ]] || return 0
  done
  return 1
}
if abierto; then
  aviso "Editroom $VERSION está listo: se instalará cuando cierres Editroom."
  while abierto; do sleep 30; done
fi

rm -rf "$DESTINO.nueva"
ditto "$NUEVA" "$DESTINO.nueva"
rm -rf "$DESTINO"
mv "$DESTINO.nueva" "$DESTINO"
print -r -- "$COMMIT" > "$MARCA"
aviso "Editroom $VERSION instalado, con los menús en español."
