#!/usr/bin/env bash
# Pasos de .github/workflows/youtube-diario.yml.
#   resultado <salida de swift test>   resume la prueba y dice si ha ido bien (PRUEBA = success/failure)
#   avisar                             abre o cierra la incidencia (RESULTADO, DETALLE, AVISAR)
set -euo pipefail

TITULO="YouTube: los vídeos de prueba no se abren"
VIDEOS=5

resultado() {
  local lineas total resultado=fallo
  lineas=$(grep '^RESULT ' "$1" 2>/dev/null | sed 's/^RESULT /- /' || true)
  total=$(grep -c '^RESULT ' "$1" 2>/dev/null || true)
  # Sin las cinco líneas la prueba no ha llegado a hacerse: un filtro que no encuentra nada sale bien.
  if [ "$PRUEBA" = success ] && [ "${total:-0}" -eq "$VIDEOS" ]; then resultado=bien; fi
  {
    echo "resultado=$resultado"
    echo "detalle<<FIN_DETALLE"
    echo "${lineas:-La prueba no ha llegado a abrir ningún vídeo.}"
    echo "FIN_DETALLE"
  } >>"$GITHUB_OUTPUT"
  {
    echo "## Resultado: $resultado"
    echo "${lineas:-La prueba no ha llegado a abrir ningún vídeo.}"
  } >>"$GITHUB_STEP_SUMMARY"
}

# La ejecución programada anterior que llegó a dar un resultado, ¿falló?
fallo_ayer() {
  local id conclusion
  for id in $(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/youtube-diario.yml/runs?event=schedule&status=completed&per_page=5" \
    --jq ".workflow_runs[] | select(.id != $GITHUB_RUN_ID) | .id"); do
    conclusion=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$id/jobs" \
      --jq '(.jobs | map({(.name): .conclusion}) | add) | if .probar == "success" then .fallo else "" end')
    case "$conclusion" in
      success) return 0 ;;
      skipped) return 1 ;;
    esac
  done
  return 1
}

avisar() {
  local abierta ejecucion="$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID"
  if [ "$AVISAR" != true ]; then
    echo "Avisos desactivados. Resultado de hoy: $RESULTADO"
    return
  fi
  abierta=$(TITULO="$TITULO" gh api "repos/$GITHUB_REPOSITORY/issues?state=open&creator=github-actions%5Bbot%5D&per_page=100" \
    --jq 'map(select(.title == env.TITULO)) | .[0].number // empty')
  if [ "$RESULTADO" = bien ]; then
    if [ -n "$abierta" ]; then
      gh api "repos/$GITHUB_REPOSITORY/issues/$abierta/comments" -f body="Los vídeos vuelven a abrirse: $ejecucion" --silent
      gh api -X PATCH "repos/$GITHUB_REPOSITORY/issues/$abierta" -f state=closed --silent
    fi
  elif [ -n "$abierta" ]; then
    echo "La incidencia $abierta sigue abierta."
  elif fallo_ayer; then
    gh api "repos/$GITHUB_REPOSITORY/issues" --silent -f title="$TITULO" -f body="La prueba diaria ha fallado dos días seguidos. Puede que YouTube haya cambiado algo o que bloquee las máquinas de GitHub: comprueba si los vídeos se abren en la tele.

$DETALLE

$ejecucion"
  else
    echo "Primer día de fallo: todavía no se avisa."
  fi
}

"$@"
