# Production 2.1.0 — validação local de 1 de janeiro de 2027

Revisão de trabalho em `dev` sobre `8765894`, incluindo alterações locais.
Referência publicada para migração e comparação de pacotes: 2.0.4.
A revisão não tem tag. As imagens locais AMD64 têm a marca de revisão
`2.1.0-clean-build` e as ARM64 têm `unknown`. São imagens de teste locais.

## Imagens e dependências

A [lista de versões](versoes-2.1.0.md) identifica a base Alpine 3.25.1,
as ferramentas e as extensões PECL. A matriz mantém PHP 8.5 por omissão.
O Dockerfile e a definição Bake selecionam seis imagens. A configuração
dos 35 passos que utilizam ações externas foi confrontada com os parâmetros
publicados em cada `action.yml` no commit fixado. Esta verificação local
não executa jobs nem testa credenciais dos runners Ubuntu 26.04.

## Testes em AMD64

- Validação estática, incluindo 84 testes Python, sintaxe shell, referências
  no README, Bake e Dockerfile. Repetida após a revisão da documentação.
- Builds inválidos rejeitados, contexto de build filtrado, contratos de imagem
  e testes HTTP de arranque e encerramento nas seis variantes.
- Configurações inválidas, limites efetivos web e CLI, arranque sem privilégios,
  instalação de pacotes, mudança de UID e falhas sem rede.
- Redis 6.4.0, igbinary 3.2.16 e MessagePack 3.0.2. Testadas as seis
  combinações dos dois serializadores com LZF, LZ4 e Zstd através de
  `_pack` e `_unpack` sem servidor Redis externo.
- Scheduler, queue e Artisan, sinais, argumentos, códigos de saída, healthchecks,
  HTTP, concorrência, logs JSON e falhas de Nginx e PHP-FPM.
- 12 cenários web/CLI de 200 processos órfãos cada, sem zombies persistentes.
  Upload multipart de 17 MiB com raiz só de leitura nas duas variantes PHP 8.5.
- Contrato de release e aplicações reais Generic e Laravel 13.50.0 em PHP
  8.3, 8.4 e 8.5. Os testes Generic leem os limites através do PHP-FPM.
- Os seis arquivos Docker comprimidos respeitaram os limites definidos pelo
  projeto. Estes valores em bytes são medições locais com gzip.

| PHP | Generic | Laravel |
|---|---:|---:|
| 8.3 | 15 808 758 | 21 895 576 |
| 8.4 | 16 210 613 | 23 006 514 |
| 8.5 | 18 702 577 | 25 014 559 |

## Resultado e âmbito da validação

A suite principal AMD64 passou em 864 segundos. Passaram ainda o contrato
de release, as aplicações reais e cinco reinícios de cada variante em PHP 8.5.
O controlo negativo detetou o zombie criado para testar o próprio detetor.

A execução de `tests/test-release.sh` parou na última etapa por erro de
entrada/saída ao extrair o GCC na imagem Laravel 8.4 ARM64. A repetição
integral dessa etapa com `NO_CACHE=1 ./tests/multiarch-build.sh` passou
nas duas arquiteturas. Os logs `release` e `multi2` documentam as duas execuções.

As seis imagens ARM64 foram carregadas a partir do cache desse build.
Com QEMU em modo utilizador, verificaram-se as versões e extensões PHP,
os seis pares de serialização e compressão em Laravel e a execução de
`php-fpm -v` e `nginx -v`. Estes testes não cobrem a execução integrada
nativa em ARM64.

## Inventários e scans

Trivy 0.77.0 não detetou vulnerabilidades nas 12 imagens. Os relatórios
identificam os APKs instalados e passaram a política de validação, incluindo
a rejeição de versões preliminares. A única diferença de pacotes entre as
arquiteturas é `libgcc` 15.2.0-r9 nas imagens Generic 8.3 e 8.4 AMD64.

O Trivy avisou que a sua tabela de fim de suporte ainda não inclui Alpine 3.25.
O [calendário Alpine](https://alpinelinux.org/releases/) indica 01/11/2028
para main. A comparação adicional com [Alpine SecDB](https://secdb.alpinelinux.org/v3.25/)
não identificou correções em falta nas 272 comparações por arquitetura.
Esta comparação exclui os três módulos PECL compilados no projeto. Os avisos
da distribuição podem não cobrir esses módulos. Os scans não incluem pacotes
adicionados posteriormente pelo utilizador ou o código da aplicação.

## Evidências e publicação

Os logs, inventários e relatórios ficaram em `candidate-reports/stable-2.1.0/`,
ignorado pelo Git. Não houve push, criação de tag de release ou publicação.
O CI de main pode iniciar a publicação automaticamente. Quando autorizada,
a [release](../docs/RELEASING.md) deverá validar os digests finais nas duas
arquiteturas nativas, comparar com a 2.0.4 e verificar proveniência,
assinaturas e promoção.

## Verificação após integração da main na dev

O merge local de `a305d71` na dev produziu a mesma árvore de ficheiros
que `31b4cba`. A correção posterior altera a seleção da versão anterior,
os testes e a documentação. Não houve alterações aos ficheiros de build
ou de execução das imagens.

- A validação estática passou com 86 testes Python, incluindo a seleção da
  2.0.4 quando o GitHub só lista releases públicas até à 2.0.3.
- Passaram novamente o contrato de lançamento e os testes de arranque,
  HTTP e encerramento das seis imagens AMD64 existentes.
- Foram comparados 12 inventários de pacotes da 2.0.4 no Docker Hub com
  as imagens locais da 2.1.0. Os digests das plataformas da 2.0.4 foram
  verificados contra o catálogo do Docker Hub e os IDs e pacotes locais
  coincidiram com os inventários dos scans anteriores.
- Os resultados locais desta verificação ficam em
  `candidate-reports/merge-2.1.0/`. A publicação deverá repetir a comparação
  com os artefactos definitivos da release.
