# =============================================================================
# Makefile do data-lab
#
# Sobe um "mini AWS" local (Floci) com Docker e traz alguns atalhos para
# trabalhar com ele. Se estiver perdido, comece por `make help`.
#
# Como ler este arquivo:
#   alvo: dependências      <- "para fazer o alvo, faça antes as dependências"
#   <TAB>comando             <- o que roda (SEMPRE com TAB, nunca com espaços)
# =============================================================================


# =============================================================================
#  CONFIGURAÇÃO
# =============================================================================

# Por padrão o make usa o sh. Preferi o bash porque uso `seq`, `$$(...)` e
# outras coisas que o bash trata melhor.
SHELL := /bin/bash

# Quem digita só `make` cai no help, em vez de executar algo sem querer.
.DEFAULT_GOAL := help

# Variáveis para não repetir texto. Uso: $(COMPOSE)
# (:= calcula o valor na hora; é a forma mais previsível de usar)
COMPOSE := docker compose
HEALTH_URL := http://localhost:4566/_floci/health

# Carrega o .env no shell da receita:
#   set -a  -> toda variável criada daqui pra frente é exportada
#   . ./.env -> lê o arquivo (o ponto é o mesmo que `source`)
#   set +a  -> desliga o set -a
# Assim o `aws` enxerga endpoint, credenciais e AWS_CONFIG_FILE.
LOAD_ENV := set -a; . ./.env; set +a

# Faz a AWS CLI usar o aws/config deste repo no lugar do ~/.aws/config global.
# O caminho vem de $(CURDIR) (a pasta onde o make foi chamado) e é calculado
# a cada execução. Ele NÃO é gravado em arquivo nenhum, e por isso o repo
# funciona em qualquer pasta, mesmo se você mover ou renomear a pasta depois.
# O `export` entrega a variável a todos os comandos das receitas.
export AWS_CONFIG_FILE := $(CURDIR)/aws/config

# O uv tenta "linkar" os arquivos do cache em vez de copiar, mas isso falha
# quando o repo e o cache ficam em sistemas de arquivos diferentes (é o caso
# do WSL em /mnt/c). Pedir a cópia direto evita o aviso a cada `uv sync`.
export UV_LINK_MODE := copy

# Saída bonita (cores, ✓, ✗). As funções ficam em scripts/ui.sh e são usadas
# pelo build e pelo doctor, para os dois terem a mesma cara.
# Cada linha de receita roda num shell novo, então cada uma precisa carregar
# o arquivo antes. Por isso o UI termina em `;`: ele vem colado antes do
# comando, assim:  $(UI) ui_ok "texto"  vira  . scripts/ui.sh; ui_ok "texto"
UI := . scripts/ui.sh;

# Guarda a hora em que o make começou (em segundos), para o build mostrar
# quanto tempo levou. O := calcula uma vez só, na hora em que o arquivo é lido.
START := $(shell date +%s)

# Alvos que são ações, e não arquivos. Sem isso, se existisse um arquivo
# chamado "test" ou "up" na pasta, o make acharia que já está tudo pronto
# e não rodaria nada.
.PHONY: build doctor help check-tools check-docker env-file sync up down restart logs status env shell test test-persist clean


# =============================================================================
#  COMANDOS PRINCIPAIS
#
#  Depois de clonar o repositório:  make build
#  Depois do build, para conferir:  make doctor
# =============================================================================

