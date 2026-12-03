# data-lab

[![Licença: MIT](https://img.shields.io/badge/licen%C3%A7a-MIT-blue.svg)](LICENSE)

Laboratório para estudar e praticar engenharia, análise e ciência de dados. O repositório sobe uma AWS local, com o emulador [Floci](https://github.com/floci-io/floci), usando um único comando. Não precisa de conta na AWS e não tem custo.

Clone em qualquer pasta, rode `make build` e você terá S3, SQS, DynamoDB e outros serviços respondendo em `http://localhost:4566`.

**Neste README:** [Começar](#começar) · [Comandos](#comandos) · [Como funciona](#como-funciona) · [Problemas comuns](#problemas-comuns) · [Próximos passos](#próximos-passos)

## O que você ganha

- **AWS local em Docker**, com os dados guardados em disco. Parar e subir de novo não apaga nada.
- **Comandos curtos** para o dia a dia: `make up`, `make down`, `make status`.
- **Dois testes prontos**: um confere o S3 e outro confere se os dados sobrevivem a uma reinicialização.
- **Diagnóstico completo**: o `make doctor` confere 17 pontos do ambiente depois do build e diz como corrigir o que falhar.
- **Página do Floci** em `http://localhost:4566`, com o endpoint, os serviços disponíveis e exemplos de conexão. O botão **Open Floci UI** abre o console completo.
- **AWS CLI isolada**: o repositório traz a própria configuração e não mexe no seu `~/.aws/config`.
- **Sem caminho fixo**: funciona em qualquer pasta.

## Requisitos

| Ferramenta | Para quê |
| --- | --- |
| Docker, com o daemon ativo | Roda o Floci |
| `make` | Executa os comandos do projeto |
| [`uv`](https://docs.astral.sh/uv/) | Gerencia o ambiente Python |
| `curl` | Confere se o Floci está respondendo |
| AWS CLI | Conversa com o Floci |

O `make build` confere essas ferramentas antes de começar e avisa o que estiver faltando.

> [!NOTE]
> Testado em Windows com WSL. Em Linux e macOS deve funcionar do mesmo jeito, mas ainda não foi testado. No Windows, use um terminal do WSL e ative a integração do Docker Desktop com a sua distribuição. O PowerShell puro não é suportado, porque o Makefile usa bash.

## Começar

**1. Clone o repositório**

```bash
git clone https://github.com/jchrisostomo/data-lab.git
cd data-lab
```

**2. Prepare e suba o ambiente**

```bash
make build
```

Na primeira vez, o `make build` confere o Docker, cria o `.env`, instala as dependências Python, baixa a imagem do Floci e sobe o container. Ele só termina quando o Floci está respondendo.

**3. Confira o ambiente**

```bash
make doctor
```

O `make doctor` roda 17 verificações, em quatro grupos: ferramentas, projeto, Floci e AWS CLI. Cada uma mostra se passou ou falhou, e quando falha aparece a dica de correção logo abaixo. Com tudo certo, a última linha diz que todas as verificações passaram.

**4. Configure o terminal**

```bash
make shell
```

Abre um terminal novo, já com o endereço do Floci, as credenciais de mentira e a configuração da AWS CLI do repositório. Para sair, digite `exit`.

Se preferir configurar o terminal em que você já está, use o `eval`. Ele vale só para esse terminal, então repita em terminais novos.

```bash
eval "$(make -s env)"
```

**5. Experimente**

```bash
aws s3 mb s3://meu-bucket
aws s3 ls
```

**6. Rode os testes**

```bash
make test
make test-persist
```

Cada um imprime uma linha começando com `OK` quando passa.

## Comandos

Rode `make help` para ver a lista completa.

| Comando | O que faz |
| --- | --- |
| `make build` | Primeira vez: confere as ferramentas, prepara tudo e sobe o Floci |
| `make doctor` | Confere o ambiente inteiro (rode depois do build) |
| `make sync` | Instala as dependências Python |
| `make up` | Sobe o Floci e espera ele ficar saudável |
| `make down` | Para o Floci e mantém os dados |
| `make restart` | Reinicia o Floci |
| `make logs` | Acompanha os logs |
| `make status` | Mostra o container e quantos serviços o Floci declara no ar |
| `make env` | Imprime as variáveis de ambiente, para usar com `eval` |
| `make shell` | Abre um terminal já configurado para a AWS local |
| `make test` | Cria um bucket, envia um arquivo, baixa e compara |
| `make test-persist` | Grava um dado, reinicia o Floci e confere se ele continua |
| `make clean` | Remove o container e apaga os dados |

> [!WARNING]
> O `make clean` apaga o volume com todos os dados do Floci. Para só parar o ambiente, use `make down`.

## Como funciona

### Estrutura

```
data-lab/
├── Makefile             comandos do projeto, comentados para estudo
├── docker-compose.yml   container do Floci e volume de dados
├── scripts/             doctor.sh (diagnóstico) e ui.sh (saída visual)
├── aws/config           configuração da AWS CLI usada só neste repositório
├── .env.example         variáveis de ambiente (vira o .env no build)
├── pyproject.toml       projeto Python gerenciado pelo uv
└── src/data_lab/        código Python
```

### Decisões de projeto

| Tema | Como está resolvido |
| --- | --- |
| Persistência | O Floci roda em modo `persistent` e grava no volume Docker `floci-data`. O `make down` mantém o volume. |
| AWS CLI | O Makefile aponta `AWS_CONFIG_FILE` para `aws/config`, que força o S3 em path-style, o que o Floci espera. |
| Caminhos | O caminho do `aws/config` é calculado a cada execução. O repositório pode ficar em qualquer pasta e até ser movido depois. |
| Página do Floci | O próprio Floci serve uma página em `localhost:4566`. O botão **Open Floci UI** cria o console completo, em um container separado e fora do compose. Por isso o `make down` não o remove. |
| Diagnóstico | O `make doctor` termina com erro se alguma verificação falhar. O build e o doctor usam a mesma saída visual (`scripts/ui.sh`). As cores só aparecem em terminal e respeitam a variável `NO_COLOR`. |
| Credenciais | O `.env` usa credenciais de mentira (`test`). O Floci não valida nada. Nunca coloque credenciais reais ali. |

## Problemas comuns

| Sintoma | O que fazer |
| --- | --- |
| `Docker não encontrado` ou `Daemon do Docker inacessível` | Inicie o Docker. No WSL, ative a integração do Docker Desktop com a sua distribuição, em Settings, Resources, WSL integration. |
| `port is already allocated`, porta 4566 em uso | Outro container usa a porta. Veja qual com `docker ps` e pare com `docker stop <nome>`. |
| `'str' object has no attribute 'get'` na AWS CLI | Quase sempre é um `~/.aws/config` com uma configuração aninhada escrita em uma linha só. Rode `make shell` (ou `eval "$(make -s env)"`), e a AWS CLI passa a usar o `aws/config` do repositório no lugar do global. |
| Algo não funciona e não sei o quê | Rode `make doctor`. Ele mostra o que falhou e como corrigir. |
| Os buckets sumiram | Se você rodou `make clean`, o volume foi apagado, e isso é esperado. Fora isso, confira com `make test-persist`. |
| Movi ou renomeei a pasta | Não precisa mudar nada no projeto. Rode o `make shell` de novo, ou o `eval "$(make -s env)"` no terminal. |

## Próximos passos

Este repositório é a base de um laboratório que vai crescer. Entre as ideias planejadas estão um data lake de transações Pix e um data warehouse com dbt. A versão atual cobre apenas o ambiente local.

## Licença

[MIT](LICENSE)
