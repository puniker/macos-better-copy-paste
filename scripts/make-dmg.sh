#!/usr/bin/env bash
# Compila Better Copy Paste en Release y lo empaqueta en dist/better-copy-paste-<versión>.dmg,
# junto con su .sha256. Se puede ejecutar desde cualquier directorio.
#
# El .app se llama "Better Copy Paste.app" (con espacios): todas las rutas van entre comillas.
#
# Solo usa herramientas del sistema: xcodebuild, hdiutil, ditto, codesign, PlistBuddy y shasum.
# La firma es la del proyecto: ad-hoc ("-") con hardened runtime y sin entitlements en Release.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"

readonly PROJECT="BetterCopyPaste.xcodeproj"
readonly SCHEME="BetterCopyPaste"
readonly DERIVED_DATA="build"
# Nombre visible del producto (PRODUCT_NAME): nombre del .app, del ejecutable y del volumen.
readonly APP_NAME="Better Copy Paste"
# Slug sin espacios para el nombre del DMG y de los temporales.
readonly DMG_SLUG="better-copy-paste"
readonly APP="${DERIVED_DATA}/Build/Products/Release/${APP_NAME}.app"
readonly STAGING="${DERIVED_DATA}/dmg-staging"
readonly DIST="dist"
readonly PLISTBUDDY="/usr/libexec/PlistBuddy"
readonly REQUIRED_ARCHS=(arm64 x86_64)

MOUNT_POINT=""

log() { printf '\n==> %s\n' "$*"; }
fail() { printf '\nerror: %s\n' "$*" >&2; exit 1; }

cleanup() {
    if [[ -n "${MOUNT_POINT}" ]]; then
        if mount | grep -qF " on ${MOUNT_POINT} "; then
            hdiutil detach -quiet "${MOUNT_POINT}" 2>/dev/null \
                || hdiutil detach -force -quiet "${MOUNT_POINT}" 2>/dev/null \
                || printf 'aviso: no se pudo desmontar %s\n' "${MOUNT_POINT}" >&2
        fi
        rmdir "${MOUNT_POINT}" 2>/dev/null || true
    fi
    rm -rf "${STAGING}"
}
trap cleanup EXIT

bundle_version() {
    "${PLISTBUDDY}" -c "Print :CFBundleShortVersionString" "$1/Contents/Info.plist"
}

# Comprueba la firma de un .app: válida, con hardened runtime y sin get-task-allow.
verify_signature() {
    local app="$1"
    codesign --verify --strict --deep --verbose=2 "${app}" \
        || fail "La firma de ${app} no es válida."

    local details
    details="$(codesign -dv "${app}" 2>&1)"
    grep -Eq '^CodeDirectory .*flags=0x[0-9a-f]+\([^)]*runtime[^)]*\)' <<<"${details}" \
        || fail "${app} no está firmado con hardened runtime:"$'\n'"${details}"

    local entitlements
    entitlements="$(codesign -d --entitlements - --xml "${app}" 2>/dev/null || true)"
    if grep -q 'get-task-allow' <<<"${entitlements}"; then
        fail "${app} tiene el entitlement get-task-allow (¿build de Debug?)."
    fi
}

# Exige que un Mach-O contenga todas las arquitecturas de REQUIRED_ARCHS.
require_universal() {
    local binary="$1" archs arch
    archs="$(lipo -archs "${binary}" 2>/dev/null)" \
        || fail "No se pueden leer las arquitecturas de ${binary}."
    for arch in "${REQUIRED_ARCHS[@]}"; do
        [[ " ${archs} " == *" ${arch} "* ]] \
            || fail "${binary} no es universal: contiene '${archs}' y falta ${arch}."
    done
    echo "${binary#"${ROOT}/"}: ${archs}"
}

# Ejecutable principal y Mach-O embebidos en Frameworks/ y PlugIns/. Los ficheros sin código
# (como el bundle de recursos de KeyboardShortcuts) se ignoran.
verify_architectures() {
    local app="$1" dir file
    require_universal "${app}/Contents/MacOS/${APP_NAME}"
    for dir in "${app}/Contents/Frameworks" "${app}/Contents/PlugIns"; do
        [[ -d "${dir}" ]] || continue
        while IFS= read -r -d '' file; do
            if file -b "${file}" | grep -q 'Mach-O'; then
                require_universal "${file}"
            fi
        done < <(find "${dir}" -type f -print0)
    done
}

log "Compilando ${SCHEME} en Release (universal)"
xcodebuild \
    -project "${PROJECT}" \
    -scheme "${SCHEME}" \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "${DERIVED_DATA}" \
    -quiet \
    clean build
[[ -d "${APP}" ]] || fail "No se encuentra ${APP} tras compilar."

log "Verificando la firma de ${APP}"
verify_signature "${APP}"

log "Verificando que es universal (${REQUIRED_ARCHS[*]})"
verify_architectures "${APP}"

VERSION="$(bundle_version "${APP}")"
[[ -n "${VERSION}" ]] || fail "CFBundleShortVersionString vacío en ${APP}."
readonly VERSION
readonly DMG_NAME="${DMG_SLUG}-${VERSION}.dmg"
readonly DMG="${DIST}/${DMG_NAME}"
echo "Versión ${VERSION}"

log "Preparando el contenido del DMG"
rm -rf "${STAGING}"
mkdir -p "${STAGING}" "${DIST}"
ditto "${APP}" "${STAGING}/${APP_NAME}.app"
ln -s /Applications "${STAGING}/Applications"

log "Creando ${DMG}"
hdiutil create \
    -volname "${APP_NAME} ${VERSION}" \
    -srcfolder "${STAGING}" \
    -fs HFS+ \
    -format UDZO \
    -ov \
    "${DMG}"

log "Verificando la imagen"
hdiutil verify "${DMG}"

log "Montando el DMG para comprobar su contenido"
tmp_root="${TMPDIR:-/tmp}"
MOUNT_POINT="$(mktemp -d "${tmp_root%/}/${DMG_SLUG}-dmg.XXXXXX")"
hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "${MOUNT_POINT}" "${DMG}" >/dev/null
mounted_app="${MOUNT_POINT}/${APP_NAME}.app"
[[ -d "${mounted_app}" ]] || fail "El DMG no contiene ${APP_NAME}.app."
[[ -L "${MOUNT_POINT}/Applications" && "$(readlink "${MOUNT_POINT}/Applications")" == "/Applications" ]] \
    || fail "El DMG no contiene el enlace Applications -> /Applications."
codesign --verify --strict --deep --verbose=2 "${mounted_app}" \
    || fail "La firma del .app dentro del DMG no es válida."
verify_architectures "${mounted_app}"
mounted_version="$(bundle_version "${mounted_app}")"
[[ "${mounted_version}" == "${VERSION}" ]] \
    || fail "Versión dentro del DMG (${mounted_version}) distinta de ${VERSION}."
hdiutil detach -quiet "${MOUNT_POINT}"
rmdir "${MOUNT_POINT}"
MOUNT_POINT=""
echo "Contenido correcto: ${APP_NAME}.app firmado (${mounted_version}) y enlace Applications."

log "Calculando SHA-256"
# Nombre sin ruta, para que `shasum -a 256 -c` funcione dentro de dist/.
(cd "${DIST}" && shasum -a 256 "${DMG_NAME}" > "${DMG_NAME}.sha256")

log "DMG listo"
echo "Ruta:    ${ROOT}/${DMG}"
echo "Tamaño:  $(du -h "${DMG}" | cut -f1 | tr -d '[:space:]')"
echo "SHA-256: $(cut -d ' ' -f1 "${DMG}.sha256")"
