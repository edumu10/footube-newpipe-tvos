# Fork en español: cliente tipo NewPipe para Apple TV

Este fork parte de [FooTube](https://github.com/framegrabber/FooTube) (MIT), un cliente nativo de YouTube para tvOS 18+ e iOS 18+ que resuelve los streams **en el propio dispositivo** y los reproduce con `AVPlayer`: sin anuncios, sin web player, sin cuenta de Google y sin depender de instancias de Invidious ni Piped.

## Estado del fork

- Rama de trabajo: `fork-newpipe-tvos` (creada desde `main`).
- **Solo se mantiene la app de Apple TV.** El código de iPhone y iPad está congelado: sigue en el repositorio, pero aquí no se compila, prueba ni actualiza, y puede dejar de compilar.
- Cada PR que cambia la app pasa también las pruebas con mando simulado (`.github/workflows/mando.yml`). Usan YouTube de verdad y son orientativas: un fallo no impide fusionar, pero hay que mirar por qué.
- **Función añadida: importar/exportar suscripciones en formato NewPipe (`subscriptions.json`)**
  - `Packages/FooTubeCore/Sources/FooTubeCore/SubscriptionBackup.swift`: lectura/escritura del JSON, validación de IDs de canal `UC…`, deduplicación y límites (2 MB / 2000 canales nuevos; los ya guardados no cuentan).
  - `Packages/FooTubeCore/Sources/FooTubeCore/SubscriptionStore.swift`: `exportBackupJSON()` e `importBackupJSON(_:)` (fusión sin borrar canales existentes ni avatares).
  - `Packages/FooTubeCore/Sources/FooTubeCore/SubscriptionBackupServer.swift`: servidor HTTP local temporal para Apple TV (tvOS no tiene selector de archivos), con token aleatorio en la URL, puerto efímero, cierre de conexiones inactivas (15 s) y parada automática al salir de la página o tras 10 minutos.
  - `App/SubscriptionsModel.swift`, `App/tvOS/SettingsView.swift` (página con código QR vía Core Image) y `App/iOS/SettingsView.swift` (`fileImporter`/`fileExporter`).
  - Tests offline: `Tests/FooTubeCoreTests/SubscriptionBackupTests.swift` y `SubscriptionBackupServerTests.swift`.
  - Textos nuevos en `App/Localizable.xcstrings` (inglés y español).
- **Función añadida: copia de seguridad completa (solo Apple TV)**
  - `AppBackup.swift` guarda en un archivo los canales, los favoritos y su orden, los grupos, los vídeos favoritos, *Ver más tarde*, la cola, el historial, las velocidades por canal y los ajustes. Es un `subscriptions.json` de NewPipe con un objeto `footube` añadido, así que NewPipe y las versiones anteriores siguen leyendo los canales.
  - Restaurar añade lo que falta y solo sustituye los ajustes. Si una lista está llena, no quita nada: cuenta los vídeos que no caben. Un archivo dañado o de una versión más nueva no cambia nada.
  - No incluye la dirección ni el token de sincronización, ni las búsquedas recientes.
- **Función añadida: selector de subtítulos en el reproductor**
   - `Packages/FooTubeCore/Sources/FooTubeCore/HLSMasterPlaylist.swift` conserva las pistas `SUBTITLES`/`CLOSED-CAPTIONS` con `DEFAULT=NO,AUTOSELECT=NO` (apagadas por defecto).
   - `App/PlayerSession.swift` expone las pistas legibles del stream, aplica el idioma recordado al empezar cada vídeo y sincroniza el estado con el botón de subtítulos de AVKit.
   - `App/tvOS/PlayerView.swift` añade el menú *Subtítulos* a la barra de reproducción (solo se ve al mostrar los controles); `App/iOS/PlayerOverlay.swift` añade el botón y una hoja con la lista.
   - Preferencia local por dispositivo (`DevicePreference.subtitleLanguage`): elegir *Off* la borra. Si el vídeo solo tiene otra variante del idioma (`es-419` en vez de `es`), se usa esa (`SubtitlePreference.swift`).
- **Función añadida: canales favoritos**
   - Mantén pulsado un canal en *Suscripciones* (o usa el botón de su página en Apple TV) para marcarlo; los favoritos se listan primero y el filtro *Favoritos*, justo después de *Todos*, muestra solo sus vídeos.
   - El mismo menú los ordena (*Mover arriba* / *Mover abajo*; a los lados en iPhone/iPad). Los nuevos van al final.
   - El filtro *Favoritos* oculta los vídeos vistos según el ajuste general; su botón (*Mostrar vistos* / *Ocultar vistos*) lo cambia solo ahí, hasta que se vuelve a tocar el ajuste.
   - *Ajustes → Ocultar vídeos de menos de* (*No*, 1, 2 o 5 min; solo Apple TV) quita los más cortos de *Todos*, *Favoritos* y los grupos, no al elegir un canal concreto. Los directos, los estrenos y los vídeos sin duración conocida se quedan (`MinimumDuration.swift`).
   - Un punto azul marca los canales con vídeos de los últimos 7 días sin ver (`NewVideos.swift`).
   - La barra lateral de Apple TV separa *Favoritos* y *Resto de canales*; en iPhone/iPad, una línea entre los avatares.
   - En Apple TV, la primera fila de la barra lateral es *Buscar*, para llegar sin pasar por la barra de pestañas. Si tvOS deja escondida esa barra en *Suscripciones*, vuelve al mover el foco (`TabBarRestorer.swift`; causa desconocida, no aparece en el simulador). *Ajustes → Barra de pestañas recuperada* aparece si ha ocurrido y dice cuándo, qué le pasaba y qué hubo antes (`LastTabBarRecovery.swift`, solo en el dispositivo).
   - *Suscripciones* se abre con el último filtro elegido (`DevicePreference.subscriptionsFilter`, solo en este dispositivo).
   - La marca va con la suscripción (`SubscriptionStore.swift`) y se sincroniza si la sincronización está activada; el orden se guarda en cada dispositivo (`FavoriteChannels.swift`). Una versión antigua de la app puede quitar la marca del servidor al escribir (ver `SPEC-sync-client.md`). La copia de seguridad completa guarda las marcas y el orden.
- **Función añadida: vídeos favoritos (solo Apple TV)**
   - Mantén pulsado un vídeo o usa el corazón de la barra de reproducción para marcarlo; la pestaña *Vídeos favoritos* los lista, el último marcado primero. Es una lista aparte de los canales favoritos y de *Ver más tarde*.
   - Solo en el dispositivo (`FavoriteVideos.swift`), hasta 300 vídeos: con la lista llena avisa en vez de borrar los antiguos. En iPhone/iPad no aparece.
- **Función añadida: grupos de canales**
   - En el menú de mantener pulsado un canal, *Grupos* lo añade a uno o varios o crea uno nuevo; cada grupo es un filtro después de *Favoritos*. Manteniendo pulsado el grupo se cambia el nombre o se elimina, sin dar de baja sus canales. Solo en el dispositivo (`ChannelGroups.swift`).
- **Función añadida: *Seguir viendo***
   - Fila sobre las novedades de *Todos* con hasta 10 vídeos empezados, sacados del historial (`ContinueWatching.swift`). *Quitar de Seguir viendo* solo los esconde en ese dispositivo hasta que se vuelven a reproducir.
- **Función añadida: búsquedas recientes**
   - Con el campo vacío se ven las últimas 10 (`SearchHistory.swift`, solo en el dispositivo). Se guardan al enviar la búsqueda o abrir un resultado.
- **Función añadida: velocidad por canal**
   - La velocidad elegida en el menú del reproductor se recuerda para cada canal en ese dispositivo (`ChannelSpeeds.swift`); los directos van siempre a 1x.
- **Función añadida: temporizador de apagado (solo Apple TV)**
   - Menú con una luna en la barra de reproducción: *Al acabar este vídeo*, *En 30 minutos*, *En 60 minutos* o *Desactivado* (`SleepTimer.swift`). Al cumplirse pausa, guarda la posición y no sigue con la cola ni con la cuenta atrás de *A continuación*; si justo entonces se estaba pasando al siguiente vídeo, cierra el reproductor. No apaga la tele ni muestra nada sobre el vídeo.
   - Los minutos siguen contando al cambiar de vídeo. Se desactiva al cumplirse y al salir de la app; *Al acabar este vídeo*, también al cerrar el reproductor.
- **Fallos al abrir un vídeo**
   - Si un vídeo no carga, se intenta una segunda vez a los 2 segundos (`ResolveRetry.swift`). Si vuelve a fallar, en Apple TV sale un mensaje con *Reintentar*, y el detalle técnico queda en Ajustes → *Último error de reproducción*, solo en el dispositivo. Los que YouTube da por no disponibles no se reintentan.
   - El mensaje dice qué ha fallado (`ExtractionStep` en `StreamResolver.swift`), y el detalle técnico lleva la clave: `network` (sin conexión), `page` (respuesta que no se entiende), `no-video` (YouTube no envía nada, como al bloquear), `no-hls`, `decipher` (enlaces sin descifrar), `refused` (enlace rechazado, como HTTP 403) u `other`. La prueba diaria muestra las mismas claves.
   - La cola salta el vídeo que falla y avisa al empezar el siguiente; con dos fallos seguidos se para (`QueueSkips.swift`). *Reintentar* la empieza otra vez.
- **Arranque más rápido en *Suscripciones***
   - Si las novedades guardadas tienen menos de 10 minutos y son de los mismos canales, no se vuelven a pedir al abrir; *Actualizar* siempre las pide.
   - Durante la actualización se muestran los canales según llegan, de 8 en 8 (`FeedService.partialBatch`); los pendientes conservan sus vídeos anteriores.
- **Función añadida: canales solo con vídeos completos (sin Shorts)**
   - `Packages/FooTubeCore/Sources/FooTubeCore/Catalog.swift` detecta los lockups de Shorts en la pestaña *Videos* (y sus continuaciones) y marca `VideoSummary.isShort`; `isFullVideo` excluye Shorts, directos y estrenos programados.
   - `App/tvOS/ChannelView.swift` y `App/iOS/ChannelView.swift` filtran por defecto y ofrecen el interruptor *Full Videos Only* (`DevicePreference.fullVideosOnlyInChannel`).
   - Si las primeras páginas solo traen Shorts, sigue cargando hasta 5 páginas seguidas; después ofrece *Cargar más* (`UploadsBatch.swift`).
   - Tests offline en `Packages/FooTubeCore/Tests/FooTubeCoreTests/CatalogMappingTests.swift`.
- **Función añadida: listas de cada canal**
   - La página del canal tiene el botón *Listas* (solo si el canal tiene alguna): listas, series y pódcast, en el orden del canal (`ChannelPlaylists.swift`). Al abrir una se ven sus vídeos en orden, sin los que son solo para miembros.
   - En Apple TV, *Reproducir todo* pone la lista al principio de la cola, hasta 200 vídeos; lo que ya estaba en cola va detrás. Manteniendo pulsado un vídeo, *Reproducir la lista desde aquí* empieza por ese. Pulsar un vídeo reproduce solo ese. Se dejan fuera los directos y estrenos.
   - En Apple TV, el número de vídeos de una lista abierta es el de los que se ven; mientras queden por cargar se muestra el de YouTube, que cuenta también los no disponibles y los repetidos.
   - En iPhone/iPad se ven las listas y sus vídeos, pero no hay cola ni *Reproducir todo*.
- `Config/Signing.local.xcconfig` creado a partir de la plantilla (ignorado por git) con `DEVELOPMENT_TEAM = ABCDE12345` y `FOOTUBE_BUNDLE_ID_PREFIX = com.yourname`. **Copia la plantilla y sustituye esos dos valores por los tuyos** antes de compilar en el Mac (ese archivo nunca se sube a GitHub).

## Extractor

Los enlaces de vídeo los consigue [edumu10/YouTubeKit](https://github.com/edumu10/YouTubeKit), copia propia de [alexeichhorn/YouTubeKit](https://github.com/alexeichhorn/YouTubeKit) a partir de `90a6270`, con tres cambios:

- Si falla un cliente de YouTube, o no se entiende la página del vídeo, se usan los enlaces de los demás clientes.
- Si visionOS no da HLS, se pide a un segundo cliente, `iosProducer` (la app YouTube Create).
- Se ha quitado el descifrado antiguo con expresiones regulares (`Cipher.swift`), que ya no usaba nadie.

La revisión usada está fijada en `Packages/FooTubeCore/Package.swift`; nada se actualiza solo. Cada lunes, `.github/workflows/extractor-al-dia.yml` abre una incidencia si hay novedades. Los pasos para actualizar y volver atrás están en [docs/actualizar-extractor.md](docs/actualizar-extractor.md).

## Prueba diaria con YouTube

`.github/workflows/youtube-diario.yml` abre cada mañana cinco vídeos reales con el extractor de la app, en una máquina gratuita de GitHub. El resultado sale en el resumen de cada ejecución. Con `AVISAR: "true"`, dos fallos seguidos abren una incidencia, que se cierra sola cuando vuelve a ir bien; está en `"false"` hasta comprobar que YouTube no bloquea esas máquinas. Uno de los cinco vídeos (infantil) falla siempre, y la prueba lo admite.

## Cómo usar la importación/exportación

- **En Apple TV**: Ajustes → *Guardar o restaurar una copia*. Aparece un QR y una URL `http://<IP-de-la-Apple-TV>:<puerto>/<token>/`. Ábrela en el móvil o el ordenador en la misma Wi-Fi:
  - **Copia completa**: pulsa *Descargar copia*; para restaurarla, *Elegir archivo*.
  - **Exportar**: pulsa *Descargar canales* para guardar `subscriptions.json` (formato NewPipe, importable también en PipePipe/FreeTube).
  - **Importar**: pulsa *Elegir archivo* y selecciona tu `subscriptions.json`. También sirve `curl --data-binary @subscriptions.json "<URL>"`. La página muestra cuántos canales se importaron y cuántos se omitieron. Solo se importan canales de YouTube con ID `UC…`; los `@handle`, URLs de usuario y servicios ajenos (SoundCloud, etc.) se cuentan como omitidos.
  - Las fotos de los canales importados aparecen tras la siguiente actualización de novedades.
- **En iPhone/iPad**: Ajustes → *Import Subscriptions…* / *Export Subscriptions…* usa el selector de archivos del sistema.

## Qué incluye / qué falta frente a NewPipe

Ya incluido en el código base: suscripciones locales sin cuenta, feed de novedades, búsqueda con sugerencias y canales, página de canal, SponsorBlock (auto-salto y botón por categoría), capítulos, miniaturas al arrastrar la barra, "Up next", cola de reproducción (Apple TV), reanudar reproducción, historial, "Ver más tarde", sincronización opcional entre dispositivos mediante un Cloudflare Worker propio y ahora importación/exportación de suscripciones, selector de subtítulos y filtro de vídeos completos (sin Shorts) en los canales.

Diferencias principales con NewPipe: no hay descargas locales de vídeo/audio (tvOS puede purgar archivos de la app) y está limitado a H.264 ≤ 1080p / AAC para funcionar también en Apple TV HD (A8).

## Compilar e instalar (en un Mac)

Requisitos: Mac con **Xcode 26 o posterior** (SDK tvOS 26), Apple ID (el gratuito sirve), Apple TV en la misma red y Homebrew.

```bash
brew install xcodegen xcbeautify
```

1. En Xcode: **Settings → Accounts** → añade tu Apple ID y copia el **Team ID** (10 caracteres) a `Config/Signing.local.xcconfig` (`DEVELOPMENT_TEAM`).
2. En la Apple TV: **Ajustes → Remotes y dispositivos → App Remote y dispositivos**, deja la pantalla abierta.
3. En Xcode: **Window → Devices and Simulators** → empareja (**Pair**) la Apple TV e introduce el código.
4. Cambia el nombre que verás en la pantalla de la Apple TV en `project.yml` (`INFOPLIST_KEY_CFBundleDisplayName`) si quieres algo distinto de `FooTube`, y el prefijo de bundle ID en `Config/Signing.local.xcconfig`.
5. Compila, instala y lanza:

```bash
scripts/run-device.sh
```

Con un Apple ID gratuito la app **deja de abrirse a los 7 días**: vuelve a ejecutar `scripts/run-device.sh` para renovarla (suscripciones e historial se conservan). Con Apple Developer de pago ($99/año) la instalación dura un año.

Antes de entregar cualquier cambio de código, ejecuta en el Mac:

```bash
scripts/check.sh fast   # floor, formato, secretos
scripts/check.sh task   # + build/tests de FooTubeCore, build tvOS e iOS, dependencias
```

Ambos deben terminar con código 0; las reglas están en `CONSTRAINTS.md` (Swift 6, cero warnings, cero suppressions, textos en `App/Localizable.xcstrings`).

## Límites

Este entorno de edición corre en Windows: permite escribir y modificar el código Swift, pero **no compilarlo, firmarlo ni ejecutar las comprobaciones de Xcode**. La verificación final se hace en el Mac con `scripts/check.sh task`. El proyecto no está afiliado a YouTube/Google; resolver los streams por esta vía va contra los términos de servicio de YouTube y el funcionamiento puede romperse cuando cambian sus APIs internas. Uso personal bajo tu responsabilidad.