# O build prepara e sobe TUDO o que o projeto precisa, em três etapas que
# aparecem na tela com o mesmo nome das seções do `make doctor`:
#   Ferramentas -> confere o que precisa estar instalado
#   Projeto     -> cria o .env e monta o ambiente Python
#   Floci       -> baixa a imagem e sobe o container
# Cada etapa chama o próprio alvo com `$(MAKE)`. O `--no-print-directory` tira
# do make recursivo o aviso "Entering directory", que só atrapalha a leitura.
# Se uma etapa falhar, o build para ali.
# Quando ele termina, o `make doctor` confere se está tudo certo.
build: ## Primeira vez: prepara tudo e sobe o Floci
	@$(UI) ui_title "Build do data-lab"
	@$(UI) ui_section "Ferramentas"
	@$(MAKE) --no-print-directory check-tools
	@$(UI) ui_section "Projeto"
	@$(MAKE) --no-print-directory env-file sync
	@$(UI) ui_section "Floci"
	@$(UI) ui_run "Imagem do Floci baixada" $(COMPOSE) pull
	@$(MAKE) --no-print-directory up
	@$(UI) ui_done "Pronto em $$(( $$(date +%s) - $(START) ))s" \
	  "make doctor   confere se está tudo certo" \
	  "make shell    abre um terminal com a AWS local configurada"

# Confere se o ambiente está 100% depois do `make build`. A lógica fica em
# scripts/doctor.sh, que é um arquivo à parte porque são muitas verificações.
# O make entrega ao script os valores que ele precisa (as variáveis do make
# não chegam ao shell sozinhas, só as que levam `export`).
doctor: ## Confere se o ambiente está 100% (rode depois do build)
	@COMPOSE='$(COMPOSE)' HEALTH_URL='$(HEALTH_URL)' MAKE_CMD='$(MAKE)' bash scripts/doctor.sh


# =============================================================================
#  OUTROS COMANDOS
#
#  Daqui para baixo ficam os comandos de apoio ao build e os do dia a dia.
# =============================================================================

# Este alvo lê o próprio Makefile e lista todo alvo que tem "## descrição".
# Por isso a documentação fica do lado do comando: ao criar um alvo novo,
# basta escrever o ## na linha dele.
#
# Passo a passo:
#   grep -E '^[a-zA-Z_-]+:.*?## '
#       pega só as linhas que começam com um nome de alvo (letras, _ ou -),
#       seguido de ":", e que tenham "## " em algum ponto depois.
#   awk 'BEGIN{FS=":.*?## "} ...'
#       corta cada linha nesse separador: o campo 1 vira o nome do alvo
#       e o campo 2, a descrição.
#   printf "  make %-14s %s\n"
#       escreve em colunas; o %-14s reserva 14 caracteres para o nome.
#   $$1 e $$2 levam dois $ porque o make consome um deles.
help: ## Lista os comandos
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*?## "}{printf "  make %-14s %s\n",$$1,$$2}'


# =============================================================================
#  PREPARAÇÃO DO AMBIENTE (apoio ao build)
# =============================================================================

# Alvo interno: confere tudo o que precisa estar instalado ANTES de começar,
# para o build não falhar no meio do caminho. O check-docker roda primeiro
# (é dependência) e cuida do Docker. O resto é conferido aqui.
check-tools: check-docker
	@$(UI) ui_ok "Docker (daemon respondendo)"
	@$(UI) ui_need uv "uv" "instale: https://docs.astral.sh/uv/"
	@$(UI) ui_need aws "AWS CLI" "instale: https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html"
	@$(UI) ui_need curl "curl" "instale com: sudo apt install curl"

# Alvo interno (sem ##, então não aparece no help): serve de dependência.
# Padrão: `comando || { mensagem; exit 1; }` = se o comando falhar, explica
# o problema e para tudo com erro. Os `$(UI)` carregam as funções de saída
# para mostrar a mensagem com ✗ e a dica.
#   command -v docker  -> o programa existe?
#   docker info        -> o daemon responde? (2>&1 junta erro e saída)
check-docker:
	@command -v docker >/dev/null || { $(UI) ui_fail "Docker não encontrado"; ui_hint "instale o Docker (no WSL, ative a integração do Docker Desktop)"; exit 1; }
	@docker info >/dev/null 2>&1 || { $(UI) ui_fail "Daemon do Docker inacessível"; ui_hint "inicie o Docker Desktop e tente de novo"; exit 1; }

