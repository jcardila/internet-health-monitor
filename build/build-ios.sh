#!/bin/zsh
# Versión para iPhone (uso personal, instalación con AltStore). Ver docs/IPHONE.md.
#
#   ./build/build-ios.sh test      Pruebas de la lógica (no necesita Xcode)
#   ./build/build-ios.sh probe     Revisión real en este Mac con el código del iPhone (no necesita Xcode)
#   ./build/build-ios.sh project   Genera el proyecto de Xcode (XcodeGen)
#   ./build/build-ios.sh ipa       Compila la app + widget sin firmar → artifacts/ios/MonitorConexion.ipa
#                                  (AltStore la firma con tu Apple ID gratuito al instalarla)
#
# La carpeta del repo está en OneDrive: todo lo compilado va a $TMPDIR para evitar bloqueos.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG="$ROOT/src/InternetHealth.iOS"
WORK="${TMPDIR:-/tmp}/ihm-ios"
mode="${1:-test}"

# Sin Xcode (solo herramientas de línea de comandos), Swift Testing necesita estas rutas.
CLT=/Library/Developer/CommandLineTools
testing_flags=()
if [[ "$(xcode-select -p)" == "$CLT" ]]; then
  FW="$CLT/Library/Developer/Frameworks"
  testing_flags=(-Xswiftc -F -Xswiftc "$FW"
                 -Xswiftc -plugin-path -Xswiftc "$CLT/usr/lib/swift/host/plugins/testing"
                 -Xlinker -F -Xlinker "$FW" -Xlinker -rpath -Xlinker "$FW"
                 -Xlinker -rpath -Xlinker "$CLT/Library/Developer/usr/lib")
fi

case "$mode" in
  test)
    cd "$PKG"
    swift test --scratch-path "$WORK/spm" "${testing_flags[@]}"
    ;;
  probe)
    cd "$PKG"
    swift run --scratch-path "$WORK/spm" ihm-probe "${@:2}"
    ;;
  project|ipa)
    if [[ "$(xcode-select -p)" == "$CLT" ]]; then
      echo "Falta Xcode (App Store). Después: sudo xcode-select -s /Applications/Xcode.app" >&2
      exit 1
    fi
    command -v xcodegen >/dev/null || brew install xcodegen
    cd "$PKG"
    # El .xcodeproj se genera FUERA de OneDrive: al regenerarlo dentro, OneDrive creaba copias en
    # conflicto ("MonitorConexion 2.xcodeproj") y xcodebuild no encontraba el proyecto.
    mkdir -p "$WORK/proj"
    export IHM_PKG="$PKG"
    xcodegen generate --spec project.yml --project "$WORK/proj"
    proj="$WORK/proj/MonitorConexion.xcodeproj"
    [[ "$mode" == "project" ]] && { echo "Proyecto: $proj"; open "$proj"; exit 0; }

    xcodebuild -project "$proj" -scheme MonitorConexion -configuration Release \
      -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$WORK/dd" \
      CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build | tail -5

    app="$WORK/dd/Build/Products/Release-iphoneos/MonitorConexion.app"
    rm -rf "$WORK/ipa" && mkdir -p "$WORK/ipa/Payload"
    ditto "$app" "$WORK/ipa/Payload/MonitorConexion.app"
    # Firma ad hoc solo para declarar el App Group (AltStore lee los permisos de la firma, crea el grupo
    # con tu cuenta y vuelve a firmar todo). Primero el widget, después la app que lo contiene.
    ent="$PKG/Entitlements/MonitorConexion.entitlements"
    payload="$WORK/ipa/Payload/MonitorConexion.app"
    for appex in "$payload"/PlugIns/*.appex; do codesign -f -s - --entitlements "$ent" "$appex"; done
    codesign -f -s - --entitlements "$ent" "$payload"
    mkdir -p "$ROOT/artifacts/ios"
    (cd "$WORK/ipa" && zip -qry "$ROOT/artifacts/ios/MonitorConexion.ipa" Payload)
    echo "Listo: $ROOT/artifacts/ios/MonitorConexion.ipa"
    ;;
  *)
    echo "Uso: $0 test|probe|project|ipa" >&2
    exit 2
    ;;
esac
