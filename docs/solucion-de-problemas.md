# Solución de problemas

[← Volver al README](../README.md)

Problemas habituales y limitaciones conocidas de Better Copy Paste. Si tu problema no aparece aquí, abre una [issue](https://github.com/puniker/macos-better-copy-paste/issues/new/choose).

- [Problemas habituales](#problemas-habituales)
- [Limitaciones conocidas](#limitaciones-conocidas)

## Problemas habituales

### Elijo un elemento pero no se pega (solo se copia)

Falta el permiso de Accesibilidad o macOS ya no lo reconoce. Abre **Ajustes… > Pegado**: si dice **Acceso de Accesibilidad no concedido**, concédelo como se explica en [Conceder el permiso de Accesibilidad](instalacion.md#conceder-el-permiso-de-accesibilidad-recomendado).

### En Ajustes del Sistema el permiso aparece activado, pero la app dice que no lo tiene

Pasa tras actualizar o recompilar la app: macOS conserva el interruptor pero lo asocia a la versión anterior. Quita Better Copy Paste de **Privacidad y seguridad > Accesibilidad** con **−** y vuelve a añadirla con **+**, o ejecuta `tccutil reset Accessibility com.puniker.bettercopypaste` y concédelo de nuevo.

### El atajo no abre el panel

Probablemente otra app (otro gestor de portapapeles, una utilidad de ventanas…) usa la misma combinación. Cambia el atajo en **Ajustes > General > Mostrar historial**. En Finder, ⌥⌘V es además **Mover aquí**: ver [Conflicto con Finder](uso.md#abrir-el-historial).

### No veo el icono en la barra de menús

Puede estar oculto en los ajustes o tapado por otros iconos (en portátiles con notch, los iconos que no caben no se muestran). Abre Better Copy Paste otra vez desde Aplicaciones o Spotlight: se abrirán los ajustes, donde puedes activar **Mostrar el icono en la barra de menús**.

### "Abrir al iniciar sesión" da error o no se queda activado

Mueve la app a `/Applications` y vuelve a activarlo. Si macOS pide aprobación, usa **Abrir ítems de inicio de sesión…** Ver [Abrir al iniciar sesión](instalacion.md#abrir-al-iniciar-sesión-opcional).

### macOS no deja abrir la app

La app no está notarizada. Sigue los pasos de [Gatekeeper: primera apertura](instalacion.md#gatekeeper-primera-apertura). Hace falta también tras instalar cada versión nueva.

### Algo que copié no aparece en el historial

Puede venir de una app excluida, llevar un marcador de confidencial, ser una copia de ficheros desde Finder o superar los límites de tamaño. Ver [Privacidad](privacidad.md) y [Limitaciones conocidas](#limitaciones-conocidas).

## Limitaciones conocidas

- **Búsqueda:** los términos de 1 o 2 caracteres solo buscan por inicio de palabra, y las imágenes no aparecen en los resultados.
- **Las copias de ficheros desde Finder no se guardan** (cualquier copia que incluya una URL de fichero se ignora en esta versión).
- **Los textos de más de 5 MB se ignoran**, igual que las imágenes por encima del tamaño máximo configurado.
- **La app de origen es una deducción:** macOS no indica qué app hizo la copia, así que se atribuye a la app en primer plano cuando se detecta. Las exclusiones se basan en las apps que han estado al frente, no en quién copió realmente.
- **Extensiones de navegador de gestores de contraseñas:** al copiar desde la extensión de 1Password en el navegador, la copia la "hace" el navegador, que no está excluido. Solo se ignorará si la extensión marca la copia como confidencial, y eso no está confirmado. Si te preocupa, excluye el navegador o revisa el historial después de copiar una contraseña.
- **Copias con texto e imagen a la vez:** se guarda solo una de las dos. Se guarda la imagen si el primer tipo que ofrece la app de origen (su formato preferido) es de imagen; si no, el texto. Por eso "Copiar imagen" en un navegador guarda la imagen y copiar una selección guarda el texto. Si el texto está en blanco, se guarda la imagen. Formatos admitidos, por orden de preferencia: JPEG, HEIC, PNG y TIFF.
- **Sin notarización:** hay que pasar Gatekeeper y volver a conceder el permiso de Accesibilidad tras cada actualización. Está en la [hoja de ruta](hoja-de-ruta.md).
