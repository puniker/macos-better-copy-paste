# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Better Copy Paste: app nativa de barra de menús para macOS (Swift 5 language mode, AppKit + SwiftUI, macOS 13+) que guarda el historial del portapapeles. Open source (MIT), repo `puniker/macos-better-copy-paste`. La documentación del proyecto está en español; el código y sus comentarios, en inglés.

## Comandos

El proyecto se genera con **XcodeGen 2.49.0** (la versión está fijada en la CI). `project.yml` es la fuente de verdad: tras cambiarlo, o tras añadir o quitar ficheros, ejecuta `xcodegen generate` y versiona el `.xcodeproj` resultante. Nunca edites el `.pbxproj` a mano: la CI regenera el proyecto y falla si difiere del versionado.

```bash
xcodegen generate

# Build (Debug)
xcodebuild -project BetterCopyPaste.xcodeproj -scheme BetterCopyPaste -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath build clean build

# Todos los tests (unit tests alojados en la app)
xcodebuild -project BetterCopyPaste.xcodeproj -scheme BetterCopyPaste -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath build test

# Un solo test o una sola clase
xcodebuild ... test -only-testing:BetterCopyPasteTests/ClipStoreTests/testDuplicateTextBumpsExistingEntry
xcodebuild ... test -only-testing:BetterCopyPasteTests/SearchTests

# DMG universal firmado ad-hoc en dist/better-copy-paste-<versión>.dmg (+ .sha256)
./scripts/make-dmg.sh
```

- El criterio de aceptación es **0 errores y 0 warnings en el código de la app**. Hay warnings de las herramientas de Xcode que no vienen de nuestro código y se ignoran: `appintentsmetadataprocessor … Metadata extraction skipped` y, de forma intermitente en test, `Failed to parse executable` de los frameworks de XCTest.
- La app compilada se llama `Better Copy Paste.app`, con espacios: pon comillas en las rutas. El target, el scheme y el módulo Swift se llaman `BetterCopyPaste`.
- Release es universal (arm64 + x86_64) solo si se compila con `-destination 'generic/platform=macOS'`. Con `platform=macOS`, xcodebuild compila solo la arquitectura del Mac en el que se ejecuta. `make-dmg.sh` ya lo hace bien y falla si falta alguna arquitectura.
- **Publicar una versión:** subir `MARKETING_VERSION` y `CURRENT_PROJECT_VERSION` en `project.yml`, añadir una sección `## [X.Y.Z] - fecha` al `CHANGELOG.md`, ejecutar `xcodegen generate`, hacer commit y subir la tag `X.Y.Z` (sin `v`). `.github/workflows/release.yml` comprueba que la tag coincide con el Info.plist, genera el DMG y publica la Release con las notas de esa sección del CHANGELOG.

## Restricciones del proyecto

- **Debe compilar con Xcode 16.x** (la CI usa macos-15 con el Xcode 16 más reciente) además de con Xcode 26 en local. KeyboardShortcuts está fijado en 2.4.0 porque la 3.x requiere swift-tools 6.2 (Xcode 26). Las APIs posteriores a macOS 13 van con `#available`.
- **Una sola dependencia externa** (KeyboardShortcuts, para el atajo global). SQLite se usa directamente con `libsqlite3` del sistema, sin GRDB. **Sin red ni telemetría**: no uses URLSession ni Network. El único enlace externo es el de "Source code" en Ajustes, y solo se abre con `NSWorkspace.open` cuando el usuario hace clic.
- **El bundle id `com.puniker.bettercopypaste` no se cambia.** De él dependen la carpeta de datos (`~/Library/Application Support/com.puniker.bettercopypaste/`), UserDefaults y el permiso de Accesibilidad.
- **Textos de UI:** usa siempre `String(localized:)` o literales de SwiftUI, en inglés como idioma base. Cada clave del String Catalog `BetterCopyPaste/Resources/Localizable.xcstrings` tiene que tener traducción al español; lo comprueba `LocalizationTests.testCatalogHasCompleteSpanishTranslations`.
- **Firma ad-hoc con Hardened Runtime y sin sandbox.** Debug usa `BetterCopyPaste-Debug.entitlements` (con `disable-library-validation`) para que el bundle de tests cargue. El de Release está vacío y no lleva `get-task-allow`. Como la firma es ad-hoc, cada build nueva invalida el permiso de Accesibilidad. Se recupera con `tccutil reset Accessibility com.puniker.bettercopypaste` y concediéndolo otra vez.
- **Rendimiento:** el objetivo es menos de 50 MB de RAM y alrededor de 0 % de CPU en reposo. Las imágenes van siempre a disco, nunca como blobs en RAM ni en SQLite; en memoria solo están las filas visibles, paginadas desde SQLite. El panel se crea una vez y se oculta o muestra.

## Arquitectura

`App/AppDelegate.swift` crea y conecta todos los componentes en `startHistory`; ese es el punto de partida para entender cómo se relacionan. Cuando la app hace de host de los tests (`isHostingTests`), `AppDelegate` sale enseguida: no abre la base de datos real, no lee el portapapeles y no crea la barra de menús.

