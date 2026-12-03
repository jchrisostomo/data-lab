#!/usr/bin/env bash
# =============================================================================
# Diagnóstico do data-lab. Rode DEPOIS do `make build` (use: make doctor).
#
# Cada verificação mostra ✓ ou ✗. Quando falha, aparece a dica de correção.
# No fim, o script sai com erro se alguma verificação falhou. Com o ambiente
# montado direito, todas devem passar.
# =============================================================================

set -u

# Vai para a raiz do repositório, não importa de onde o script foi chamado.
cd "$(dirname "$0")/.." || exit 1

# A parte visual (cores, símbolos, seções) vem da biblioteca compartilhada.
. scripts/ui.sh

# O Makefile entrega estes valores. Os padrões servem para rodar o script direto.
COMPOSE=${COMPOSE:-docker compose}
HEALTH_URL=${HEALTH_URL:-http://localhost:4566/_floci/health}
MAKE_CMD=${MAKE_CMD:-make}
export AWS_CONFIG_FILE=${AWS_CONFIG_FILE:-$PWD/aws/config}

# Carrega o .env (endpoint e credenciais), se ele existir.
# set -a exporta tudo o que for lido, e set +a desliga isso.
if [ -f .env ]; then
  set -a
  . ./.env
  set +a
fi

TOTAL=0
FAILED=0

# ---- Como uma verificação funciona -----------------------------------------
# check NOME "o que confere" "como corrigir" COMANDO [argumentos...]
# Roda o COMANDO em silêncio. Se ele terminar com sucesso, imprime ✓.
# Se falhar, imprime ✗ e a dica de correção logo abaixo.
check() {
  local name="$1" description="$2" fix="$3"
  shift 3
  TOTAL=$((TOTAL + 1))
  if "$@" >/dev/null 2>&1; then
    printf '  %s%s%s %-22s %s\n' "$C_GREEN" "$SYM_OK" "$C_RESET" "$name" "$description"
  else
    printf '  %s%s%s %-22s %s\n' "$C_RED" "$SYM_FAIL" "$C_RESET" "$name" "$description"
    ui_hint "$fix"
    FAILED=$((FAILED + 1))
  fi
}

# ---- As verificações, uma função para cada ---------------------------------

has_docker()    { command -v docker; }
docker_daemon() { docker info; }
has_uv()        { command -v uv; }
has_aws()       { command -v aws; }
has_curl()      { command -v curl; }

has_env_file()  { [ -f .env ]; }
python_env()    { .venv/bin/python -c 'import data_lab'; }

# ID do container do serviço "floci". Usa o nome do serviço no compose, e por
# isso não depende do nome do container.
container_id()  { $COMPOSE ps -q floci; }

# docker inspect -f '{{...}}' lê um campo do container usando um template.
container_running() {
  [ "$(docker inspect -f '{{.State.Running}}' "$(container_id)")" = "true" ]
}
container_healthy() {
  [ "$(docker inspect -f '{{.State.Health.Status}}' "$(container_id)")" = "healthy" ]
}

endpoint_answers() { curl -fsS --max-time 5 "$HEALTH_URL"; }

# Conta quantas vezes aparece "running" no JSON de saúde (um por serviço).
services_up() {
  [ "$(curl -fsS --max-time 5 "$HEALTH_URL" | grep -o '"running"' | wc -l)" -gt 0 ]
}

# {{range .Config.Env}}{{println .}}{{end}} imprime uma variável por linha.
# grep -qx confere se existe uma linha exatamente igual.
storage_persistent() {
  docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$(container_id)" \
    | grep -qx 'FLOCI_STORAGE_MODE=persistent'
}

# Procura um volume montado em /app/data, onde o Floci grava os dados.
volume_mounted() {
  [ -n "$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/app/data"}}{{.Name}}{{end}}{{end}}' "$(container_id)")" ]
}

