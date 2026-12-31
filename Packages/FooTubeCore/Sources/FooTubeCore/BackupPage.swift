/// The page the QR code opens on a phone or computer: download a backup or restore one. Static
/// (nothing from the device or the store is inserted) and worded in the browser's language, because
/// that device's language can differ from the Apple TV's. Requests use relative URLs, so the token
/// stays out of the page.
enum BackupPage {
    /// Only the inline code below runs, and it can only talk to this server.
    static let securityPolicy = "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; "
        + "connect-src 'self'; img-src data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"

    static let html = #"""
    <!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="color-scheme" content="light dark">
    <link rel="icon" href="data:,">
    <title>FooTube</title>
    <style>
    body { font: 17px/1.5 system-ui, sans-serif; max-width: 30rem; margin: 0 auto; padding: 2rem 1.25rem; }
    h1 { font-size: 1.6rem; line-height: 1.2; }
    section { border-top: 1px solid #8886; padding: 1rem 0 1.5rem; }
    h2 { font-size: 1.1rem; margin: 0 0 .25rem; }
    p { margin: 0 0 1rem; }
    .button { display: block; box-sizing: border-box; width: 100%; padding: .8rem; border: 0; border-radius: .7rem;
      background: #0a5fc4; color: #fff; font: inherit; font-weight: 600; text-align: center; text-decoration: none; cursor: pointer; }
    .secondary { background: none; color: inherit; border: 1px solid #8886; }
    .button:disabled { opacity: .5; cursor: default; }
    .button:focus-visible { outline: 3px solid #f90; outline-offset: 2px; }
    #status { font-weight: 600; margin: 1rem 0 0; }
    </style>
    </head>
    <body>
    <h1 data-text="title">FooTube backup</h1>
    <section>
    <h2 data-text="exportTitle">Save a backup</h2>
    <p data-text="exportText">Download your channels, favorites, groups, Watch Later, queue, history and settings. If you use sync, its address and token are not included.</p>
    <a class="button" href="backup.json" download data-text="exportButton">Download Backup</a>
    </section>
    <section>
    <h2 data-text="importTitle">Restore to the Apple TV</h2>
    <p data-text="importText">Choose a FooTube backup or a subscriptions.json from NewPipe. Nothing on the Apple TV is deleted: a backup adds what is missing and replaces only the settings.</p>
    <button class="button" id="choose" type="button" data-text="importButton">Choose File</button>
    <input id="file" type="file" accept=".json,application/json" hidden>
    <p id="status" role="status"></p>
    </section>
    <section>
    <h2 data-text="channelsTitle">Only the channels</h2>
    <p data-text="channelsText">Download a subscriptions.json for NewPipe and similar apps.</p>
    <a class="button secondary" href="subscriptions.json" download="subscriptions.json" data-text="channelsButton">Download Channels</a>
    </section>
    <script>
    const maxBytes = 2 * 1024 * 1024;
    const texts = {
      en: {
        title: "FooTube backup",
        exportTitle: "Save a backup",
        exportText: "Download your channels, favorites, groups, Watch Later, queue, history and settings. If you use sync, its address and token are not included.",
        exportButton: "Download Backup",
        importTitle: "Restore to the Apple TV",
        importText: "Choose a FooTube backup or a subscriptions.json from NewPipe. Nothing on the Apple TV is deleted: a backup adds what is missing and replaces only the settings.",
        importButton: "Choose File",
        channelsTitle: "Only the channels",
        channelsText: "Download a subscriptions.json for NewPipe and similar apps.",
        channelsButton: "Download Channels",
        sending: "Restoring…",
        restored: "Backup restored. Channels: {imported}. Videos added: {videos}.",
        leftOut: "Videos left out because their list is full: {leftOut}.",
        done: "Channels imported: {imported}. Skipped: {skipped}.",
        tooLarge: "The file is too large (2 MB at most).",
        tooMany: "The file has more than 2,000 new channels, the most FooTube can import. Nothing was imported.",
        unreadable: "This isn't a FooTube backup or a NewPipe subscriptions.json. Nothing was changed.",
        newer: "This backup is from a newer FooTube. Update FooTube on the Apple TV first. Nothing was changed.",
        offline: "Couldn't reach the Apple TV. Check that the transfer page is still open there."
      },
      es: {
        title: "Copia de seguridad de FooTube",
        exportTitle: "Guardar una copia",
        exportText: "Descarga tus canales, favoritos, grupos, Ver más tarde, cola, historial y ajustes. Si usas la sincronización, su dirección y su token no se incluyen.",
        exportButton: "Descargar copia",
        importTitle: "Restaurar en el Apple TV",
        importText: "Elige una copia de FooTube o un subscriptions.json de NewPipe. No se borra nada del Apple TV: la copia añade lo que falta y solo sustituye los ajustes.",
        importButton: "Elegir archivo",
        channelsTitle: "Solo los canales",
        channelsText: "Descarga un subscriptions.json para NewPipe y aplicaciones parecidas.",
        channelsButton: "Descargar canales",
        sending: "Restaurando…",
        restored: "Copia restaurada. Canales: {imported}. Vídeos añadidos: {videos}.",
        leftOut: "Vídeos que no caben porque su lista está llena: {leftOut}.",
        done: "Canales importados: {imported}. Omitidos: {skipped}.",
        tooLarge: "El archivo es demasiado grande (máximo 2 MB).",
        tooMany: "El archivo tiene más de 2000 canales nuevos, el máximo que FooTube puede importar. No se ha importado nada.",
        unreadable: "Este archivo no es una copia de FooTube ni un subscriptions.json de NewPipe. No se ha cambiado nada.",
        newer: "Esta copia es de una versión más nueva de FooTube. Actualiza antes FooTube en el Apple TV. No se ha cambiado nada.",
        offline: "No se puede conectar con el Apple TV. Comprueba que la página de transferencia siga abierta allí."
      }
    };
    const language = (navigator.languages || [navigator.language])
      .map((tag) => tag.slice(0, 2).toLowerCase())
      .find((code) => code in texts) || "en";
    const text = texts[language];
    document.documentElement.lang = language;
    for (const element of document.querySelectorAll("[data-text]")) {
      element.textContent = text[element.dataset.text];
    }
    const choose = document.getElementById("choose");
    const input = document.getElementById("file");
    const status = document.getElementById("status");
    choose.addEventListener("click", () => input.click());
    input.addEventListener("change", async () => {
      const file = input.files[0];
      if (!file) { return; }
      if (file.size > maxBytes) {
        status.textContent = text.tooLarge;
        input.value = "";
        return;
      }
      choose.disabled = true;
      status.textContent = text.sending;
      try {
        const response = await fetch("backup.json", { method: "POST", body: file });
        if (response.ok) {
          const result = await response.json();
          const template = result.videos === undefined ? text.done
            : result.leftOut ? text.restored + " " + text.leftOut : text.restored;
          status.textContent = template.replace(/\{(\w+)\}/g, (_, key) => result[key]);
        } else {
          status.textContent = ({ 409: text.newer, 413: text.tooLarge, 422: text.tooMany })[response.status] || text.unreadable;
        }
      } catch {
        status.textContent = text.offline;
      }
      choose.disabled = false;
      input.value = "";
    });
    </script>
    </body>
    </html>
    """#
}
