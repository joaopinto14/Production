# Production 2.0.5 | Revisão técnica local

## Revalidação após correções

O diagnóstico abaixo é histórico. A revisão seguinte foi feita com as imagens locais `production-fix-01a29fff`, sem publicação. As alterações mantêm a opção EXTRA_PACKAGES. Para arranques sem rede, usar a imagem derivada documentada no README. Ativar a instalação no arranque continua a exigir acesso aos repositórios e permissões de preparação.

| Problema inicial | Correção e validação |
|---|---|
| Entrega incompleta | tests/startup-packages.py adicionado ao índice. A validação estática passou com 95 testes Python. |
| Instalação opcional | Testes reais de UID/GID, Tini e argumentos, falha APK sem rede, recusa sem privilégios e instalação de curl e git em Generic e Laravel 8.5. |
| Respostas Laravel | cURL lê o estado e o corpo do mesmo pedido. Verifica a mensagem JSON pública e recusa detalhes internos. Laravel 13.49.0 passou em PHP 8.3, 8.4 e 8.5. A primeira transferência do Composer expirou na rede bridge. A repetição usou COMPOSER_NETWORK=host. |
| OPcache | Verificação do estado ativo em FPM e comparação exata. A aplicação PHP real passou nas três versões. Ensaios negativos isolados rejeitaram no-opcache, corpo vazio, trace e marcador interno. |
| Limite PHP e raiz | Verificação do limite efetivo antes do comando, inversão das substituições e teste do caminho literal por HTTP e nginx -T. |
| Rastreabilidade | Build local automático identifica alterações nas fontes da imagem. O exemplo de publicação usa VERSION e as entradas antigas do changelog deixam de ficar marcadas como Unreleased na atualização mensal. |

A suíte rápida, o contrato de publicação e os dez ciclos de reinício passaram. A construção sem cache passou nas seis imagens locais e nos doze alvos de plataforma do Buildx. Os seis relatórios Trivy em candidate-reports/fix-01a29fff não registaram vulnerabilidades nos pacotes analisados. Excluem a aplicação montada e pacotes instalados depois da construção. As provas de execução são de AMD64. A publicação continua dependente dos testes nativos em ARM64 e das verificações dos artefactos assinados.

A suíte completa terminou com código 0 em 1012 segundos. Os 12 cenários web e CLI criaram 2400 órfãos sem zombies persistentes. Passaram os limites de tamanho, uploads, permissões, sinais e concorrência. O teste de logs confirmou que o caminho original foi preservado e os marcadores de consulta e Referer foram excluídos. As etapas de test-release.sh foram executadas separadamente sobre as mesmas imagens.

## Diagnóstico original antes das correções

**Decisão recomendada** — corrigir as duas verificações que aceitam resultados incorretos, incluir o teste novo e repetir a validação em CI antes de publicar 2.0.5. A evidência local cobre a árvore de trabalho, incluindo alterações por registar. Não permite certificar uma imagem publicada.

Base da revisão em `dev`, HEAD `d1b78003675c`. Versão lida de `VERSION`. As referências de linhas correspondem a esta cópia. O âmbito é a distribuição Docker de PHP, Nginx e PHP-FPM. A aplicação, os dados, as dependências Composer do consumidor e a infraestrutura de produção são externos.

## 1. O que requer decisão

