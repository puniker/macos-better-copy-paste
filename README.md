# Better Copy Paste

Historial de portapapeles nativo para macOS: ligero, sin conexión a internet y open source.

[![Build y tests](https://github.com/puniker/macos-better-copy-paste/actions/workflows/build.yml/badge.svg)](https://github.com/puniker/macos-better-copy-paste/actions/workflows/build.yml)
[![Última versión](https://img.shields.io/github/v/release/puniker/macos-better-copy-paste?label=versi%C3%B3n)](https://github.com/puniker/macos-better-copy-paste/releases/latest)
[![Licencia MIT](https://img.shields.io/badge/licencia-MIT-blue.svg)](LICENSE)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-lightgrey.svg)](#requisitos)

Better Copy Paste guarda lo que copias (texto e imágenes) y te deja recuperarlo con un atajo de teclado desde un panel que aparece junto al cursor.

<!-- Captura de pantalla pendiente: añadir docs/screenshot.png y descomentar la línea siguiente.
![Panel de Better Copy Paste con el historial del portapapeles](docs/screenshot.png)
-->

## Índice

- [Qué hace](#qué-hace)
- [Requisitos](#requisitos)
- [Instalación](#instalación)
- [Primer arranque](#primer-arranque)
- [Uso](#uso)
- [Ajustes](#ajustes)
- [Privacidad](#privacidad)
- [Rendimiento](#rendimiento)
- [Limitaciones conocidas](#limitaciones-conocidas)
- [Solución de problemas](#solución-de-problemas)
- [Actualizar y desinstalar](#actualizar-y-desinstalar)
- [Compilar desde el código fuente](#compilar-desde-el-código-fuente)
- [Contribuir](#contribuir)
- [Hoja de ruta](#hoja-de-ruta)
- [Licencia y agradecimientos](#licencia-y-agradecimientos)

## Qué hace

- **Captura texto e imágenes** que copias en cualquier app. Si copias algo que ya está en el historial, sube arriba en lugar de duplicarse.
- **Panel de historial con un atajo global**, por defecto **⌥⌘V** (configurable). Aparece junto al cursor, con lo más reciente arriba. Al elegir un elemento se copia al portapapeles y, si has dado el permiso de Accesibilidad, se pega directamente en la app en la que estabas, con cualquier distribución de teclado.
- **Búsqueda** por palabras y por fragmentos de palabra, también en chino, japonés, coreano y tailandés.
- **Anclar, eliminar y borrar el historial.** Los anclados se muestran arriba y no se borran al alcanzar el límite ni al borrar el historial.
- **Icono en la barra de menús** (opcional): un clic abre el panel bajo el icono; clic derecho muestra el menú de la app.
- **Privacidad:** ignora las copias marcadas como confidenciales (gestores de contraseñas) y las de apps excluidas, no se conecta a internet y borra de forma segura.
- **Bajo consumo:** unos 16–20 MB de RAM y 0 % de CPU en reposo.
- **Idiomas:** inglés y español, según el idioma del sistema.

## Requisitos

- **Para usarla:** macOS 13 (Ventura) o posterior.
- **Para compilarla:** Xcode 16.3 o posterior y [XcodeGen](https://github.com/yonaskolb/XcodeGen).

## Instalación

### Desde GitHub Releases

1. Descarga `better-copy-paste-0.1.0.dmg` (o la versión más reciente) desde [Releases](https://github.com/puniker/macos-better-copy-paste/releases/latest).
2. **(Opcional) Verifica la descarga.** Descarga también el fichero `.sha256` de la misma versión, déjalo en la misma carpeta que el `.dmg` y ejecuta:

   ```bash
   cd ~/Downloads
   shasum -a 256 -c better-copy-paste-0.1.0.dmg.sha256
   ```

   Debe responder `better-copy-paste-0.1.0.dmg: OK`.
3. Abre el `.dmg` y arrastra `Better Copy Paste.app` a **Aplicaciones**. Instálala ahí: la opción de abrir la app al iniciar sesión puede fallar si está en otra carpeta.
4. Abre la app desde Aplicaciones. La primera vez macOS la bloqueará; sigue el apartado siguiente.

### Gatekeeper: la app no está notarizada

La app no está firmada con un certificado Developer ID de Apple ni notarizada, así que macOS bloquea la primera apertura con un aviso del tipo "no se puede abrir porque Apple no puede comprobar si contiene software malicioso". Para abrirla igualmente:

- **macOS 13 y 14:** en Finder, clic derecho (o Control-clic) sobre la app en Aplicaciones > **Abrir**, y confirma en el diálogo.
- **macOS 15 (Sequoia) o posterior:** el clic derecho > Abrir ya no permite saltarse el bloqueo. Intenta abrir la app una vez, cierra el aviso y ve a **Ajustes del Sistema > Privacidad y seguridad**. Al final de la sección **Seguridad** aparecerá un mensaje sobre Better Copy Paste con el botón **Abrir igualmente**. Púlsalo, confirma con tu contraseña o Touch ID y vuelve a abrir la app.
- **Alternativa desde Terminal** (cualquier versión): quita el atributo de cuarentena que macOS añade a lo descargado:

  ```bash
  xattr -dr com.apple.quarantine "/Applications/Better Copy Paste.app"
  ```

Hace falta la primera vez y tras instalar cada versión nueva.

**Sobre el riesgo, con honestidad:** Gatekeeper y la notarización existen para que Apple compruebe que una app viene de un desarrollador identificado y no contiene malware conocido. Al saltarte ese bloqueo confías directamente en quien ha publicado el `.dmg`, sin esa verificación. Esta app, además, lee todo lo que copias. Hazlo solo si te fías del origen: descárgala únicamente desde la página de Releases de este repositorio, verifica el `.sha256` y, si prefieres no depender de un binario ajeno, revisa el código y [compílala tú mismo](#compilar-desde-el-código-fuente).

### Homebrew

Más adelante. Está previsto publicar un cask de Homebrew.

## Primer arranque

La app no tiene ventana principal ni icono en el Dock: vive en la barra de menús. Al abrirla verás su icono arriba a la derecha y ya está guardando lo que copias. Pulsa **⌥⌘V** para ver el historial.

### Conceder el permiso de Accesibilidad (recomendado)

Sin este permiso la app funciona, pero solo **copia** el elemento elegido y tienes que pegarlo tú con ⌘V. Con el permiso, lo **pega** directamente: la app simula ⌘V en la app en la que estabas (localiza la tecla de la «v» en tu distribución de teclado, sea QWERTY, Dvorak, AZERTY…). No se usa para nada más.

1. Clic derecho en el icono de la barra de menús > **Ajustes…**
2. En la sección **Pegado**, pulsa **Conceder acceso…** Se abrirá **Ajustes del Sistema > Privacidad y seguridad > Accesibilidad** (puede aparecer también un aviso del sistema).
3. Activa el interruptor de **Better Copy Paste** y confirma con tu contraseña o Touch ID. Si no aparece en la lista, añádela con **+** desde Aplicaciones.
4. Vuelve a los ajustes de la app: la sección **Pegado** debe mostrar **Acceso de Accesibilidad concedido**.

> **IMPORTANTE: tras cada actualización hay que volver a conceder el permiso.** Como la app no está firmada con Developer ID, macOS asocia el permiso a la firma concreta de cada versión. Después de actualizar (o de recompilar), el interruptor de **Privacidad y seguridad > Accesibilidad** sigue apareciendo activado, pero macOS ya no lo aplica: los ajustes de la app dirán **Acceso de Accesibilidad no concedido** y la app solo copiará. Para arreglarlo, selecciona Better Copy Paste en esa lista, quítala con **−** y vuelve a añadirla con **+**, o reinicia el permiso desde Terminal y concédelo otra vez:
>
> ```bash
> tccutil reset Accessibility com.puniker.bettercopypaste
> ```

### Abrir al iniciar sesión (opcional)

Activa **Abrir al iniciar sesión** en **Ajustes > General**. La app se registra como ítem de inicio con `SMAppService`. macOS puede pedirte que la apruebes: los ajustes lo indican y ofrecen el botón **Abrir ítems de inicio de sesión…**, que lleva a **Ajustes del Sistema > General > Ítems de inicio** (en versiones recientes, **Ítems de inicio y extensiones**). Funciona mejor con la app en `/Applications`; desde otra carpeta el registro puede fallar y los ajustes mostrarán el error.

## Uso

### Abrir el historial

- Pulsa **⌥⌘V** (o el atajo que hayas configurado) en cualquier app: el panel aparece junto al cursor.
- O haz **clic en el icono** de la barra de menús: el panel aparece bajo el icono.

> **Conflicto con Finder:** en Finder, ⌥⌘V es **Mover aquí** (mover, en vez de copiar, lo copiado con ⌘C). Mientras Better Copy Paste esté abierta, su atajo tiene prioridad. Si usas esa función de Finder, cambia el atajo en **Ajustes > General > Mostrar historial**.

### Teclas del panel

| Tecla | Acción |
|---|---|
| Escribir | Busca en el historial |
| ↑ / ↓ | Mueve la selección |
| Enter | Copia el elemento seleccionado (y lo pega si hay permiso de Accesibilidad) y cierra el panel |
| Esc | Limpia la búsqueda; si ya está vacía, cierra el panel |
| ⌘P | Ancla o desancla el elemento seleccionado |
| ⌘⌫ | Elimina el elemento seleccionado |

Con un método de entrada (japonés, chino…), Enter, las flechas y Esc actúan primero sobre la composición en curso del campo de búsqueda.

Con el ratón: clic en un elemento para elegirlo. Al pasar por encima aparecen los botones de anclar y eliminar, y el clic derecho sobre un elemento ofrece **Anclar** (Pin) / **Desanclar** (Unpin) y **Eliminar** (Delete).

### Búsqueda

- Los términos de 3 o más caracteres encuentran también texto **en mitad de una palabra** ("Script" encuentra "TypeScript"). Los de 1 o 2 caracteres buscan por inicio de palabra.
- Funciona con **chino, japonés, coreano y tailandés**, que se escriben sin espacios.
- **No distingue mayúsculas** y, al buscar por palabra, **tampoco acentos** ("cafe" encuentra "Café").
- Si escribes varias palabras, deben aparecer todas.
- Solo busca en el texto: **las imágenes no aparecen en los resultados**.

### Menú del icono

Clic derecho (o Control-clic) sobre el icono de la barra de menús:

- **Ajustes…** (Settings…, ⌘,): abre la ventana de ajustes.
- **Borrar historial…** (Clear History…): borra todo salvo los anclados, tras pedir confirmación.
- **Salir de Better Copy Paste** (Quit Better Copy Paste, ⌘Q).

**Volver a abrir la app** desde Aplicaciones, Launchpad o Spotlight mientras está en marcha siempre abre los ajustes, esté o no visible el icono.

## Ajustes

La ventana **Ajustes de Better Copy Paste** (Better Copy Paste Settings) tiene estas secciones:

**General**

- **Mostrar historial** (Show history): grabador del atajo global que abre el panel. Por defecto ⌥⌘V.
- **Mostrar el icono en la barra de menús** (Show menu bar icon). Si lo ocultas, vuelve a abrir la app desde Aplicaciones o Spotlight para llegar a los ajustes.
- **Abrir al iniciar sesión** (Launch at login). Ver [Primer arranque](#abrir-al-iniciar-sesión-opcional).

**Historial** (History)

- **Conservar el historial al reiniciar** (Keep history after restart), activado por defecto. Si lo desactivas, **cada vez que arranca la app se borra todo el historial, anclados incluidos**, junto con sus imágenes. Desactivarlo no borra nada en ese momento.
- **Máximo de elementos** (Maximum entries): de 10 a 5000, 200 por defecto. Al superarlo se borran los más antiguos; los anclados no cuentan y nunca se borran. Si bajas el límite no se borra nada en el momento: se aplica en la siguiente copia y al arrancar la app.
- **Tamaño máximo de imagen** (Maximum image size): de 1 a 100 MB, 10 MB por defecto. Las imágenes más grandes no se guardan.
- **Borrar historial…** (Clear History…): igual que en el menú del icono.

**Pegado** (Pasting)

- Estado del permiso de Accesibilidad y, si falta, el botón **Conceder acceso…** (Grant Access…). Ver [Primer arranque](#conceder-el-permiso-de-accesibilidad-recomendado).

**Apps excluidas** (Excluded Apps)

- Apps cuyas copias no se guardan nunca. El botón **+** permite **Elegir app…** (Choose App…) desde `/Applications` o **Añadir app abierta** (Add Running App). El botón **−** quita las seleccionadas, y **Restaurar valores por omisión** (Restore Defaults) vuelve a la lista inicial.

Al pie aparecen la versión de la app y el enlace **Código fuente** (Source code).

## Privacidad

- **Nada sale de tu Mac.** La app no hace ninguna conexión de red: ni telemetría, ni analítica, ni comprobación de actualizaciones. El único enlace es **Código fuente**, al pie de los ajustes, y solo se abre en tu navegador si haces clic en él.
- **Dónde se guardan los datos:** `~/Library/Application Support/com.puniker.bettercopypaste/`, con `history.sqlite` (el historial), `images/` (imágenes originales) y `thumbs/` (miniaturas). Los ajustes, en `~/Library/Preferences/com.puniker.bettercopypaste.plist`.
- **Contenido que nunca se guarda:** las copias marcadas como confidenciales, transitorias o generadas automáticamente según [nspasteboard.org](https://nspasteboard.org) (`org.nspasteboard.ConcealedType`, `org.nspasteboard.TransientType`, `org.nspasteboard.AutoGeneratedType`) y otros marcadores conocidos: `com.agilebits.onepassword` (1Password), `de.petermaurer.TransientPasteboardType`, `com.typeit4me.clipping` y `Pasteboard generator type`. El filtro solo mira los tipos declarados en el portapapeles: **nunca lee el contenido** de lo que ignora.
- **Apps excluidas:** no se guarda lo que copies mientras una app excluida está en primer plano. La copia se descarta si **cualquier** app excluida ha estado al frente desde la comprobación anterior (cada 0,5 s), así que copiar una contraseña y hacer ⌘Tab enseguida no la deja pasar. Por defecto:

  | App | Bundle id |
  |---|---|
  | 1Password 8 | `com.1password.1password` |
  | 1Password 7 | `com.agilebits.onepassword7` |
  | Acceso a Llaveros | `com.apple.keychainaccess` |
  | Contraseñas | `com.apple.Passwords` |

- **Lecturas coherentes:** si el portapapeles cambia mientras la app lo está leyendo, esa lectura se descarta, para no guardar una mezcla de dos copias ni saltarse el filtro.
- **Borrado seguro:** lo que borras no queda recuperable en los ficheros de la base de datos. SQLite trabaja con `secure_delete` (sobrescribe con ceros lo borrado), y tras cada borrado explícito (eliminar un elemento o borrar el historial) se compactan los índices de búsqueda y se vacía el registro de escritura (WAL). Los elementos que salen por el límite también se sobrescriben con ceros, y el WAL se vacía en la siguiente sincronización de SQLite. Las imágenes y miniaturas borradas se eliminan del disco.
- **Sin historial persistente:** desactiva **Conservar el historial al reiniciar** y el historial completo (anclados incluidos) se borrará cada vez que arranque la app.
- **Borrar todos los datos:** ver [Desinstalar](#desinstalar).

## Rendimiento

Objetivo del proyecto: **menos de 50 MB de RAM y ~0 % de CPU en reposo**. Mediciones hechas durante el desarrollo (macOS 26, Apple silicon):

| Situación | Memoria | CPU |
|---|---|---|
| En reposo | ~16–20 MB | 0,0 % |
| Tras capturar una imagen de 4000×4000 | pico de ~21 MB | — |
| Tras abrir la ventana de Ajustes (SwiftUI cargado) | ~36 MB | 0,0 % en reposo |

Cómo lo consigue:

- **Detección de copias por polling barato:** cada 0,5 s compara `NSPasteboard.general.changeCount` (un número) con el último visto, y solo lee el contenido cuando ha cambiado. El temporizador tiene tolerancia para que el sistema agrupe despertares.
- **Imágenes en disco**, nunca en memoria ni dentro de la base de datos. Las miniaturas se generan con ImageIO sin decodificar la imagen completa.
- **Trabajo pesado en segundo plano:** la lectura de imágenes, el hash para detectar duplicados y la escritura en disco se hacen fuera del hilo principal.
- **Paginación:** en memoria solo están los elementos visibles; el resto se carga desde SQLite según haces scroll.
- **Un único panel** que se crea una vez y se muestra u oculta.

En disco, el índice que permite buscar fragmentos de palabra ocupa unas 2,3 veces el texto indexado. Solo se nota si guardas textos muy grandes.

## Limitaciones conocidas

- **Búsqueda:** los términos de 1 o 2 caracteres solo buscan por inicio de palabra, y las imágenes no aparecen en los resultados.
- **Las copias de ficheros desde Finder no se guardan** (cualquier copia que incluya una URL de fichero se ignora en esta versión).
- **Los textos de más de 5 MB se ignoran**, igual que las imágenes por encima del tamaño máximo configurado.
- **La app de origen es una deducción:** macOS no indica qué app hizo la copia, así que se atribuye a la app en primer plano cuando se detecta. Las exclusiones se basan en las apps que han estado al frente, no en quién copió realmente.
- **Extensiones de navegador de gestores de contraseñas:** al copiar desde la extensión de 1Password en el navegador, la copia la "hace" el navegador, que no está excluido. Solo se ignorará si la extensión marca la copia como confidencial, y eso no está confirmado. Si te preocupa, excluye el navegador o revisa el historial después de copiar una contraseña.
- **Copias con texto e imagen a la vez:** se guarda solo una de las dos. Se guarda la imagen si el primer tipo que ofrece la app de origen (su formato preferido) es de imagen; si no, el texto. Por eso "Copiar imagen" en un navegador guarda la imagen y copiar una selección guarda el texto. Si el texto está en blanco, se guarda la imagen. Formatos admitidos, por orden de preferencia: JPEG, HEIC, PNG y TIFF.

## Solución de problemas

**Elijo un elemento pero no se pega (solo se copia).**
Falta el permiso de Accesibilidad o macOS ya no lo reconoce. Abre **Ajustes… > Pegado**: si dice **Acceso de Accesibilidad no concedido**, concédelo como se explica en [Primer arranque](#conceder-el-permiso-de-accesibilidad-recomendado).

**En Ajustes del Sistema el permiso aparece activado, pero la app dice que no lo tiene.**
Pasa tras actualizar o recompilar la app: macOS conserva el interruptor pero lo asocia a la versión anterior. Quita Better Copy Paste de **Privacidad y seguridad > Accesibilidad** con **−** y vuelve a añadirla con **+**, o ejecuta `tccutil reset Accessibility com.puniker.bettercopypaste` y concédelo de nuevo.

**El atajo no abre el panel.**
Probablemente otra app (otro gestor de portapapeles, una utilidad de ventanas…) usa la misma combinación. Cambia el atajo en **Ajustes > General > Mostrar historial**.

**No veo el icono en la barra de menús.**
Puede estar oculto en los ajustes o tapado por otros iconos (en portátiles con notch, los iconos que no caben no se muestran). Abre Better Copy Paste otra vez desde Aplicaciones o Spotlight: se abrirán los ajustes, donde puedes activar **Mostrar el icono en la barra de menús**.

**"Abrir al iniciar sesión" da error o no se queda activado.**
Mueve la app a `/Applications` y vuelve a activarlo. Si macOS pide aprobación, usa **Abrir ítems de inicio de sesión…**

**Algo que copié no aparece en el historial.**
Puede venir de una app excluida, llevar un marcador de confidencial, ser una copia de ficheros desde Finder o superar los límites de tamaño. Ver [Privacidad](#privacidad) y [Limitaciones conocidas](#limitaciones-conocidas).

## Actualizar y desinstalar

### Actualizar

1. Sal de la app: clic derecho en el icono > **Salir de Better Copy Paste**.
2. Descarga el nuevo `.dmg` de [Releases](https://github.com/puniker/macos-better-copy-paste/releases/latest) y arrastra la app a Aplicaciones, reemplazando la anterior. El historial y los ajustes se conservan.
3. Ábrela (repite el paso de [Gatekeeper](#gatekeeper-la-app-no-está-notarizada) si hace falta) y **vuelve a conceder el permiso de Accesibilidad** (quitar con **−** y añadir con **+**, o `tccutil reset`).

> **Si tenías la versión de desarrollo anterior, llamada `better-copy-paste.app`:** al instalar `Better Copy Paste.app` no se reemplaza, porque el nombre es distinto. Sal de la antigua y bórrala de Aplicaciones (`rm -rf /Applications/better-copy-paste.app`). Las dos comparten bundle id, así que la nueva conserva el historial y los ajustes. Después vuelve a conceder el permiso de Accesibilidad a `Better Copy Paste` (quita la entrada antigua con **−** y añade la nueva con **+**, o usa `tccutil reset Accessibility com.puniker.bettercopypaste`).

### Desinstalar

1. Sal de la app: clic derecho en el icono > **Salir de Better Copy Paste**. Si tenías activado **Abrir al iniciar sesión**, desactívalo antes en los ajustes.
2. Borra la app y sus datos:

   ```bash
   rm -rf "/Applications/Better Copy Paste.app"
   rm -rf ~/Library/Application\ Support/com.puniker.bettercopypaste
   defaults delete com.puniker.bettercopypaste   # borra ~/Library/Preferences/com.puniker.bettercopypaste.plist
   tccutil reset Accessibility com.puniker.bettercopypaste
   ```

   `defaults delete` es preferible a borrar el `.plist` a mano, porque macOS mantiene las preferencias en caché.

Si solo quieres vaciar el historial sin desinstalar, usa **Borrar historial…** (conserva los anclados; desáncalos antes si quieres borrarlos también).

## Compilar desde el código fuente

Necesitas Xcode 16.3 o posterior y XcodeGen. El `.xcodeproj` se genera a partir de `project.yml`.

```bash
brew install xcodegen
git clone https://github.com/puniker/macos-better-copy-paste.git
cd macos-better-copy-paste
xcodegen generate

# Compilar
xcodebuild -project BetterCopyPaste.xcodeproj -scheme BetterCopyPaste -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath build clean build

# Ejecutar los tests
xcodebuild -project BetterCopyPaste.xcodeproj -scheme BetterCopyPaste -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath build test
```

También puedes abrir `BetterCopyPaste.xcodeproj` en Xcode, elegir el scheme `BetterCopyPaste` y pulsar Run (⌘R).

La app compilada queda en `build/Build/Products/Debug/Better Copy Paste.app`. Para el uso diario, cópiala a `/Applications`. Se firma de forma ad-hoc, así que no necesitas cuenta de desarrollador de Apple, pero tras cada recompilación tendrás que [volver a conceder el permiso de Accesibilidad](#conceder-el-permiso-de-accesibilidad-recomendado).

## Contribuir

Las contribuciones son bienvenidas, también la primera. Si buscas por dónde empezar, mira las issues con la etiqueta [`good first issue`](https://github.com/puniker/macos-better-copy-paste/labels/good%20first%20issue).

1. Haz un fork del repositorio y clónalo:

   ```bash
   git clone https://github.com/<tu-usuario>/macos-better-copy-paste.git
   cd macos-better-copy-paste
   ```

2. Prepara el proyecto: `brew install xcodegen` y `xcodegen generate`.
3. Crea una rama con un prefijo que indique el tipo de cambio, por ejemplo `fix/duplicados-al-pegar` o `feat/buscar-por-app`.
4. Haz el cambio y comprueba que compila sin warnings y que los tests pasan (comandos en [Compilar desde el código fuente](#compilar-desde-el-código-fuente)).
5. Escribe los commits con [Conventional Commits](https://www.conventionalcommits.org/es/v1.0.0/), por ejemplo `fix(monitor): ignora la copia hecha por la propia app`.
6. Abre un pull request contra `main` y rellena la plantilla. La CI debe pasar antes de fusionarlo.

Antes de empezar, lee la [guía de contribución](CONTRIBUTING.md) (principios del proyecto: sin red, sin telemetría, una sola dependencia, bajo consumo) y el [código de conducta](CODE_OF_CONDUCT.md). Para un problema de seguridad o privacidad, sigue [SECURITY.md](SECURITY.md) en lugar de abrir una issue pública.

## Hoja de ruta

Ideas para próximas versiones, sin fechas ni compromiso:

- Cask de Homebrew.
- Firma con Developer ID y notarización, para evitar el aviso de Gatekeeper y la pérdida del permiso de Accesibilidad al actualizar.
- Aviso en el propio panel cuando falta el permiso de Accesibilidad.
- Soporte de archivos copiados en Finder.

Los cambios de cada versión están en el [CHANGELOG](CHANGELOG.md).

## Licencia y agradecimientos

Better Copy Paste se distribuye bajo la [licencia MIT](LICENSE). © 2026 Iker Sastre.

Usa [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) de Sindre Sorhus (licencia MIT) para el atajo global configurable.
