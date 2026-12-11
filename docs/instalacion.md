# Instalación

[← Volver al README](../README.md)

Cómo descargar, verificar, abrir y configurar Better Copy Paste por primera vez, y cómo actualizarla o desinstalarla.

- [Requisitos](#requisitos)
- [Descargar e instalar](#descargar-e-instalar)
- [Gatekeeper: primera apertura](#gatekeeper-primera-apertura)
- [Primer arranque](#primer-arranque)
- [Actualizar](#actualizar)
- [Desinstalar](#desinstalar)
- [Usar una versión compilada por ti](#usar-una-versión-compilada-por-ti)
- [Homebrew](#homebrew)

## Requisitos

- **Para usarla:** macOS 13 (Ventura) o posterior, en Mac con Apple silicon o Intel.
- **Para compilarla:** Xcode 16.3 o posterior y [XcodeGen](https://github.com/yonaskolb/XcodeGen). Ver [Compilar desde el código](../README.md#compilar-desde-el-código).

## Descargar e instalar

1. Descarga `better-copy-paste-0.1.0.dmg` (o la versión más reciente) desde [Releases](https://github.com/puniker/macos-better-copy-paste/releases/latest).
2. **(Opcional) Verifica la descarga.** Descarga también el fichero `.sha256` de la misma versión, déjalo en la misma carpeta que el `.dmg` y ejecuta:

   ```bash
   cd ~/Downloads
   shasum -a 256 -c better-copy-paste-0.1.0.dmg.sha256
   ```

   Debe responder `better-copy-paste-0.1.0.dmg: OK`.
3. Abre el `.dmg` y arrastra `Better Copy Paste.app` a **Aplicaciones**. Instálala ahí: la opción de abrir la app al iniciar sesión puede fallar si está en otra carpeta.
4. Abre la app desde Aplicaciones. La primera vez macOS la bloqueará; sigue el apartado siguiente.

## Gatekeeper: primera apertura

La app no está firmada con un certificado Developer ID de Apple ni notarizada, así que macOS bloquea la primera apertura con un aviso del tipo "no se puede abrir porque Apple no puede comprobar si contiene software malicioso". Para abrirla igualmente:

- **macOS 13 y 14:** en Finder, clic derecho (o Control-clic) sobre la app en Aplicaciones > **Abrir**, y confirma en el diálogo.
- **macOS 15 (Sequoia) o posterior:** el clic derecho > Abrir ya no permite saltarse el bloqueo. Intenta abrir la app una vez, cierra el aviso y ve a **Ajustes del Sistema > Privacidad y seguridad**. Al final de la sección **Seguridad** aparecerá un mensaje sobre Better Copy Paste con el botón **Abrir igualmente**. Púlsalo, confirma con tu contraseña o Touch ID y vuelve a abrir la app.
- **Alternativa desde Terminal** (cualquier versión): quita el atributo de cuarentena que macOS añade a lo descargado:

  ```bash
  xattr -dr com.apple.quarantine "/Applications/Better Copy Paste.app"
  ```

Hace falta la primera vez y tras instalar cada versión nueva.

### Sobre el riesgo, con honestidad

Gatekeeper y la notarización existen para que Apple compruebe que una app viene de un desarrollador identificado y no contiene malware conocido. Al saltarte ese bloqueo confías directamente en quien ha publicado el `.dmg`, sin esa verificación. Esta app, además, lee todo lo que copias. Hazlo solo si te fías del origen: descárgala únicamente desde la página de Releases de este repositorio, [verifica el `.sha256`](#descargar-e-instalar) y, si prefieres no depender de un binario ajeno, revisa el código y [compílala tú mismo](../README.md#compilar-desde-el-código).

## Primer arranque

La app no tiene ventana principal ni icono en el Dock: vive en la barra de menús. Al abrirla verás su icono arriba a la derecha y ya está guardando lo que copias. Pulsa **⌥⌘V** para ver el historial (ver la [guía de uso](uso.md)).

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

## Actualizar

1. Sal de la app: clic derecho en el icono > **Salir de Better Copy Paste**.
2. Descarga el nuevo `.dmg` de [Releases](https://github.com/puniker/macos-better-copy-paste/releases/latest) y arrastra la app a Aplicaciones, reemplazando la anterior. El historial y los ajustes se conservan.
3. Ábrela (repite el paso de [Gatekeeper](#gatekeeper-primera-apertura) si hace falta) y **vuelve a conceder el permiso de Accesibilidad** (quitar con **−** y añadir con **+**, o `tccutil reset`; ver [Conceder el permiso de Accesibilidad](#conceder-el-permiso-de-accesibilidad-recomendado)).

> **Si tenías la versión de desarrollo anterior, llamada `better-copy-paste.app`:** al instalar `Better Copy Paste.app` no se reemplaza, porque el nombre es distinto. Sal de la antigua y bórrala de Aplicaciones (`rm -rf /Applications/better-copy-paste.app`). Las dos comparten bundle id, así que la nueva conserva el historial y los ajustes. Después vuelve a conceder el permiso de Accesibilidad a `Better Copy Paste` (quita la entrada antigua con **−** y añade la nueva con **+**, o usa `tccutil reset Accessibility com.puniker.bettercopypaste`).

## Desinstalar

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

## Usar una versión compilada por ti

Si compilas la app siguiendo [Compilar desde el código](../README.md#compilar-desde-el-código), queda en `build/Build/Products/Debug/Better Copy Paste.app`. Para el uso diario, cópiala a `/Applications`. Se firma de forma ad-hoc, así que no necesitas cuenta de desarrollador de Apple, pero tras cada recompilación tendrás que [volver a conceder el permiso de Accesibilidad](#conceder-el-permiso-de-accesibilidad-recomendado).

Los comandos completos (incluidos los tests) están en la [guía de contribución](../CONTRIBUTING.md#compilar-y-ejecutar-los-tests).

## Homebrew

Más adelante. Está previsto publicar un cask de Homebrew (ver la [hoja de ruta](hoja-de-ruta.md)).
