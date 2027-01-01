# Production 2.1.0 — inventário de versões de 01/01/2027

A matriz mantém PHP 8.3, 8.4 e 8.5, com 8.5 por omissão para Generic e Laravel.
O índice da base [Alpine 3.25.1](https://hub.docker.com/v2/repositories/library/alpine/tags/3.25.1)
está fixado por digest multi-arquitetura `deacde40308b…`. A tabela compara
a preparação anterior da 2.1.0 com a revisão atual. As versões APK são
resolvidas durante o build.

| Componente | Antes | Atual |
|---|---|---|
| Alpine base | 3.24.2 | 3.25.1 |
| PHP 8.3 | 8.3.37-r0 | 8.3.38-r0 |
| PHP 8.4 | 8.4.29-r0 | 8.4.29-r0 |
| PHP 8.5 | 8.5.13-r0 | 8.5.14-r0 |
| Nginx | 1.30.9-r0 | 1.30.9-r0 |
| [Redis](https://pecl.php.net/package/redis) | 6.3.0 | 6.4.0 |
| [igbinary](https://pecl.php.net/package/igbinary) | 3.2.17 RC1 | 3.2.16 |
| [MessagePack](https://pecl.php.net/package/msgpack) | 3.0.1 | 3.0.2 |
| Tini | 0.19.0-r3 | 0.19.0-r3 |
| su-exec | 0.3-r0 | 0.3-r0 |
| tzdata | 2026f-r0 | 2026f-r0 |
| ca-certificates | 20261020-r0 | 20261020-r0 |

O PHP 8.6 permanece fora da matriz por ausência nos repositórios estáveis
[Alpine 3.25](https://dl-cdn.alpinelinux.org/alpine/v3.25/).
O índice do PECL identifica 3.2.17RC1 como estável, apesar do sufixo RC.
Por isso foi selecionada a versão final 3.2.16, sem o include obsoleto
`php_smart_string.h`. Para evitar as versões RC do Alpine, as imagens Laravel
compilam os três módulos acima a partir de arquivos com SHA-256 fixado em
[scripts/build-redis.sh](../scripts/build-redis.sh). Os pacotes locais são
instalados sem rede e registados no inventário APK. Os avisos de segurança
da distribuição podem não cobrir estes módulos.

## Testes, CI e publicação

As imagens Composer, Trivy e binfmt estão fixadas por digest e as ações por
SHA. Os runners passam a [Ubuntu 26.04](https://github.com/actions/runner-images)
para x64 e ARM64. O CI remoto e a publicação não foram executados.

| Componente | Antes | Atual |
|---|---|---|
| [Composer](https://github.com/composer/composer/releases/latest) | 2.10.3 | 2.11.4 |
| [Trivy](https://github.com/aquasecurity/trivy/releases/latest) | 0.76.1 | 0.77.0 |
| [Cosign](https://github.com/sigstore/cosign/releases/latest) | 3.1.4 | 3.1.7 |
| [binfmt](https://hub.docker.com/r/tonistiigi/binfmt/tags) | 400a4873b838… | mesmo digest de latest |
| [actions/checkout](https://github.com/actions/checkout/releases/latest) | v7.0.1 | v7.0.1 |
| [actions/download-artifact](https://github.com/actions/download-artifact/releases/latest) | v4.3.0 | v8.0.2 |
| [actions/upload-artifact](https://github.com/actions/upload-artifact/releases/latest) | v4.6.2 | v7.0.2 |
| [docker/login-action](https://github.com/docker/login-action/releases/latest) | v4.6.0 | v4.8.0 |
| [docker/setup-buildx-action](https://github.com/docker/setup-buildx-action/releases/latest) | v4.4.1 | v4.4.1 |
| [docker/setup-qemu-action](https://github.com/docker/setup-qemu-action/releases/latest) | v4.4.0 | v4.4.0 |
| [sigstore/cosign-installer](https://github.com/sigstore/cosign-installer/releases/latest) | v4.1.2 | v4.1.4 |

O teste Laravel usa a restrição ^13.0. A plataforma do Composer é 8.3.0
para garantir a compatibilidade com o mínimo suportado. A sintaxe
docker/dockerfile:1 acompanha o ramo 1.