| Prioridade | Evidência | Efeito e ação proposta |
|---|---|---|
| Antes de publicar | tests/real-laravel.sh:219–223 | O cliente descarta o corpo do erro HTTP 500 no ensaio controlado. A prova de confidencialidade fica inconclusiva. Ver secção 7. |
| Antes de publicar | tests/real-generic.sh:37,96 | A verificação de OPcache aceita o resultado negativo. Comparar campos completos. |
| Configuração | entrypoint/entrypoint.sh:45,88 | PHP_MEMORY_LIMIT=1 passou a validação, mas o PHP conservou 128M. Verificar o valor efetivo. |
| Antes de integrar | `tests/static.sh` chama `tests/startup-packages.py`, assinalado com `??` no Git | Um commit apenas dos ficheiros já controlados falharia num checkout limpo. Incluir o teste e confirmar que o ficheiro existe no commit que a CI recebe. O HEAD anterior por si só não tem esta dependência. |
| Antes de divulgar a instalação no arranque | `entrypoint/production.sh:11–44`, `tests/startup-packages.py:11–34` | Os cinco testes substituem id, apk, su-exec e Tini. Mesmo se a imagem deixar de incluir su-exec, estes testes podem passar. Automatizar a execução real descrita na secção 3. |
| Antes de atualizar serviços com utilizador personalizado | `entrypoint/production.sh:39–44` | Com UID 0 a aplicação passa a www mesmo sem pacotes. É uma alteração face ao lançador anterior. Rever montagens e tarefas de manutenção, incluindo comandos CLI que esperavam escrever como root. Um UID arbitrário diferente de zero é preservado e precisa de acesso a /run/production. |
| Operação | `nginx/nginx.conf` no bloco log_format, `tests/logging.sh` | $request inclui a consulta e $http_referer pode incluí-la também. escape=json garante formatação, sem ocultar valores. Para aplicações com URLs assinados, usar método, caminho sem consulta e protocolo, rever o referer e testar a ausência de um marcador sintético nos logs. |
| Correção localizada | `entrypoint/entrypoint.sh:95–105` | A segunda substituição sed altera um DOCUMENT_ROOT válido que contenha __UPLOAD_MAX_SIZE__. Substituir primeiro o limite, cujo alfabeto já é restrito, e por último a raiz. Testar a raiz gerada por igualdade. |
| Higiene de versões | `CHANGELOG.md:5,20`, `docs/RELEASING.md:148–157` | 2.0.4 e 2.0.5 estão ambas como Unreleased, embora exista a tag local v2.0.4. Confirmar o estado remoto antes de datar. Os comandos manuais usam 2.0.4 e o teste de versão falharia em 2.0.5. Usar uma única variável validada e identificar exemplos históricos. |

A árvore inicial continha modificações em CHANGELOG.md, Dockerfile, README.md, RELEASE.md, entrypoint/production.sh e tests/static.sh, além do teste novo. A função EXTRA_PACKAGES faz parte destas alterações. Os atalhos Laravel e o healthcheck por modo já fazem parte de HEAD. Não inferir a disponibilidade de uma tag remota a partir dos exemplos do README.

## 2. Arquitetura e contratos

| Camada | Comportamento observado no código | Consequência para o consumidor |
|---|---|---|
| Construção | Dockerfile:4–90 e docker-bake.hcl combinam Alpine 3.24 por digest, três versões PHP e duas variantes. apk upgrade e apk add consultam os repositórios na construção sem cache. | O digest da base fixa o ponto inicial. Uma reconstrução posterior pode obter pacotes diferentes. Conservar o digest do resultado e o inventário por plataforma. |
| Extensões | Generic inclui FPM, ctype, curl, fileinfo, mbstring, OpenSSL, PDO, Phar, session, tokenizer e XML. Laravel acrescenta bcmath, DOM, intl, pcntl, drivers PDO MySQL/PostgreSQL/SQLite, Redis e ZIP. O pacote OPcache separado é condicionado a 8.3 e 8.4. | PDO por si só não garante um driver. Verificar os requisitos do composer.lock na imagem final, incluindo extensões de terceiros. |
| Isolamento | .dockerignore permite explicitamente os dez ficheiros de runtime e o Dockerfile. USER www, UID/GID 10001 configuráveis no build. Porta 8080. | O código da aplicação é fornecido separadamente. Ao mudar os IDs, alinhar proprietários dos volumes e tmpfs. |
| Arranque | production → su-exec se necessário → tini -s → entrypoint.sh → exec do comando. O script aplica umask 027, prepara diretórios e escreve INI, modo e PID. | Mesmo CLI precisa de armazenamento gravável em /run/production. Substituir o entrypoint elimina esta preparação. |
| Web | production-runtime supervisiona Nginx e FPM em primeiro plano. Socket Unix em /run/production/php, permissões 0660. | O arranque dos dois serviços é assíncrono. Aguardar /readyz para encaminhar tráfego. |
| CLI | scheduler e queue executam schedule:work e queue:work. artisan preserva os argumentos seguintes. A variante e o ficheiro artisan são verificados no diretório de trabalho. | Para tarefas únicas, observar o código de saída. Para serviços, medir idade do último trabalho e atraso da fila. |

### HTTP e configuração

Generic usa /var/www/html e permite a execução de ficheiros .php existentes. Montar apenas a árvore pública ou configurar DOCUMENT_ROOT. Laravel começa em /var/www/html/public e encaminha para index.php com realpath_root. Ambas as variantes recusam caminhos ocultos salvo a exceção .well-known e têm regras para sufixos PHP. Os cabeçalhos SAMEORIGIN, nosniff e Referrer-Policy estão nos dois modelos. Rever ambos em conjunto sempre que mudar as regras comuns.

