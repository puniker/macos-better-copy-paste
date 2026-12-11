## Descripción

Qué cambia y por qué. Si cierra una issue, indícalo (p. ej. `Closes #123`).

## Tipo de cambio

- [ ] Corrección de error (`fix`)
- [ ] Nueva funcionalidad (`feat`)
- [ ] Refactorización sin cambio de comportamiento (`refactor`)
- [ ] Rendimiento (`perf`)
- [ ] Documentación (`docs`)
- [ ] Tests (`test`)
- [ ] Build, CI o configuración (`build` / `ci` / `chore`)

## Cómo se ha probado

Describe las pruebas manuales o automáticas realizadas (versión de macOS, pasos, etc.).

## Checklist

- [ ] Compila con `xcodebuild` sin errores ni warnings en el código de la app.
- [ ] Los tests pasan (`xcodebuild … test`).
- [ ] Si he cambiado `project.yml`, he ejecutado `xcodegen generate` y he incluido el `.xcodeproj` regenerado (no he editado el `.pbxproj` a mano).
- [ ] No añade accesos a red, telemetría ni nuevas dependencias externas.
- [ ] No empeora el consumo de memoria o CPU en reposo.
- [ ] He actualizado la documentación si aplica.
