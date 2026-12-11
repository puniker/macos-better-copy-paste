# Better Copy Paste

Historial de portapapeles nativo para macOS: ligero, sin conexión a internet y open source.

[![Build y tests](https://github.com/puniker/macos-better-copy-paste/actions/workflows/build.yml/badge.svg)](https://github.com/puniker/macos-better-copy-paste/actions/workflows/build.yml)
[![Última versión](https://img.shields.io/github/v/release/puniker/macos-better-copy-paste?label=versi%C3%B3n)](https://github.com/puniker/macos-better-copy-paste/releases/latest)
[![Licencia MIT](https://img.shields.io/badge/licencia-MIT-blue.svg)](LICENSE)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-lightgrey.svg)](#instalación)

<!-- Captura de pantalla pendiente: añadir docs/screenshot.png y descomentar la línea siguiente.
![Panel de Better Copy Paste con el historial del portapapeles](docs/screenshot.png)
-->

## Características

- **Texto e imágenes:** guarda lo que copias en cualquier app. Si copias algo repetido, sube arriba en lugar de duplicarse.
- **Panel junto al cursor con ⌥⌘V** (atajo configurable): eliges un elemento y se pega en la app en la que estabas.
- **Búsqueda** por palabras y fragmentos, también en chino, japonés, coreano y tailandés.
- **Anclar** lo que usas a menudo: se queda arriba y no se borra.
- **Privada y ligera:** nada sale de tu Mac, ignora las contraseñas y las apps excluidas, y usa unos 20 MB de RAM y 0 % de CPU en reposo.

## Instalación

Requiere macOS 13 o posterior (Apple silicon e Intel).

1. **Descarga** el `.dmg` de la última versión (p. ej. `better-copy-paste-0.1.0.dmg`) en [Releases](https://github.com/puniker/macos-better-copy-paste/releases/latest).
2. **Ábrelo y arrastra** **Better Copy Paste** a la carpeta **Aplicaciones**.
3. **Permite que se abra.** La app no está notarizada por Apple ([ver por qué](#gatekeeper-la-app-no-está-notarizada)), así que, con la app ya en Aplicaciones, ejecuta en Terminal:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/Better Copy Paste.app"
   ```
4. **Ábrela** desde Aplicaciones. Aparece un icono en la barra de menús (no en el Dock).
5. **Activa el pegado automático:** clic derecho en el icono > **Ajustes… > Pegado > Conceder acceso…** y activa **Better Copy Paste** en *Privacidad y seguridad > Accesibilidad*. Sin este permiso la app funciona igual, pero solo copia: pegas tú con ⌘V.

**Opcional, verificar la descarga** (antes del paso 2): descarga también el `.sha256` de la misma versión en la misma carpeta que el `.dmg` y ejecuta:

```bash
cd ~/Downloads && shasum -a 256 -c better-copy-paste-*.dmg.sha256
```

Debe decir `OK`. Si dice `FAILED`, vuelve a descargar el `.dmg`.

**Actualizar:** sal de la app, repite los pasos 1–4 reemplazando la anterior y vuelve a conceder Accesibilidad (quítala de la lista con **−** y añádela de nuevo). El historial y los ajustes se conservan.

### Gatekeeper: la app no está notarizada

Better Copy Paste no está firmada con un certificado de desarrollador de Apple, así que macOS bloquea su primera apertura (y la de cada versión nueva). El comando del paso 3 quita esa marca de "descargado de internet" solo a esta app. Si prefieres no usar Terminal:

- **macOS 15 o posterior:** intenta abrirla, ve a **Ajustes del Sistema > Privacidad y seguridad** y pulsa **Abrir igualmente**.
- **macOS 13 y 14:** clic derecho sobre la app en Aplicaciones > **Abrir**.

En la [guía de instalación](docs/instalacion.md#gatekeeper-primera-apertura) se explica qué implica y cómo verificar la descarga.

## Primer uso

Pulsa **⌥⌘V** en cualquier app para ver el historial; **Enter** o un clic pegan el elemento elegido. Puedes cambiar el atajo en **Ajustes… > General**.
Más detalle en la [guía de uso](docs/uso.md) y, si algo no va, en [solución de problemas](docs/solucion-de-problemas.md).

## Compilar desde el código

```bash
brew install xcodegen
git clone https://github.com/puniker/macos-better-copy-paste && cd macos-better-copy-paste
xcodegen generate
open BetterCopyPaste.xcodeproj   # o compila desde Terminal:
xcodebuild -project BetterCopyPaste.xcodeproj -scheme BetterCopyPaste -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath build clean build
```

Requiere Xcode 16.3 o posterior. Tests y detalles en la [guía de contribución](CONTRIBUTING.md#compilar-y-ejecutar-los-tests).

## Documentación

- [Instalación](docs/instalacion.md): verificar la descarga, Gatekeeper, permiso de Accesibilidad, actualizar y desinstalar.
- [Uso y ajustes](docs/uso.md): atajo, teclas del panel, búsqueda, menú del icono y todas las opciones.
- [Privacidad](docs/privacidad.md): qué se guarda, qué se ignora, dónde se guarda y cómo se borra.
- [Rendimiento](docs/rendimiento.md): mediciones de memoria y CPU, y cómo se consiguen.
- [Solución de problemas](docs/solucion-de-problemas.md) y limitaciones conocidas.
- [Hoja de ruta](docs/hoja-de-ruta.md) y [CHANGELOG](CHANGELOG.md).

## Contribuir

Las contribuciones son bienvenidas, también la primera: si buscas por dónde empezar, mira las issues [`good first issue`](https://github.com/puniker/macos-better-copy-paste/labels/good%20first%20issue).
Antes, lee la [guía de contribución](CONTRIBUTING.md) y el [código de conducta](CODE_OF_CONDUCT.md). Para un problema de seguridad o privacidad, sigue [SECURITY.md](SECURITY.md) en lugar de abrir una issue pública.

## Licencia

[MIT](LICENSE) © 2026 Iker Sastre.

Usa [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) de Sindre Sorhus (licencia MIT) para el atajo global configurable. ¡Gracias!