A ordem de leitura do PHP é a configuração da distribuição, a configuração da imagem e o INI gerado no arranque. A validação rejeita quebras de linha e restringe a sintaxe dos tamanhos. No ensaio isolado, PHP_MEMORY_LIMIT=1 e 000 passaram a validação do shell. Isso não demonstra que o PHP aceite o valor efetivo. Para limites críticos, comparar ini_get no CLI e numa requisição FPM e inspecionar avisos de arranque.

**Reprodução da colisão de marcadores.** Executei a parte de preparação do script com escrita redirecionada para uma pasta temporária, o modelo Generic original e um subdiretório existente chamado `__UPLOAD_MAX_SIZE__`. Com o valor predefinido, a diretiva produzida terminou em `/8M;`. O teste de existência tinha verificado outro caminho. A reprodução foi feita na geração do ficheiro, sem enviar tráfego para essa raiz. É um caso pouco frequente.

### Saúde, saturação e encerramento

- /healthz responde no Nginx. /readyz pede o ping ao mesmo pool FPM da aplicação. O teste HTTP retira o socket e espera 200 no primeiro e 502 no segundo. Nenhum destes pedidos exige que o framework arranque ou que a base de dados esteja disponível.
- O healthcheck web usa wget com 2 s e descarta o corpo. Docker define intervalo de 30 s, timeout de 3 s, período inicial de 5 s e três falhas. O teste de contrato também compara o corpo com ready. Se cinco pedidos longos ocuparem todo o pool, medir a latência do ping antes de atribuir a falha a um processo morto.
- Em CLI, o PID deve existir e não estar nos estados Z, X ou x. Um processo bloqueado pode continuar vivo. O modo depende de ficheiros próprios de cada contentor. Evitar partilhar /run/production entre réplicas.
- runtime.sh consulta os dois filhos aproximadamente uma vez por segundo. Uma saída inesperada leva à paragem do outro e código 1. TERM, INT e QUIT iniciam a drenagem do Nginx e só depois do FPM, com um único prazo de 1 a 300 s, por omissão 30. O script sinaliza falha se forçar o encerramento.
- Os limites de leitura FastCGI e terminação FPM de 300 s não reservam 300 s durante um deploy. Para o prazo habitual de 30 s, o README propõe 40 s no orquestrador. Para pedidos longos, testar um deploy com tráfego realista. Workers CLI seguem a semântica de sinais do próprio comando.

## 3. Instalação opcional de pacotes

O lançador desativa globbing num subshell, separa nomes por espaços em branco, restringe os caracteres, passa -- ao apk e preserva os argumentos da aplicação. Uma falha interrompe a sequência. A condição verifica UID 0, embora a mensagem sugira também GID 0. A validação é lexical. Não confirma a compatibilidade das extensões com o PHP selecionado.

**Ensaio real em linux/amd64, Generic 8.5** — um contentor temporário com user 0:0 e EXTRA_PACKAGES igual a `curl git` instalou curl 8.23.0-r0, libexpat 2.11.0-r0, git 2.54.1-r0 e git-init-template. O comando de aplicação mostrou UID e GID 10001, curl 8.23.0, Git 2.54.1 e PHP 8.5.12. Outro contentor sem rede validou o modelo Nginx com 1G por nginx -t. Isto confirma a sintaxe, sem transferir 1 GiB.

| Caso para CI | Critério de aceitação |
|---|---|
| Arranque normal sem rede | Sem APK de arranque, comando como www, funcionamento com raiz só de leitura e tmpfs adequados. |
| UID 0 sem pacotes | Comando como www com os argumentos e código de saída intactos. Executar sem rede para separar a mudança de identidade da instalação. |
| Pacote real em Generic e Laravel | Binário disponível, utilizador final www, Tini presente e serviço saudável. Registar versões e separar este teste dependente de rede. |
| UID não privilegiado com pacotes e erro real de APK | Saída diferente de zero, marcador do comando da aplicação ausente. |
| Reinício e TERM durante preparação | Observar o tempo até à saída e o estado do arranque seguinte. A instalação ocorre antes de Tini e dos traps de runtime.sh. |

O comando apk volta a correr a cada arranque com a variável definida. Rede, tempo de instalação e permissões passam a integrar o caminho de arranque. O resultado adicional fica fora do inventário da imagem publicada. Para dependências permanentes, construir uma imagem derivada, repor USER www e validar a imagem derivada. Manter a opção de arranque para casos em que se aceita expressamente essa dependência operacional.

