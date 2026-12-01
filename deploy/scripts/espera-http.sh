#!/usr/bin/env bash
# Espera uma URL responder com o código esperado (T-035: /sgi/nv/index.html pelo túnel depois do
# deploy). Cópia do deploy/scripts/espera-http.sh do sgi (T-031): mudar nos dois.
#
# Uso: deploy/scripts/espera-http.sh <url> [prazo em s, padrão 600] [código, padrão 200]
set -euo pipefail

[ $# -ge 1 ] || { echo "uso: $0 <url> [prazo em s] [código]" >&2; exit 64; }
URL=$1
PRAZO=${2:-600}
ESPERADO=${3:-200}
INTERVALO=${INTERVALO:-10}

inicio=$(date +%s)
while :; do
  codigo=$(curl -s -o /dev/null -m 15 -w '%{http_code}' "$URL" || true)
  passou=$(($(date +%s) - inicio))
  if [ "$codigo" = "$ESPERADO" ]; then
    echo "GET $URL -> $codigo em ${passou} s"
    exit 0
  fi
  if [ "$passou" -ge "$PRAZO" ]; then
    echo "erro: GET $URL -> $codigo depois de ${passou} s (esperado $ESPERADO)" >&2
    exit 1
  fi
  echo "GET $URL -> $codigo (${passou} s); tentando de novo em ${INTERVALO} s"
  sleep "$INTERVALO"
done
