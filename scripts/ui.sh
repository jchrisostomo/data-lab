#!/usr/bin/env bash
# =============================================================================
# Saída visual do data-lab. Não é para rodar: é uma biblioteca.
# Quem quiser usar faz:  . scripts/ui.sh
#
# O make build e o make doctor usam estas mesmas funções, para os dois terem
# a mesma cara (seções, símbolos, cores).
# =============================================================================

# ---- Cores e símbolos -------------------------------------------------------

# [ -t 1 ] é verdadeiro quando a saída é um terminal (e não um arquivo ou um
# pipe). Só pintamos nesse caso, e respeitamos a convenção NO_COLOR
# (https://no-color.org), que desliga as cores quando a variável existe.
IS_TTY=0
[ -t 1 ] && IS_TTY=1

if [ "$IS_TTY" = 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_RESET=$'\033[0m'
  C_BOLD=$'\033[1m'
  C_DIM=$'\033[2m'
  C_RED=$'\033[31m'
  C_GREEN=$'\033[32m'
  C_CYAN=$'\033[36m'
else
  C_RESET='' C_BOLD='' C_DIM='' C_RED='' C_GREEN='' C_CYAN=''
fi

# Em terminais muito simples (TERM=dumb), troca os símbolos por ASCII.
if [ "${TERM:-}" = "dumb" ]; then
  SYM_OK='+' SYM_FAIL='x' SYM_HINT='->' SYM_WAIT='...'
else
  SYM_OK='✓' SYM_FAIL='✗' SYM_HINT='↳' SYM_WAIT='…'
fi

# ---- Blocos de texto --------------------------------------------------------

# ui_title "Título" ["linha de contexto em cinza"]
ui_title() {
  printf '%s%s%s\n' "$C_BOLD" "$1" "$C_RESET"
  if [ -n "${2:-}" ]; then
    printf '%s%s%s\n' "$C_DIM" "$2" "$C_RESET"
  fi
}

ui_section() {
  printf '\n%s%s%s\n' "$C_BOLD$C_CYAN" "$1" "$C_RESET"
}

ui_ok()   { printf '  %s%s%s %s\n' "$C_GREEN" "$SYM_OK" "$C_RESET" "$1"; }
ui_fail() { printf '  %s%s%s %s\n' "$C_RED" "$SYM_FAIL" "$C_RESET" "$1"; }

# Linha de dica, em cinza e recuada (aparece embaixo de uma falha).
ui_hint() { printf '      %s%s %s%s\n' "$C_DIM" "$SYM_HINT" "$1" "$C_RESET"; }

# Linha final de sucesso, em verde, seguida de dicas opcionais em cinza.
# ui_done "Pronto em 14s" "make doctor   confere o ambiente" ...
ui_done() {
  printf '\n%s%s%s\n' "$C_GREEN$C_BOLD" "$1" "$C_RESET"
  shift
  local line
  for line in "$@"; do
    printf '  %s%s%s\n' "$C_DIM" "$line" "$C_RESET"
  done
}

# ---- Passos que levam tempo -------------------------------------------------

# Mostra "… texto" enquanto algo roda e apaga a linha quando termina.
# Só faz isso em terminal. Em arquivo ou pipe, não imprime nada.
#   \r        -> volta o cursor ao começo da linha
#   \033[K    -> apaga da posição do cursor até o fim da linha
ui_pending() {
  [ "$IS_TTY" = 1 ] && printf '  %s%s %s%s' "$C_DIM" "$SYM_WAIT" "$1" "$C_RESET"
  return 0
}
ui_clear() {
  [ "$IS_TTY" = 1 ] && printf '\r\033[K'
  return 0
}

# ui_run "descrição" comando [argumentos...]
# Roda o comando em silêncio. Se der certo, mostra ✓. Se falhar, mostra ✗ e as
# últimas linhas da saída dele, e devolve o mesmo código de erro do comando.
ui_run() {
  local desc="$1" log status
  shift
  log=$(mktemp)
  ui_pending "$desc"
  if "$@" >"$log" 2>&1; then
    ui_clear
    ui_ok "$desc"
    rm -f "$log"
  else
    status=$?
    ui_clear
    ui_fail "$desc (falhou)"
    tail -n 15 "$log" | sed "s/^/      ${C_DIM}/; s/\$/${C_RESET}/"
    rm -f "$log"
    return "$status"
  fi
}

# ui_wait "descrição" TENTATIVAS comando [argumentos...]
# Repete o comando, uma vez por segundo, até ele dar certo ou acabar o prazo.
ui_wait() {
  local desc="$1" tries="$2" i
  shift 2
  ui_pending "$desc"
  for i in $(seq 1 "$tries"); do
    if "$@" >/dev/null 2>&1; then
      ui_clear
      ui_ok "$desc"
      return 0
    fi
    sleep 1
  done
  ui_clear
  ui_fail "$desc (tempo esgotado)"
  return 1
}

# ui_need comando "Nome" "como instalar"
# Confere se um programa está instalado. Mostra ✓, ou ✗ com a dica.
ui_need() {
  if command -v "$1" >/dev/null 2>&1; then
    ui_ok "$2"
  else
    ui_fail "$2 não encontrado"
    ui_hint "$3"
    return 1
  fi
}