## 4. Capacidade, dados e observabilidade

| Parâmetro | Leitura operacional | Medição recomendada |
|---|---|---|
| 1 worker Nginx, 1024 ligações, 5 filhos FPM máximos | A capacidade dinâmica é limitada pelo trabalho PHP. As ligações incluem ligações a montante. O número de ligações não equivale a pedidos PHP simultâneos. | Separar tráfego estático e dinâmico. Medir a latência p50, p95 e p99, erros e tempo de espera por um processo livre, com 1, 5, 10 e 50 clientes. |
| FPM dinâmico, começa com 1 filho, mantém 1–2 livres e recicla aos 500 pedidos | O primeiro pico pode pagar o custo de criar processos. | Comparar arranque a frio, carga estabilizada e reciclagem. |
| 128M por execução PHP, OPcache 128 MiB | Cinco execuções perto do limite representam cerca de 640 MiB de alocações sujeitas ao limite. Não é uma previsão de RSS. Incluem-se ainda memória nativa, segmentos partilhados, Nginx e armazenamento temporário. | Medir o pico de memória do contentor e a memória privada por filho. Evitar somar a mesma área partilhada cinco vezes. |
| UPLOAD_MAX_SIZE=8M para corpo HTTP, POST e ficheiro | Um ficheiro de exatamente 8 MiB num multipart pode exceder o teto do pedido. Com cinco corpos de 32 MiB, o volume bruto é 160 MiB. | Medir separadamente /run/production e /tmp. O Nginx pode guardar o corpo e o PHP criar outro temporário. Testar também com clientes lentos e pouco espaço livre. |
| OPcache valida timestamps a cada 2 s, desativado em CLI | Uma troca de ficheiros em execução pode não ser observada de imediato. Um worker Laravel de longa duração mantém o estado da aplicação. | Fazer a troca de réplicas e testar a conclusão de jobs durante o deploy. |

O teste de concorrência em tests/concurrency.sh lança 50 pedidos por variante com usleep de 25 ms e compara respostas. Confirma integridade funcional sob esse padrão. Não mede throughput sustentável, SLO ou comportamento com SQL e Redis. tests/security.sh cobre um upload de 17 MiB e permissões de storage e bootstrap/cache. A capacidade concorrente requer outro ensaio.

Para observabilidade, distinguir logs de acesso JSON em stdout das mensagens textuais de arranque e dos logs PHP/FPM em stderr. A suite de logging valida uma linha JSON e uma mensagem PHP. Complementar com tempo a montante, identificador de correlação gerado numa camada confiável e contagem de terminações forçadas. Definir retenção e campos necessários antes de centralizar os logs.

## 5. Da alteração à publicação

1. **CI** — .github/workflows/ci.yml usa checkout sem credenciais persistentes, build sem cache com revisão completa, validate-candidate.py em amd64 e inventário da imagem testada. O build multiplataforma é um trabalho separado. O teste local com cache não substitui estas etapas.
2. **Candidatos** — scripts/release-candidates.py identifica seis índices e verifica sete etiquetas versionadas, incluindo a forma abreviada Generic 8.5. Tenta recuperar os índices existentes e impede a reconstrução de uma versão parcialmente publicada quando faltam fontes para retomar.
3. **Prova por arquitetura** — release.yml separa amd64 e arm64. validate-candidate.py compara os identificadores das imagens, plataforma, versão e revisão, e guarda os resultados e hashes dos logs. As suites exigidas incluem test-all, release-contract, real-generic, real-laravel e restart-stability.
4. **Inventário** — check-candidates.py confere a versão do Trivy, a data do relatório e a lista de pacotes. A condição de bloqueio inspecionada seleciona severidade HIGH ou CRITICAL com FixedVersion preenchida. Um resultado aceite por esta política pode incluir entradas sem correção disponível. Acompanhar essas entradas num relatório separado com responsável e data de revisão.
5. **Assinatura e promoção** — release.yml assina por digest e executa verify-signature.py com identidade e emissor. O script repete apenas a ausência temporária da assinatura. O workflow guarda evidências antes de mover as etiquetas. promote-release.py verifica os dois conjuntos de evidência, faz uma pré-verificação de conflitos e confirma o digest após cada escrita. A política numérica ignora pré-lançamentos na escolha dos aliases.
6. **Interrupções** — a atualização de várias etiquetas é sequencial. Uma interrupção pode deixar algumas atualizadas. Preservar release-metadata.json, o diário de promoção e os índices originais. Comparar o estado de cada etiqueta antes de retomar. Para rollback da aplicação, usar o digest anteriormente aprovado.
7. **Manutenção mensal** — monthly.yml agenda a execução no primeiro dia do mês à meia-noite de Lisboa em main. Simulei em memória monthly_files para o período 2027-01 usando 2.0.5. Foram gerados oito conteúdos para 2.0.6, sem escrever versões, abrir PR ou executar o workflow. A função acrescenta outra entrada Unreleased e preserva as anteriores. A substituição global no README pode também atualizar exemplos históricos. Restringir a substituição às referências da versão corrente.

