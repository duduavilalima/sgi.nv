#!/usr/bin/env bash
# Prepara o SSH do runner até a sgi-nv pelo túnel (T-035): grava a chave do deploy e lê a chave de
# host da sgi-nv. A chave de host muda a cada recriação da instância; ela é lida por dentro do
# túnel (o runner chega na sgi-nv pela NAT da sgi, que o WireGuard já autentica), e daí em diante o
# ssh exige a mesma. No GitHub Actions, grava SSH_OPCOES no $GITHUB_ENV para os passos seguintes.
# Adaptado do deploy/scripts/prepara-ssh.sh do sgi (T-031): só o ALVO e as mensagens mudam.
#
# Uso: SSH_DEPLOY_KEY=... SSH_CHAVE=<arquivo> SSH_HOSTS=<arquivo> deploy/scripts/prepara-ssh.sh
# Variáveis:
#   SSH_DEPLOY_KEY  chave privada sgi-deploy (secret do repositório)
#   SSH_CHAVE       onde gravar a chave (apagar no fim, com if: always())
#   SSH_HOSTS       onde gravar o known_hosts
#   ALVO            IP privado da sgi-nv (padrão 10.0.2.10)
set -euo pipefail

: "${SSH_CHAVE:?defina SSH_CHAVE}" "${SSH_HOSTS:?defina SSH_HOSTS}"
ALVO=${ALVO:-10.0.2.10}
[ -n "${SSH_DEPLOY_KEY:-}" ] || { echo "erro: SSH_DEPLOY_KEY vazio (secret do repositório)" >&2; exit 1; }

install -m 600 /dev/null "$SSH_CHAVE"
printf '%s\n' "$SSH_DEPLOY_KEY" >"$SSH_CHAVE"

: >"$SSH_HOSTS"
for _ in $(seq 1 12); do
  ssh-keyscan -T 10 -t ed25519 "$ALVO" >"$SSH_HOSTS" 2>/dev/null && [ -s "$SSH_HOSTS" ] && break
  sleep 5
done
[ -s "$SSH_HOSTS" ] || { echo "erro: a sgi-nv ($ALVO) não respondeu na 22 pelo túnel" >&2; exit 1; }

opcoes="-i $SSH_CHAVE -o IdentitiesOnly=yes -o UserKnownHostsFile=$SSH_HOSTS -o StrictHostKeyChecking=yes"
opcoes+=" -o ConnectTimeout=15 -o ServerAliveInterval=30"
if [ -n "${GITHUB_ENV:-}" ]; then
  echo "SSH_OPCOES=$opcoes" >>"$GITHUB_ENV"
else
  echo "SSH_OPCOES=$opcoes"
fi
echo "ssh pronto para ubuntu@$ALVO" >&2
