# Actualizar el extractor

El extractor tiene tres piezas, cada una fijada a una versión. Nada se actualiza solo.

| Pieza | Dónde se fija |
| --- | --- |
| [edumu10/YouTubeKit](https://github.com/edumu10/YouTubeKit), nuestra copia | `revision:` en `Packages/FooTubeCore/Package.swift` |
| [alexeichhorn/YouTubeKit](https://github.com/alexeichhorn/YouTubeKit), el original | La base de la rama que usa la copia |
| [yt-dlp/ejs](https://github.com/yt-dlp/ejs), que descifra los enlaces | `Sources/YouTubeKit/Resources` en la copia; versión anotada en `scripts/extractor-al-dia.sh` |

Cada lunes, `.github/workflows/extractor-al-dia.yml` abre una incidencia si hay novedades y la cierra cuando no las hay. También se puede ver con `scripts/extractor-al-dia.sh --ver`.

## Cuándo

- **Los vídeos fallan:** mira la clave en Ajustes → *Último error de reproducción*. Con `page`, `decipher` o `no-hls`, actualizar es lo primero que hay que probar. Con `network` no ayuda. Con `no-video` o `refused`, espera unas horas: puede ser un bloqueo temporal.
- **Todo va bien:** sin prisa. Conviene no acumular más de uno o dos meses.

## Pasos

1. **Lee los cambios** del original: el enlace está en la incidencia. Fíjate en `YouTube.swift`, `InnerTube.swift` (versiones de cliente) y `Extraction.swift`.
2. **Tráelos a la copia** en una rama nueva, creada desde la revisión que usa FooTube:

   ```bash
   git clone https://github.com/edumu10/YouTubeKit && cd YouTubeKit
   git remote add original https://github.com/alexeichhorn/YouTubeKit
   git fetch original main
   git checkout -b claude/actualizar-AAAAMMDD <revisión actual>
   git merge original/main
   ```

   Si hay conflictos en `YouTube.swift`, conserva el aislamiento por cliente. Si el original ya lo hace por su cuenta, quédate con su versión. `Cipher.swift` y `Parser.swift` siguen borrados mientras nadie los use.
3. **Si hay versión nueva de ejs** y el original no la trae, ejecuta `Scripts/update_resources.sh` en la copia. Descarga código que luego se ejecuta en la app: revisa el diff.
4. **Sube la rama** de la copia. No borres ni reescribas las ramas anteriores: FooTube necesita la revisión fijada para compilar, también la de versiones antiguas.
5. **Apunta FooTube a la revisión nueva** en una rama: `Package.swift`, `Package.resolved` (`swift package resolve --package-path Packages/FooTubeCore`) y, si cambia ejs, `EJS_VERSION`.
6. **Abre la PR** y espera al CI en verde. Ejecuta las pruebas sin red del extractor, entre ellas las de aislamiento.

## Comprobar con vídeos reales

La prueba diaria se puede lanzar a mano sobre la rama (Actions → *Prueba diaria con YouTube* → *Run workflow*). Es orientativa: YouTube puede bloquear las máquinas de GitHub. Compara las claves con las de `main`; `no-video` en los dos apunta a un bloqueo.

Lo que decide es la tele, después de fusionar e instalar:

- Un vídeo normal reciente, uno musical, uno de más de dos horas y un directo.
- Deben arrancar en pocos segundos y llegar a 1080p. Si tardan o se paran a menudo, sospecha del descifrado.

## Volver atrás

Revierte la PR en FooTube y fusiona la reversión con el CI en verde. Se publica una versión con número mayor y el extractor anterior, que se instala como cualquier otra. En la copia no hay que tocar nada.
