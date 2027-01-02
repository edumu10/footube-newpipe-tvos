#!/usr/bin/env bash
# Mira si hay novedades para el extractor y las apunta en una incidencia. No cambia código ni fusiona nada.
# Lo usa .github/workflows/extractor-al-dia.yml; cómo actualizar está en docs/actualizar-extractor.md.
#   extractor-al-dia.sh          abre, actualiza o cierra la incidencia
#   extractor-al-dia.sh --ver    solo lo muestra
set -euo pipefail
cd "$(dirname "$0")/.."

# Versión de yt-dlp/ejs incluida en la copia de YouTubeKit (Sources/YouTubeKit/Resources). Cámbiala al actualizarla.
EJS_VERSION="0.9.0"

# Versión de b5i/YouTubeKit incluida en Packages/InnerTubeKit (búsqueda y canales); ver su VENDORED.md.
CATALOGO_VERSION="v2.8.0"

# Clientes de YouTube que usa el extractor: nombre en InnerTube.swift y en yt-dlp, que los mantiene al día.
CLIENTES="visionOS:visionos iosProducer:ios_producer tvSamsung:tv_samsung web:web webEmbed:web_embedded webCreator:web_creator"

COPIA="edumu10/YouTubeKit"
ORIGINAL="alexeichhorn"
TITULO="Hay novedades para el extractor de YouTube"

revision=$(sed -nE "s#.*$COPIA\", revision: \"([0-9a-f]{40})\".*#\1#p" Packages/FooTubeCore/Package.swift)
[ -n "$revision" ] || { echo "No encuentro la revisión de $COPIA en Package.swift." >&2; exit 1; }

comparacion="$revision...$ORIGINAL:main"
# Cambios del original que no están en la revisión usada.
nuevos=$(gh api "repos/$COPIA/compare/$comparacion" --jq .ahead_by)
ejs=$(gh api repos/yt-dlp/ejs/releases/latest --jq .tag_name)
catalogo=$(git ls-remote --tags https://github.com/b5i/YouTubeKit 'v*' |
  sed -nE 's#.*refs/tags/(v[0-9]+(\.[0-9]+)+)$#\1#p' | sort -V | tail -1)
[[ "$nuevos" =~ ^[0-9]+$ && -n "$ejs" && -n "$catalogo" ]] || { echo "GitHub no ha dado los datos esperados." >&2; exit 1; }

CRUDO="https://raw.githubusercontent.com"
nuestros=$(curl -fsSL --retry 3 "$CRUDO/$COPIA/$revision/Sources/YouTubeKit/InnerTube.swift")
referencia=$(curl -fsSL --retry 3 "$CRUDO/yt-dlp/yt-dlp/master/yt_dlp/extractor/youtube/_base.py")

# Diferencias entre las versiones de cliente del extractor y las de yt-dlp, una por línea.
clientes_distintos() {
  local par nuestra suya
  for par in $CLIENTES; do
    nuestra=$(sed -nE "s/.*ClientType\.${par%%:*}: Client\(.* version: \"([^\"]+)\".*/\1/p" <<<"$nuestros")
    suya=$(awk -v inicio="    '${par##*:}': {" -v q="'" \
      'index($0, inicio) == 1 { dentro = 1 } dentro && index($0, q "clientVersion" q ":") { split($0, t, q); print t[4]; exit }' <<<"$referencia")
    if [ -z "$nuestra" ] || [ -z "$suya" ]; then
      echo "  - ${par%%:*}: no se ha podido comparar; revisa el script."
    elif [ "$nuestra" != "$suya" ]; then
      echo "  - ${par%%:*}: usamos $nuestra y yt-dlp, $suya."
    fi
  done
}
distintos=$(clientes_distintos)

cuerpo=""
if [ "$nuevos" -gt 0 ]; then
  cuerpo+="- YouTubeKit: $nuevos cambios sin incluir. [Verlos](https://github.com/$COPIA/compare/$comparacion)"$'\n'
fi
if [ "$ejs" != "$EJS_VERSION" ]; then
  cuerpo+="- yt-dlp/ejs: usamos la $EJS_VERSION y la última es la $ejs. [Ver versiones](https://github.com/yt-dlp/ejs/releases)"$'\n'
fi
if [ -n "$distintos" ]; then
  cuerpo+="- Versiones de cliente distintas de las de [yt-dlp](https://github.com/yt-dlp/yt-dlp/blob/master/yt_dlp/extractor/youtube/_base.py):"$'\n'"$distintos"$'\n'
fi
if [ "$catalogo" != "$CATALOGO_VERSION" ]; then
  cuerpo+="- Búsqueda y canales (InnerTubeKit): usamos la $CATALOGO_VERSION y la última es la $catalogo. [Ver versiones](https://github.com/b5i/YouTubeKit/releases)"$'\n'
fi
echo "${cuerpo:-El extractor está al día.}"
[ "${1:-}" != --ver ] || exit 0

abierta=$(TITULO="$TITULO" gh api "repos/$GITHUB_REPOSITORY/issues?state=open&creator=github-actions%5Bbot%5D&per_page=100" \
  --jq 'map(select(.title == env.TITULO)) | .[0].number // empty')
if [ -z "$cuerpo" ]; then
  [ -z "$abierta" ] || gh api -X PATCH "repos/$GITHUB_REPOSITORY/issues/$abierta" -f state=closed --silent
  exit 0
fi
cuerpo+=$'\n'"No corre prisa si los vídeos se abren bien. Pasos: [docs/actualizar-extractor.md](https://github.com/$GITHUB_REPOSITORY/blob/main/docs/actualizar-extractor.md)."
if [ -n "$abierta" ]; then
  # Editar el texto no envía otro aviso.
  gh api -X PATCH "repos/$GITHUB_REPOSITORY/issues/$abierta" -f body="$cuerpo" --silent
else
  gh api "repos/$GITHUB_REPOSITORY/issues" -f title="$TITULO" -f body="$cuerpo" --silent
fi
