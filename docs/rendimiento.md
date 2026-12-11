# Rendimiento

[← Volver al README](../README.md)

Objetivo del proyecto: **menos de 50 MB de RAM y ~0 % de CPU en reposo**.

## Mediciones

Hechas durante el desarrollo (macOS 26, Apple silicon):

| Situación | Memoria | CPU |
|---|---|---|
| En reposo | ~16–20 MB | 0,0 % |
| Tras capturar una imagen de 4000×4000 | pico de ~21 MB | — |
| Tras abrir la ventana de Ajustes (SwiftUI cargado) | ~36 MB | 0,0 % en reposo |

## Cómo lo consigue

- **Detección de copias por polling barato:** cada 0,5 s compara `NSPasteboard.general.changeCount` (un número) con el último visto, y solo lee el contenido cuando ha cambiado. El temporizador tiene tolerancia para que el sistema agrupe despertares.
- **Imágenes en disco**, nunca en memoria ni dentro de la base de datos. Las miniaturas se generan con ImageIO sin decodificar la imagen completa.
- **Trabajo pesado en segundo plano:** la lectura de imágenes, el hash para detectar duplicados y la escritura en disco se hacen fuera del hilo principal.
- **Paginación:** en memoria solo están los elementos visibles; el resto se carga desde SQLite según haces scroll.
- **Un único panel** que se crea una vez y se muestra u oculta.

## Espacio en disco

El índice que permite buscar fragmentos de palabra ocupa unas 2,3 veces el texto indexado. Solo se nota si guardas textos muy grandes.
