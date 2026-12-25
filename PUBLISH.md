# Publicar este fork en GitHub público — instrucciones para Muse

Objetivo: crear un repositorio **público propio** con este fork de FooTube y subirlo, sin filtrar firmas locales, tokens ni datos personales.

## Estado actual (importante)

- Rama de trabajo: `fork-newpipe-tvos` (partida de `main`, que es el upstream).
- **`origin` apunta al upstream**: `https://github.com/framegrabber/FooTube.git`. **No hagas `git push` sin cambiar antes `origin`**, o el push irá al proyecto ajeno (y fallará o creará un fork no deseado).
- `Config/Signing.local.xcconfig` está en `.gitignore`: **no se sube**. Contiene el Team ID y el prefijo de bundle local.
- Archivos del fork listos para publicar:
  - `README.md` (cabecera de fork + sección de backup NewPipe), `FORK.md` (guía en español), `PUBLISH.md` (esta guía)
  - `App/Localizable.xcstrings`, `App/SubscriptionsModel.swift`, `App/tvOS/SettingsView.swift`, `App/tvOS/RootView.swift`, `App/iOS/SettingsView.swift`
  - `Packages/FooTubeCore/Sources/FooTubeCore/SubscriptionBackup.swift`, `SubscriptionBackupServer.swift`, `SubscriptionStore.swift`
  - `Packages/FooTubeCore/Tests/FooTubeCoreTests/SubscriptionBackupTests.swift`, `SubscriptionBackupServerTests.swift`
- Licencia: **MIT original de Felix Rothballer** (`LICENSE`), conservada sin cambios; `README.md` y `FORK.md` acreditan el upstream. No añadir una licencia distinta ni borrar el aviso de copyright.

## Comprobaciones antes del push

```sh
cd <ruta-local>\FooTube
git status --short
git remote -v
git check-ignore -v Config/Signing.local.xcconfig
git ls-files | Select-String "Signing.local|sync.env|\.ipa|\.mobileprovision|\.dev.vars"
```

- `git check-ignore` debe devolver la línea de `.gitignore` (archivo ignorado).
- `git ls-files | Select-String …` debe **no devolver nada**.
- En un Mac con Xcode 26, ejecutar `scripts/check.sh task` y comprobar que termina con código `0` (floor-guard, swiftformat, gitleaks, build/tests de FooTubeCore, build tvOS e iOS, osv-scanner). Si `swiftformat` marca algo, ejecutar `swiftformat .` y volver a comprobar.
- Ningún token, cookie, Team ID personal ni contraseña en los archivos nuevos (`FORK.md` usa marcadores `ABCDE12345` y `com.yourname`).

## Metadatos sugeridos para GitHub

| Campo | Valor |
|---|---|
| Nombre del repo | `footube-newpipe-tvos` |
| Descripción | `Ad-free YouTube client for Apple TV / tvOS with NewPipe-style subscriptions.json import/export. Fork of framegrabber/FooTube (MIT), built with SwiftUI and sideloaded from a Mac.` |
| Topics | `tvos`, `appletv`, `youtube`, `newpipe`, `ad-free`, `swiftui`, `sideload`, `swift` |
| Licencia | MIT (la del repositorio, sin modificar) |
| Rama por defecto | `main` |
| Sitio web | *(opcional)* |

## Comandos de publicación

Opción A — crear el repo directamente con GitHub CLI (recomendado):

```sh
gh auth login
cd <ruta-local>\FooTube
git add -A
git -c user.name="<TU-NOMBRE>" -c user.email="<TU-EMAIL>" commit -m "Add NewPipe-compatible subscription import/export for tvOS and iOS"
git branch -M main
gh repo create footube-newpipe-tvos --public --source=. --remote=origin --push
```

Opción B — si ya creaste el repo vacío en la web de GitHub:

```sh
cd <ruta-local>\FooTube
git add -A
git -c user.name="<TU-NOMBRE>" -c user.email="<TU-EMAIL>" commit -m "Add NewPipe-compatible subscription import/export for tvOS and iOS"
git branch -M main
git remote set-url origin https://github.com/<TU-USUARIO>/footube-newpipe-tvos.git
git push -u origin main
```

No usar `git push --force`. No pegar tokens ni PAT en el chat ni en archivos del repo; si se usa `gh auth login`, hacerlo desde la terminal del usuario.

## Prompt listo para pasarle a Muse

> En `<ruta-local>\FooTube` tengo un fork local de FooTube con importación/exportación de suscripciones en formato NewPipe. Lee `PUBLISH.md`, `README.md` y `FORK.md`. Verifica que `Config/Signing.local.xcconfig` esté ignorado y que no haya secretos ni tokens en los archivos que se van a subir, confirma que `origin` **no** es `framegrabber/FooTube` antes de hacer push, haz commit de los cambios con un mensaje descriptivo, renombra la rama a `main` y crea un repositorio público `footube-newpipe-tvos` con los metadatos de `PUBLISH.md`, o haz push al repo vacío que yo indique. No modifiques `LICENSE` ni subas archivos de firma. Al terminar, dime la URL del repo y el resultado de las comprobaciones.

Nota de privacidad: Muse Code tiene el modo *Contributor* activado por defecto (entrena modelos de Meta con las conversaciones). Aquí el código será público de todos modos, pero desactívalo con `/settings` si no quieres compartir el historial de la sesión ni credenciales de GitHub.