### Manutenção do repositório

No início havia 199 ficheiros controlados, dos quais 116 sob reports/. O diretório ocupava cerca de 12 MiB no disco local. Estes relatórios históricos não entram na imagem. Um índice por versão, arquitetura, revisão e tipo de evidência reduziria o risco de confundir resultados antigos com a validação corrente. Conservar no Git as sínteses e aplicar uma política de retenção explícita aos artefactos volumosos.

Contagem local antes deste relatório, incluindo o teste por registar, por ficheiros diretamente em cada diretório.

| Diretório | Ficheiros | Linhas |
|---|---:|---:|
| entrypoint | 4 | 309 |
| nginx | 3 | 206 |
| php | 3 | 52 |
| scripts | 13 | 1527 |
| tests | 42 | 3618 |
| .github/workflows | 3 | 512 |

A lógica de entrega em Python e YAML supera em volume o arranque e a configuração. Para reduzir divergências, validar em teste que Docker Bake, os alvos de candidatos, a matriz de testes e as etiquetas esperadas descrevem o mesmo conjunto. Manter as verificações independentes de resultados. A contagem de linhas não mede cobertura.

## 6. Evidência da execução local

Ambiente Linux amd64, Docker Engine 29.10.2. As duas suítes usaram IMAGE_NAME=production-review-01a29fff e PYTHONDONTWRITEBYTECODE=1. A construção completa atribuiu VCS_REF=d1b78003675c às imagens apesar das alterações locais. É um exemplo concreto de por que uma etiqueta de revisão curta não basta para reproduzir o conteúdo. Recomenda-se indicar explicitamente a árvore modificada nos builds locais. Para publicação, usar o commit completo de um checkout limpo.

- `git diff --check` passou. A verificação simples de destinos de ligações Markdown locais na raiz e em docs não encontrou ficheiros em falta. Não verificou âncoras nem destinos remotos.
- `tests/test-fast.sh` terminou com código 0. Incluiu validação estática e builds inválidos, contratos e arranque das duas imagens PHP 8.5, configuração, serviços Laravel e HTTP.
- Na fase estática, os dez programas Python comunicaram 94 testes no total por passagem, incluindo os cinco de startup-packages. A repetição da fase nas duas suites não duplica a cobertura.
- `tests/test-all.sh` terminou com código 0 em **513 segundos**. O nome da suite refere-se aos testes locais. O processo de release exige verificações adicionais.

| Etapa | Âmbito local | Segundos |
|---|---|---:|
| Estática e builds negativos | Repositório, contexto e argumentos | 9 |
| Build | Seis imagens | 37 |
| Contratos | Seis imagens, metadados, módulos, UID/GID e Phar | 86 |
| Smoke | Seis imagens, resposta e encerramento | 67 |
| Configuração | Generic 8.5 | 16 |
| Serviços e saúde CLI | Laravel 8.3, 8.4 e 8.5 | 57 |
| HTTP aprofundado | Ambas 8.5 | 19 |
| Concorrência | Ambas 8.5 | 16 |
| Logs | Generic 8.5 | 9 |
| Falhas e sinais | Generic 8.5, incluindo pedido ativo e prazo excedido | 66 |
| Processos órfãos | Seis imagens em CLI e web | 92 |
| Permissões e tamanho | Ambas 8.5 para permissões e seis para tamanho | 39 |

Nos 12 cenários de orphan-reaping.py, 200 processos por cenário, foram comunicados **zero zombies persistentes**. São 2400 processos neste teste, sem contar os exercícios adicionais dos atalhos. Evidência local gerada em candidate-reports/orphan-reaping.json.

### Tamanho comprimido

Valores em bytes de docker image save seguido de gzip. Esta medição é uma aproximação usada pelo projeto. A transferência real depende das camadas presentes no destino.

