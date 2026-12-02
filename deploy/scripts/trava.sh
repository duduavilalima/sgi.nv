#!/usr/bin/env bash
# Trava do ambiente compartilhada entre os workflows do sgi e do sgi.nv e a Lambda de desligamento
# automático (T-055, T-037). Um item só ("ambiente") na tabela DynamoDB sgi-trava-<AMBIENTE>:
# quem grava primeiro mexe no ambiente; os outros esperam. O grupo de concorrência do GitHub só
# vale dentro de um repositório, e a Lambda não passa por ele.
#
# Uso:
#   deploy/scripts/trava.sh adquire   espera a trava ficar livre (ou vencida) e a grava
#   deploy/scripts/trava.sh libera    apaga a trava, só se for desta execução
#   deploy/scripts/trava.sh mostra    mostra quem está com a trava
#
# Variáveis:
#   AMBIENTE         sufixo da tabela (sgi-trava-<AMBIENTE>); padrão us-east-1
#   TRAVA_TABELA     nome da tabela; padrão sgi-trava-$AMBIENTE
#   TRAVA_PRAZO      segundos até a trava vencer sozinha; padrão 3600. Use o timeout-minutes do job:
#                    uma execução que morra sem liberar não prende o ambiente além disso.
#   TRAVA_ESPERA     segundos de espera pela trava antes de desistir; padrão 900
#   TRAVA_INTERVALO  segundos entre as tentativas; padrão 15
#   TRAVA_DONO       quem pede; padrão <repositório>#<workflow>#<run_id>#<tentativa> do GitHub
#   AWS              comando da AWS CLI (padrão: aws); a região vem de AWS_REGION
#   ESPERA_CMD       comando de espera (padrão: sleep; os testes trocam por true)
# Permissões (papel da T-013): dynamodb:PutItem, GetItem e DeleteItem na tabela.
set -euo pipefail

AMBIENTE=${AMBIENTE:-us-east-1}
TABELA=${TRAVA_TABELA:-sgi-trava-$AMBIENTE}
PRAZO=${TRAVA_PRAZO:-3600}
ESPERA=${TRAVA_ESPERA:-900}
INTERVALO=${TRAVA_INTERVALO:-15}
REPOSITORIO=${GITHUB_REPOSITORY:-local}
WORKFLOW=${GITHUB_WORKFLOW:-manual}
EXECUCAO=${GITHUB_RUN_ID:-$$}
DONO=${TRAVA_DONO:-$REPOSITORIO#$WORKFLOW#$EXECUCAO#${GITHUB_RUN_ATTEMPT:-1}}
URL=""
[ -z "${GITHUB_SERVER_URL:-}" ] || URL="$GITHUB_SERVER_URL/$REPOSITORIO/actions/runs/$EXECUCAO"
AWS=${AWS:-aws}
ESPERA_CMD=${ESPERA_CMD:-sleep}
CHAVE='{"id":{"S":"ambiente"}}'

log() { echo "[trava $(date -u +%H:%M:%S)] $*"; }
# Texto como string JSON (só aspas e barras invertidas aparecem em nomes de workflow e de repositório).
json() { local s=${1//\\/\\\\}; printf '"%s"' "${s//\"/\\\"}"; }

mostra() {
  local linha
  linha=$($AWS dynamodb get-item --table-name "$TABELA" --key "$CHAVE" --consistent-read \
    --query 'Item.[dono.S, inicio.S, expira.N, url.S]' --output text)
  if [ -z "$linha" ] || [ "$linha" = None ]; then
    echo "livre"
    return
  fi
  local dono inicio expira url
  IFS=$'\t' read -r dono inicio expira url <<<"$linha"
  case "$url" in http*) ;; *) url="" ;; esac
  echo "com $dono desde $inicio (vence $(date -u -d "@$expira" +%Y-%m-%dT%H:%M:%SZ))${url:+ $url}"
}

adquire() {
  local tentativas=$(( ESPERA / INTERVALO + 1 )) i agora item valores erro
  for (( i = 1; i <= tentativas; i++ )); do
    agora=$(date -u +%s)
    item="{\"id\":{\"S\":\"ambiente\"},\"dono\":{\"S\":$(json "$DONO")},"
    item+="\"repositorio\":{\"S\":$(json "$REPOSITORIO")},\"workflow\":{\"S\":$(json "$WORKFLOW")},"
    item+="\"execucao\":{\"S\":$(json "$EXECUCAO")},\"url\":{\"S\":$(json "${URL:-sem url}")},"
    item+="\"inicio\":{\"S\":\"$(date -u -d "@$agora" +%Y-%m-%dT%H:%M:%SZ)\"},"
    item+="\"expira\":{\"N\":\"$(( agora + PRAZO ))\"}}"
    valores="{\":agora\":{\"N\":\"$agora\"},\":dono\":{\"S\":$(json "$DONO")}}"
    # Livre, vencida ou já desta execução (um passo repetido não espera por si mesmo).
    if erro=$($AWS dynamodb put-item --table-name "$TABELA" --item "$item" \
      --condition-expression 'attribute_not_exists(id) OR expira < :agora OR dono = :dono' \
      --expression-attribute-values "$valores" 2>&1 >/dev/null); then
      log "trava adquirida por $DONO por até ${PRAZO}s"
      return 0
    fi
    grep -q ConditionalCheckFailedException <<<"$erro" || { echo "erro: $erro" >&2; return 1; }
    log "ocupada ($(mostra)); tentativa $i de $tentativas"
    [ "$i" -lt "$tentativas" ] && $ESPERA_CMD "$INTERVALO"
  done
  echo "erro: a trava não ficou livre em ${ESPERA}s ($(mostra))" >&2
  return 1
}

libera() {
  local erro
  if erro=$($AWS dynamodb delete-item --table-name "$TABELA" --key "$CHAVE" \
    --condition-expression 'dono = :dono' \
    --expression-attribute-values "{\":dono\":{\"S\":$(json "$DONO")}}" 2>&1 >/dev/null); then
    log "trava liberada por $DONO"
    return 0
  fi
  grep -q ConditionalCheckFailedException <<<"$erro" || { echo "erro: $erro" >&2; return 1; }
  # Nunca adquirida (o passo de adquirir falhou ou nem rodou) ou vencida e tomada por outro.
  log "a trava não é desta execução; nada a liberar ($(mostra))"
}

case "${1:-}" in
  adquire) adquire ;;
  libera) libera ;;
  mostra) mostra ;;
  *) echo "uso: $0 adquire|libera|mostra" >&2; exit 64 ;;
esac