# Aqui o alvo é um arquivo de verdade: o make só roda a receita se o .env
# NÃO existir. Por isso o `make build` nunca sobrescreve um .env editado.
# O .env é só uma cópia do exemplo, sem caminho nenhum dentro.
.env:
	@cp .env.example .env

# Alvo interno: existe só para o build mostrar uma linha ✓ para o .env, tenha
# ele sido criado agora ou já existisse. Depende do .env, que cria se faltar.
env-file: .env
	@$(UI) ui_ok ".env pronto (credenciais de mentira para o Floci)"

sync: ## Instala as dependências Python (uv)
	@command -v uv >/dev/null || { $(UI) ui_fail "uv não encontrado"; ui_hint "instale: https://docs.astral.sh/uv/"; exit 1; }
	@$(UI) ui_run "Ambiente Python montado (uv sync)" uv sync


# =============================================================================
#  DIA A DIA: LIGAR, DESLIGAR, OBSERVAR
# =============================================================================

# Sobe o container e espera o Floci responder de verdade (subir o container
# não significa que o serviço já está pronto).
#   ui_run   -> roda o `docker compose up -d` em silêncio e mostra ✓ ou ✗
#   ui_wait  -> tenta o curl uma vez por segundo, até 60 vezes
#   curl -f  -> falha se o servidor devolver erro HTTP
#   curl -sS -> silencioso, mas ainda mostra erros
# Se o prazo acabar, o `|| { ...; exit 1; }` mostra os últimos logs e sai com
# erro.
up: check-docker .env ## Sobe o Floci e espera ficar saudável
	@$(UI) ui_run "Container do Floci iniciado" $(COMPOSE) up -d
	@$(UI) ui_wait "Floci respondendo em http://localhost:4566" 60 curl -fsS $(HEALTH_URL) || { $(COMPOSE) logs --tail=50; exit 1; }

down: ## Para o Floci (mantém os dados)
	$(COMPOSE) down

# Sem corpo: só encadeia dois alvos, na ordem (down e depois up).
restart: down up ## Reinicia

logs: ## Acompanha os logs
	$(COMPOSE) logs -f floci

# Mostra o container e quantos serviços o Floci declara no ar.
#   --format 'table ...' -> o Docker aceita um template: só nome e status
#   grep -o '"running"'  -> imprime cada ocorrência da palavra, uma por linha
#   wc -l                -> conta as linhas, ou seja, os serviços
#   xargs echo "..."     -> cola o número no fim do texto
status: ## Mostra o estado do Floci
	@$(COMPOSE) ps --format 'table {{.Name}}\t{{.Status}}'
	@curl -sf $(HEALTH_URL) | grep -o '"running"' | wc -l | xargs echo "Serviços no ar:"

# Imprime comandos "export" para configurar o terminal. Primeiro, o que vem
# do .env.example, passando por três filtros do sed:
#   /^#/d          -> apaga linhas que começam com # (comentários)
#   /^$$/d         -> apaga linhas vazias (^ começo, $ fim da linha;
#                     o $ aparece duplicado por causa do make)
#   s/^/export /   -> põe "export " no começo de cada linha
# Depois, o caminho do aws/config, calculado agora com $(CURDIR).
# O %q do printf protege o caminho (espaços, & e aspas) para o eval não
# quebrar em pastas com nomes esquisitos.
# Uso: eval "$(make -s env)"
env: ## Imprime as variáveis de ambiente (use: eval $$(make -s env))
	@sed -e '/^#/d' -e '/^$$/d' -e 's/^/export /' .env.example
	@printf 'export AWS_CONFIG_FILE=%q\n' '$(CURDIR)/aws/config'