| Imagem | Medido | Teto | Margem | Utilização |
|---|---:|---:|---:|---:|
| php8.3 | 18297977 | 20000000 | 1702023 | 91.5% |
| php8.4 | 18688164 | 20000000 | 1311836 | 93.4% |
| php8.5 | 21171155 | 23000000 | 1828845 | 92.0% |
| laravel-php8.3 | 24339056 | 28000000 | 3660944 | 86.9% |
| laravel-php8.4 | 25437579 | 29000000 | 3562421 | 87.7% |
| laravel-php8.5 | 27429285 | 32000000 | 4570715 | 85.7% |

Generic 8.4 é a mais próxima do teto, com 1 311 836 bytes disponíveis. Laravel 8.5 é a maior em valor absoluto. São critérios diferentes para priorizar trabalho de redução de tamanho.

## 7. Ensaios de controlo adicionais

### Laravel e corpo de erros HTTP

Em tests/real-laravel.sh:219–223 o estado HTTP, o corpo e a presença da mensagem nos logs são verificados separadamente. A captura do corpo usa wget com stderr descartado e || true. Reproduzi esse comando dentro da imagem Generic 8.5 com um servidor PHP em loopback, rede externa desligada e resposta HTTP 500 de conteúdo conhecido. O cliente PHP com ignore_errors=true leu **123456**. A captura com wget devolveu **uma string vazia**. Uma pesquisa pela ausência de um marcador nessa string passa automaticamente.

Isto demonstra uma fragilidade da verificação. Não demonstrei divulgação de mensagens por uma aplicação Laravel. Repetir na imagem Laravel com um único pedido que recolha estado e corpo, usando por exemplo a extensão cURL já incluída. Falhar em caso de erro de transporte, validar o estado 500, exigir a resposta pública esperada e verificar a ausência do marcador interno. Como controlo, servir uma resposta deliberadamente marcada numa fixture e confirmar que o teste a rejeita.

### OPcache em FPM

Em tests/real-generic.sh:37,96 a aplicação devolve opcache ou no-opcache. Executei o auxiliar real de tests/lib.sh com um resultado negativo sintético.

```sh
. ./tests/lib.sh
assert_contains '8.5.12|fpm-fcgi|no-opcache' 'opcache' 'runtime OPcache'
```

O auxiliar terminou com código 0. Comparar o último campo por igualdade e acrescentar um caso negativo. Para garantir atividade, observar também o estado efetivo do OPcache em FPM. O teste separado de extensões em tests/image-contract.sh verifica Zend OPcache no CLI, o que limita o impacto desta falha de cobertura.

### Limite de memória efetivo

No contentor Generic 8.5 com PHP_MEMORY_LIMIT=1, o arranque prosseguiu. O PHP comunicou que já usava 2097152 bytes e não conseguiu aplicar o limite de um byte. ini_get devolveu **128M** e o comando terminou com êxito. Não extrapolar esse limiar para outras imagens. Validar o valor efetivo após gerar o INI, tratar -1 explicitamente, comparar unidades normalizadas e cobrir CLI e FPM. Decidir e documentar se uma configuração inaplicável deve impedir o arranque. Recomendo falhar cedo para evitar uma falsa expectativa de consumo máximo.

## 8. Critérios para fechar a revisão

1. Confirmar o novo ficheiro de teste num checkout limpo. Introduzir controlos negativos para HTTP 500 e OPcache e corrigir as verificações até estes controlos falharem como esperado.
2. Automatizar a mudança real de identidade e o comportamento sem rede. Confirmar a estratégia de instalação de pacotes, a política de logs e os valores efetivos do PHP.
3. Corrigir a ordem de substituição no modelo e sincronizar as instruções de release. Testar as variantes com uma raiz que contenha o marcador literal.
4. Submeter a revisão completa à matriz de release e conservar evidência por digest. Confirmar em ambiente representativo a memória, os tempos de resposta e o encerramento com pedidos e jobs em curso.

**Limites desta análise.** Não executei a suite test-release.sh, os scripts autónomos de aplicações reais, os cinco ciclos de restart-stability, a compilação limpa multiplataforma, os scans Trivy, a ligação a serviços de dados externos ou a verificação de assinaturas remotas. A leitura dos workflows descreve o que está configurado. Não atesta o estado de GitHub, Docker Hub, proteções de branches ou ambientes de produção. Não houve alteração de código executável, commit, push ou publicação. As imagens locais de análise podem ser reutilizadas pelo prefixo indicado na secção 6.
