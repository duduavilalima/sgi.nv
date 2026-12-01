#!/usr/bin/env bash
# Liga as instâncias do ambiente na ordem dada (Spec §8.2: db → sgi → sgi-nv), uma de cada vez:
# a próxima só começa quando a anterior está running e com os dois status checks OK.
# Uma instância já ligada não é parada nem religada; uma em stopping é esperada até parar.
# Cópia do deploy/scripts/liga-instancias.sh do sgi (T-031; T-035): mudar nos dois.
#
# Uso: deploy/scripts/liga-instancias.sh db sgi sgi-nv
# Variáveis:
#   AMBIENTE   sufixo das tags Name (sgi-ec2-<nome>-<AMBIENTE>); padrão us-east-1
#   AWS        comando da AWS CLI (padrão: aws); a região vem de AWS_REGION
# Permissões (papel da T-013): ec2:DescribeInstances, ec2:DescribeInstanceStatus e
# ec2:StartInstances nas três instâncias.
set -euo pipefail

[ $# -ge 1 ] || { echo "uso: $0 <nome>... (ex.: db sgi sgi-nv)" >&2; exit 64; }
AMBIENTE=${AMBIENTE:-us-east-1}
AWS=${AWS:-aws}

log() { echo "[liga $(date -u +%H:%M:%S)] $*"; }

for nome in "$@"; do
  tag="sgi-ec2-$nome-$AMBIENTE"
  # Ignora as terminadas: uma instância recriada deixa a antiga com a mesma tag por um tempo.
  linha=$($AWS ec2 describe-instances \
    --filters "Name=tag:Name,Values=$tag" \
    "Name=instance-state-name,Values=pending,running,stopping,stopped" \
    --query 'Reservations[].Instances[].[InstanceId,State.Name]' --output text)
  [ -n "$linha" ] || { echo "erro: nenhuma instância com a tag Name=$tag" >&2; exit 1; }
  [ "$(wc -l <<<"$linha")" -eq 1 ] || { echo "erro: mais de uma instância com a tag Name=$tag" >&2; exit 1; }
  read -r id estado <<<"$linha"
  log "$nome ($id): $estado"

  if [ "$estado" = stopping ]; then
    log "$nome: esperando parar antes de ligar"
    $AWS ec2 wait instance-stopped --instance-ids "$id"
    estado=stopped
  fi
  if [ "$estado" = stopped ]; then
    log "$nome: start"
    $AWS ec2 start-instances --instance-ids "$id" >/dev/null
  fi
  $AWS ec2 wait instance-running --instance-ids "$id"
  log "$nome: running; esperando os status checks"
  $AWS ec2 wait instance-status-ok --instance-ids "$id"
  log "$nome: status OK"
done
