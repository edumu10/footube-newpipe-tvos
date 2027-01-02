# Actualizar el extractor

Cada pieza está fijada a una versión. Nada se actualiza solo.

| Pieza | Dónde se fija |
| --- | --- |
| [edumu10/YouTubeKit](https://github.com/edumu10/YouTubeKit), nuestra copia | `revision:` en `Packages/FooTubeCore/Package.swift` |
| [alexeichhorn/YouTubeKit](https://github.com/alexeichhorn/YouTubeKit), el original | La base de la rama que usa la copia |
| [yt-dlp/ejs](https://github.com/yt-dlp/ejs), que descifra los enlaces | `Sources/YouTubeKit/Resources` en la copia; versión anotada en `scripts/extractor-al-dia.sh` |
| Versiones de cliente de YouTube | `Sources/YouTubeKit/InnerTube.swift` en la copia |
| [b5i/YouTubeKit](https://github.com/b5i/YouTubeKit), para búsqueda y canales | `Packages/InnerTubeKit`; cómo actualizarlo, en su `VENDORED.md` |

Cada lunes, `.github/workflows/extractor-al-dia.yml` abre una incidencia si hay novedades y la cierra cuando no las hay. También se puede ver con `scripts/extractor-al-dia.sh --ver`.

## Versiones de cliente

El extractor se presenta ante YouTube como seis clientes (`CLIENTES` en el script). Sus versiones están escritas a mano, y el aviso las compara con las de yt-dlp, que las mantiene al día. Que sean distintas no significa que algo falle.

- Cámbialas en la copia, todas juntas, solo cuando yt-dlp ya las use. La más nueva no siempre es mejor: yt-dlp mantiene algunas antiguas porque las siguientes solo dan formatos que no sirven.
- Las que más importan son `visionOS`, que da el HLS, e `iosProducer`, que lo da cuando visionOS falla. Compruébalas en la tele; un vídeo infantil usa la segunda.
- El catálogo (`Packages/InnerTubeKit`) repite la suya en cada petición. No la cambies suelta: se actualiza con una versión nueva de b5i/YouTubeKit. Si fallan la búsqueda o los canales pero no los vídeos, mira ahí.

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