# Alternativa ao `eval`: abre um terminal novo, já configurado para a AWS local.
# Para sair, digite `exit`. O terminal onde você rodou o make não muda.
#   $(LOAD_ENV)                      -> carrega o .env (endpoint e credenciais)
#   unset MAKELEVEL MAKEFLAGS MFLAGS -> o make passa essas variáveis adiante,
#                                       e sem o unset, um `make` rodado dentro
#                                       do terminal novo imprimiria "Entering
#                                       directory" como se fosse um sub-make.
#   || true                          -> se o último comando antes do `exit`
#                                       tiver falhado, o make não reclama.
# O AWS_CONFIG_FILE já chega aqui porque o `export` lá de cima o entrega.
shell: ## Abre um terminal com a AWS local já configurada (saia com exit)
	@$(LOAD_ENV); \
	echo "Terminal com a AWS local configurada. Digite exit para sair."; \
	unset MAKELEVEL MAKEFLAGS MFLAGS; \
	$(SHELL) || true


# =============================================================================
#  TESTES
# =============================================================================

# Teste de fumaça: cria um bucket, sobe um arquivo, baixa de volta e compara.
#
# Pontos que merecem atenção:
#   B=data-lab-test-$$$$   -> $$$$ chega ao shell como $$, que é o número do
#                             processo (PID); dá um nome único ao bucket.
#   T=$$(mktemp -d)        -> pasta temporária só para este teste.
#   cmp A B                -> compara os arquivos byte a byte; falha se diferirem.
#   R=$$?                  -> guarda o resultado do teste ANTES da limpeza,
#                             senão o rb/rm mascarariam uma falha.
#   exit $$R               -> devolve o resultado original no fim.
# A limpeza (rb --force e rm -rf) roda de qualquer jeito, passando ou não.
test: ## Teste de fumaça: cria bucket, envia, baixa e compara um arquivo
	@command -v aws >/dev/null || { echo "AWS CLI não encontrada."; exit 1; }
	@curl -fsS $(HEALTH_URL) >/dev/null || { echo "Floci não está rodando. Rode: make up"; exit 1; }
	@$(LOAD_ENV); \
	B=data-lab-test-$$$$; T=$$(mktemp -d); \
	echo "ola data-lab" > $$T/in.txt; \
	aws s3 mb s3://$$B >/dev/null && \
	aws s3 cp $$T/in.txt s3://$$B/in.txt >/dev/null && \
	aws s3 cp s3://$$B/in.txt $$T/out.txt >/dev/null && \
	cmp $$T/in.txt $$T/out.txt && echo "OK: S3 (criar, enviar, baixar)"; \
	R=$$?; \
	aws s3 rb s3://$$B --force >/dev/null 2>&1; rm -rf $$T; \
	exit $$R

# Teste de persistência: grava, reinicia o Floci e vê se o dado continua lá.
# Foi ele que pegou o problema de o Floci estar em modo "memory".
#   aws s3 cp - destino  -> o "-" lê o conteúdo da entrada padrão (o echo)
#   || true              -> se o bucket já existir, tudo bem, segue em frente
#   --no-print-directory -> evita o "Entering directory" do make recursivo
test-persist: ## Teste de persistência: grava, reinicia e confere se os dados continuam
	@$(LOAD_ENV); \
	B=data-lab-persist; \
	aws s3 mb s3://$$B >/dev/null 2>&1 || true; \
	echo "persistente" | aws s3 cp - s3://$$B/p.txt >/dev/null && \
	$(MAKE) --no-print-directory restart >/dev/null && \
	aws s3 ls s3://$$B/p.txt >/dev/null && echo "OK: dados sobreviveram ao restart"; \
	R=$$?; \
	aws s3 rb s3://$$B --force >/dev/null 2>&1; \
	exit $$R


# =============================================================================
#  LIMPEZA
# =============================================================================

# Cuidado: o -v apaga também o volume, ou seja, TODOS os dados do Floci.
clean: ## Remove container e volume de dados
	$(COMPOSE) down -v
