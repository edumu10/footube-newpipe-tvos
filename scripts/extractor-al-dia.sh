#!/usr/bin/env bash
# Mira si hay novedades para el extractor y las apunta en una incidencia. No cambia código ni fusiona nada.
# Lo usa .github/workflows/extractor-al-dia.yml; cómo actualizar está en docs/actualizar-extractor.md.
#   extractor-al-dia.sh          abre, actualiza o cierra la incidencia
#   extractor-al-dia.sh --ver    solo lo muestra
set -euo pipefail
cd "$(dirname "$0")/.."

# Versión de yt-dlp/ejs incluida en la copia de YouTubeKit (Sources/YouTubeKit/Resources). Cámbiala al actualizarla.
EJS_VERSION="0.9.0"

COPIA="edumu10/YouTubeKit"
ORIGINAL="alexeichhorn"
TITULO="Hay novedades para el extractor de YouTube"

revision=$(sed -nE "s#.*$COPIA\", revision: \"([0-9a-f]{40})\".*#\1#p" Packages/FooTubeCore/Package.swift)
[ -n "$revision" ] || { echo "No encuentro la revisión de $COPIA en Package.swift." >&2; exit 1; }

comparacion="$revision...$ORIGINAL:main"
# Cambios del original que no están en la revisión usada.
nuevos=$(gh api "repos/$COPIA/compare/$comparacion" --jq .ahead_by)
ejs=$(gh api repos/yt-dlp/ejs/releases/latest --jq .tag_name)
[[ "$nuevos" =~ ^[0-9]+$ && -n "$ejs" ]] || { echo "GitHub no ha dado los datos esperados." >&2; exit 1; }

cuerpo=""
if [ "$nuevos" -gt 0 ]; then
  cuerpo+="- YouTubeKit: $nuevos cambios sin incluir. [Verlos](https://github.com/$COPIA/compare/$comparacion)"$'\n'
fi
if [ "$ejs" != "$EJS_VERSION" ]; then
  cuerpo+="- yt-dlp/ejs: usamos la $EJS_VERSION y la última es la $ejs. [Ver versiones](https://github.com/yt-dlp/ejs/releases)"$'\n'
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