**Captura** (`Monitor/`):
1. `PasteboardMonitor` (`@MainActor`) consulta `NSPasteboard.changeCount` con un `Timer` cada 0,5 s (tolerancia 0,1 s).
   - Antes de leer el contenido llama a `shouldCapture`, que conecta con `PrivacyFilter`. Este solo mira los *tipos* (ConcealedType, TransientType y otros marcadores) y las apps excluidas.
   - Comprueba todas las apps que han pasado al frente desde el sondeo anterior (`didActivateApplicationNotification`), así que copiar y hacer ⌘Tab no se salta la exclusión.
   - `ignoreChangeCount` evita que se vuelva a capturar lo que escribe la propia app.
2. `CapturePipeline` tiene un único consumidor en segundo plano, de modo que las capturas se guardan en orden.
   - Lee el contenido fuera del hilo principal a través de `PasteboardReader`, que aplica la regla texto o imagen y los límites de `CaptureLimits` (texto de más de 5 MB se descarta).
   - Después vuelve a comprobar `changeCount` y descarta la lectura si el portapapeles ha cambiado mientras leía.

**Almacenamiento** (`Storage/`):
- **`ClipStore`:**
  - Todo el acceso a SQLite pasa por su `DispatchQueue` serie, con una API `async throws`. Tras cada cambio publica `ClipStore.didChangeNotification` en el hilo principal.
  - La deduplicación usa un hash del contenido: si el elemento ya existe, se actualiza `updated_at` (lo sube arriba) en vez de insertar otro.
  - `historyLimit` cuenta solo los elementos no anclados. El recorte se aplica al capturar y al arrancar, nunca al cambiar el ajuste.
- **`Schema`:**
  - Migraciones incrementales con `PRAGMA user_version` en `Schema.migrations`. Solo se añaden migraciones nuevas, nunca se modifican las existentes.
  - Dos índices FTS5 de contenido externo, mantenidos con triggers: `clips_fts` (`unicode61 remove_diacritics 2`, búsqueda por prefijo sin acentos) y `clips_trigram` (subcadenas y CJK). Si falta `clips_trigram`, se repara al abrir la base de datos.
  - En la búsqueda, cada término combina prefijo y trigram, o recurre a `LIKE` si hace falta.
- **Borrado seguro:**
  - `secure_delete` está activado. Tras cada borrado se vacía el WAL con `wal_checkpoint(TRUNCATE)`.
  - La compactación de los índices FTS (`merge`) se hace con un retraso de 3 s desde el último borrado (`scheduleMaintenance`) y se fuerza al cerrar la app (`flushPendingMaintenance`).
- **Ficheros de imagen:**
  - Cada borrado de filas llama a `onFilesRemoved` en la cola de la base de datos; tiene que ser barato, porque solo encola el borrado en `ImageStore`.
  - `ImageStore` guarda los originales en `images/<sha256>.<ext>` y las miniaturas en `thumbs/`, generadas con ImageIO sin decodificar la imagen completa.
  - Al arrancar, un barrido borra en segundo plano los ficheros huérfanos.

**Pegado** (`Services/`, `UI/`):
- `PanelController` gestiona un único `NSPanel` sin borde y no activante, que puede recibir el teclado (`canBecomeKey`).
  - Las teclas pasan por `PanelKeyHandling`, una función pura y testeable que respeta la composición de los métodos de entrada (IME).
  - `HistoryViewModel` pagina las filas y solo recarga cuando el panel está visible.
- `PasteService` escribe en el portapapeles, avisa al monitor con `ignoreChangeCount` y sube el elemento arriba con `touch`.
  - Si `AXIsProcessTrusted()`, simula ⌘V con `CGEvent`. `KeyboardLayout` busca la tecla de "v" en la distribución activa.
  - Sin el permiso de Accesibilidad solo copia.
- `HotkeyService` (KeyboardShortcuts, `.togglePanel`, ⌥⌘V por defecto) y `StatusItemController` abren el mismo panel. Volver a abrir la app (`applicationShouldHandleReopen`) muestra siempre los ajustes.
- `Preferences` envuelve UserDefaults. Las exclusiones se leen en cada copia y el límite de tamaño de imagen se aplica en caliente al reader.

**Tests** (`BetterCopyPasteTests/`): `TestSupport.swift` aporta `TemporaryStore` (una base de datos temporal), `TestClock` y `Recorder`. Los tests de portapapeles usan un `NSPasteboard` privado, nunca el general.

## Documentación

- `README.md` es corto a propósito: el detalle va en `docs/` (instalación, uso, privacidad, rendimiento, solución de problemas, hoja de ruta). `docs/SPEC.md` es la especificación original.
- No cambies el título `### Gatekeeper: la app no está notarizada` del README: `release.yml` enlaza a ese anchor.
- La app no está notarizada (no hay cuenta de Apple Developer). La instalación documentada incluye `xattr -dr com.apple.quarantine "/Applications/Better Copy Paste.app"`.
- Commits en Conventional Commits, en español (ver `CONTRIBUTING.md`).
