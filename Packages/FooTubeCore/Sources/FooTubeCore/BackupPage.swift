/// The page the QR code opens on a phone or Mac: download the subscriptions or import a file. Static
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
    .button:disabled { opacity: .5; cursor: default; }
    .button:focus-visible { outline: 3px solid #f90; outline-offset: 2px; }
    #status { font-weight: 600; margin: 1rem 0 0; }
    </style>
    </head>
    <body>
    <h1 data-text="title">Transfer subscriptions</h1>
    <section>
    <h2 data-text="importTitle">Import to the Apple TV</h2>
    <p data-text="importText">Choose a subscriptions.json exported from NewPipe. Your current channels stay.</p>
    <button class="button" id="choose" type="button" data-text="importButton">Choose File</button>
    <input id="file" type="file" accept=".json,application/json" hidden>
    <p id="status" role="status"></p>
    </section>
    <section>
    <h2 data-text="exportTitle">Save a copy</h2>
    <p data-text="exportText">Download the channels saved on the Apple TV.</p>
    <a class="button" href="subscriptions.json" download="subscriptions.json" data-text="exportButton">Download</a>
    </section>
    <script>
    const maxBytes = 2 * 1024 * 1024;
    const texts = {
      en: {
        title: "Transfer subscriptions",
        importTitle: "Import to the Apple TV",
        importText: "Choose a subscriptions.json exported from NewPipe. Your current channels stay.",
        importButton: "Choose File",
        exportTitle: "Save a copy",
        exportText: "Download the channels saved on the Apple TV.",
        exportButton: "Download",
        sending: "Importing…",
        done: "Channels imported: {imported}. Skipped: {skipped}.",
        tooLarge: "The file is too large (2 MB at most).",
        unreadable: "This isn't a NewPipe subscriptions.json file.",
        offline: "Couldn't reach the Apple TV. Check that the transfer page is still open there."
      },
      de: {
        title: "Abos übertragen",
        importTitle: "Auf das Apple TV importieren",
        importText: "Wähle eine aus NewPipe exportierte subscriptions.json. Deine bisherigen Kanäle bleiben erhalten.",
        importButton: "Datei auswählen",
        exportTitle: "Kopie sichern",
        exportText: "Lade die auf dem Apple TV gespeicherten Kanäle herunter.",
        exportButton: "Herunterladen",
        sending: "Wird importiert …",
        done: "Importierte Kanäle: {imported}. Übersprungen: {skipped}.",
        tooLarge: "Die Datei ist zu groß (höchstens 2 MB).",
        unreadable: "Das ist keine subscriptions.json von NewPipe.",
        offline: "Das Apple TV ist nicht erreichbar. Prüfe, ob die Übertragungsseite dort noch geöffnet ist."
      },
      es: {
        title: "Transferir suscripciones",
        importTitle: "Importar al Apple TV",
        importText: "Elige un archivo subscriptions.json exportado de NewPipe. Tus canales actuales se conservan.",
        importButton: "Elegir archivo",
        exportTitle: "Guardar una copia",
        exportText: "Descarga los canales guardados en el Apple TV.",
        exportButton: "Descargar",
        sending: "Importando…",
        done: "Canales importados: {imported}. Omitidos: {skipped}.",
        tooLarge: "El archivo es demasiado grande (máximo 2 MB).",
        unreadable: "Este archivo no es un subscriptions.json de NewPipe.",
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
        const response = await fetch("subscriptions.json", { method: "POST", body: file });
        if (response.ok) {
          const result = await response.json();
          status.textContent = text.done.replace("{imported}", result.imported).replace("{skipped}", result.skipped);
        } else {
          status.textContent = response.status === 413 ? text.tooLarge : text.unreadable;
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
