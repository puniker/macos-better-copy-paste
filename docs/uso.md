# Uso y ajustes

[← Volver al README](../README.md)

Cómo abrir el historial, manejar el panel, buscar y configurar Better Copy Paste.

- [Abrir el historial](#abrir-el-historial)
- [Teclas del panel](#teclas-del-panel)
- [Búsqueda](#búsqueda)
- [Menú del icono](#menú-del-icono)
- [Ajustes](#ajustes)
- [Idiomas](#idiomas)

## Abrir el historial

- Pulsa **⌥⌘V** (o el atajo que hayas configurado) en cualquier app: el panel aparece junto al cursor, con lo más reciente arriba.
- O haz **clic en el icono** de la barra de menús: el panel aparece bajo el icono.

Al elegir un elemento se copia al portapapeles y, si has dado el [permiso de Accesibilidad](instalacion.md#conceder-el-permiso-de-accesibilidad-recomendado), se pega directamente en la app en la que estabas, con cualquier distribución de teclado. Si copias algo que ya está en el historial, sube arriba en lugar de duplicarse.

> **Conflicto con Finder:** en Finder, ⌥⌘V es **Mover aquí** (mover, en vez de copiar, lo copiado con ⌘C). Mientras Better Copy Paste esté abierta, su atajo tiene prioridad. Si usas esa función de Finder, cambia el atajo en **Ajustes > General > Mostrar historial**.

## Teclas del panel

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

Los elementos anclados se muestran arriba y no se borran al alcanzar el límite ni al borrar el historial.

## Búsqueda

- Los términos de 3 o más caracteres encuentran también texto **en mitad de una palabra** ("Script" encuentra "TypeScript"). Los de 1 o 2 caracteres buscan por inicio de palabra.
- Funciona con **chino, japonés, coreano y tailandés**, que se escriben sin espacios.
- **No distingue mayúsculas** y, al buscar por palabra, **tampoco acentos** ("cafe" encuentra "Café").
- Si escribes varias palabras, deben aparecer todas.
- Solo busca en el texto: **las imágenes no aparecen en los resultados**.

## Menú del icono

El icono de la barra de menús es opcional. Un clic abre el panel bajo el icono. Clic derecho (o Control-clic) muestra el menú de la app:

- **Ajustes…** (Settings…, ⌘,): abre la ventana de ajustes.
- **Borrar historial…** (Clear History…): borra todo salvo los anclados, tras pedir confirmación.
- **Salir de Better Copy Paste** (Quit Better Copy Paste, ⌘Q).

**Volver a abrir la app** desde Aplicaciones, Launchpad o Spotlight mientras está en marcha siempre abre los ajustes, esté o no visible el icono.

## Ajustes

La ventana **Ajustes de Better Copy Paste** (Better Copy Paste Settings) tiene estas secciones.

### General

- **Mostrar historial** (Show history): grabador del atajo global que abre el panel. Por defecto ⌥⌘V.
- **Mostrar el icono en la barra de menús** (Show menu bar icon). Si lo ocultas, vuelve a abrir la app desde Aplicaciones o Spotlight para llegar a los ajustes.
- **Abrir al iniciar sesión** (Launch at login). Ver [Abrir al iniciar sesión](instalacion.md#abrir-al-iniciar-sesión-opcional).

### Historial (History)

- **Conservar el historial al reiniciar** (Keep history after restart), activado por defecto. Si lo desactivas, **cada vez que arranca la app se borra todo el historial, anclados incluidos**, junto con sus imágenes. Desactivarlo no borra nada en ese momento.
- **Máximo de elementos** (Maximum entries): de 10 a 5000, 200 por defecto. Al superarlo se borran los más antiguos; los anclados no cuentan y nunca se borran. Si bajas el límite no se borra nada en el momento: se aplica en la siguiente copia y al arrancar la app.
- **Tamaño máximo de imagen** (Maximum image size): de 1 a 100 MB, 10 MB por defecto. Las imágenes más grandes no se guardan.
- **Borrar historial…** (Clear History…): igual que en el [menú del icono](#menú-del-icono).

### Pegado (Pasting)

- Estado del permiso de Accesibilidad y, si falta, el botón **Conceder acceso…** (Grant Access…). Ver [Conceder el permiso de Accesibilidad](instalacion.md#conceder-el-permiso-de-accesibilidad-recomendado).

### Apps excluidas (Excluded Apps)

- Apps cuyas copias no se guardan nunca. El botón **+** permite **Elegir app…** (Choose App…) desde `/Applications` o **Añadir app abierta** (Add Running App). El botón **−** quita las seleccionadas, y **Restaurar valores por omisión** (Restore Defaults) vuelve a la lista inicial. Cómo funcionan y lista por defecto: [Privacidad > Apps excluidas](privacidad.md#apps-excluidas).

Al pie aparecen la versión de la app y el enlace **Código fuente** (Source code).

## Idiomas

La app está en inglés y español, y usa el idioma del sistema.