aws_endpoint_set() { [ -n "${AWS_ENDPOINT_URL:-}" ] && curl -fsS --max-time 5 "$AWS_ENDPOINT_URL/_floci/health"; }
aws_config_file()  { [ -f "$AWS_CONFIG_FILE" ]; }
aws_path_style()   { [ "$(aws configure get s3.addressing_style)" = "path" ]; }

# Teste de ponta a ponta: cria bucket, envia, baixa e compara (o make test).
s3_roundtrip()     { "$MAKE_CMD" --no-print-directory -s test; }

# Linha de contexto do cabeçalho: versões do Floci e do Docker, quando dá para
# descobrir. cut -d'"' -f4 pega o quarto pedaço da linha separada por aspas.
context_line() {
  local floci docker_v out=""
  floci=$(curl -fsS --max-time 3 "$HEALTH_URL" 2>/dev/null | grep -o '"version":"[^"]*"' | head -n 1 | cut -d'"' -f4)
  docker_v=$(docker version -f '{{.Server.Version}}' 2>/dev/null)
  [ -n "$floci" ] && out="Floci $floci"
  if [ -n "$docker_v" ]; then
    [ -n "$out" ] && out="$out · "
    out="${out}Docker $docker_v"
  fi
  printf '%s' "$out"
}

# ---- Execução --------------------------------------------------------------

ui_title 'Diagnóstico do data-lab' "$(context_line)"

ui_section 'Ferramentas'
check docker.installed  'Docker instalado' \
  'instale o Docker (no WSL, ative a integração do Docker Desktop)' has_docker
check docker.daemon     'Docker respondendo' \
  'inicie o Docker Desktop e tente de novo' docker_daemon
check uv.installed      'uv instalado' \
  'instale: https://docs.astral.sh/uv/' has_uv
check aws.installed     'AWS CLI instalada' \
  'instale: https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html' has_aws
check curl.installed    'curl instalado' \
  'instale o curl (sudo apt install curl)' has_curl

ui_section 'Projeto'
check env.file          'arquivo .env existe' \
  'rode: make build' has_env_file
check python.env        'ambiente Python montado' \
  'rode: make sync' python_env

ui_section 'Floci'
check container.running 'container no ar' \
  'rode: make up' container_running
check container.healthy 'container saudável' \
  'rode: make logs e veja o que falhou' container_healthy
check endpoint.reachable 'endpoint de saúde responde' \
  "rode: make up e confira $HEALTH_URL" endpoint_answers
check services.up       'serviços declarados no ar' \
  'rode: make restart' services_up
check storage.persistent 'modo de armazenamento persistente' \
  'confira FLOCI_STORAGE_MODE no docker-compose.yml e rode: make restart' storage_persistent
check volume.mounted    'volume de dados montado em /app/data' \
  'confira o volume no docker-compose.yml e rode: make restart' volume_mounted

ui_section 'AWS CLI'
check aws.endpoint      'AWS_ENDPOINT_URL aponta para o Floci' \
  'confira o .env (AWS_ENDPOINT_URL=http://localhost:4566)' aws_endpoint_set
check aws.config        'aws/config encontrado' \
  'confira se existe o arquivo aws/config no repositório' aws_config_file
check aws.pathstyle     'S3 em path-style' \
  'confira "addressing_style = path" em aws/config' aws_path_style
check s3.roundtrip      'S3 funciona (criar, enviar, baixar, comparar)' \
  'rode: make test e leia a mensagem de erro' s3_roundtrip

# ---- Resultado -------------------------------------------------------------
# SECONDS é uma variável do bash que conta os segundos desde o início do script.

PASSED=$((TOTAL - FAILED))
printf '\n'
if [ "$FAILED" -eq 0 ]; then
  printf '%sResultado: %d de %d verificações passaram, em %ds%s\n' \
    "$C_GREEN$C_BOLD" "$PASSED" "$TOTAL" "$SECONDS" "$C_RESET"
else
  printf '%sResultado: %d de %d verificações passaram, em %ds%s\n' \
    "$C_RED$C_BOLD" "$PASSED" "$TOTAL" "$SECONDS" "$C_RESET"
  exit 1
fi
