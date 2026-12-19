<h1 align="center">VideoGuardBypasser</h1>

<p align="center">
    <a href="https://discord.com"><img src="https://img.shields.io/badge/Discord-242629?logo=discord" alt="Discord"/></a>
    <a href="#vencord-script-automatizado"><img src="https://img.shields.io/github/downloads/caiostoduto/VideoGuardBypasser/vencord-index.ts?displayAssetName=false&logo=vencord&label=Downloads&labelColor=242629&color=242629" alt="Vencord downloads (desde 19/12/2026)"/></a>
    <a href="#sunbird-discord-phoenix"><img src="https://img.shields.io/github/downloads/caiostoduto/VideoGuardBypasser/video-guard-bypasser.js?displayAssetName=false&style=flat&logo=data:image/svg%2bxml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAxMjAgMTIwIj4KICA8c3R5bGU+cGF0aHtzdHJva2U6IzFhMWExZX1jaXJjbGV7ZmlsbDojZThhMzNkfUBtZWRpYSAocHJlZmVycy1jb2xvci1zY2hlbWU6ZGFyayl7cGF0aHtzdHJva2U6I2YyZjJmMH1jaXJjbGV7ZmlsbDojZjJiMDRlfX08L3N0eWxlPgogIDxjaXJjbGUgY3g9Ijc0IiBjeT0iMzIiIHI9IjE2Ii8+CiAgPHBhdGggZD0iTTEzIDc5IEMgMzMgNTMsIDUxIDUzLCA2MyA3MSBDIDc1IDUzLCA5MiA1MSwgMTA4IDYzIiBmaWxsPSJub25lIiBzdHJva2Utd2lkdGg9IjciIHN0cm9rZS1saW5lY2FwPSJyb3VuZCIgc3Ryb2tlLWxpbmVqb2luPSJyb3VuZCIvPgo8L3N2Zz4K&label=Downloads&labelColor=242629&color=242629" alt="Sunbird downloads (desde 19/12/2026)"/></a>
</p>

<p align="center"><a href="/docs/README.en.md">English</a> · <strong>Português (Brasil)</strong></p>

Este repositório permite que usuários do Discord restabeleçam os recursos **Go Live** e **chat de vídeo** no Brasil<sup>[∗](https://discord.com/blog/a-letter-to-the-discord-community-in-brazil)</sup>, com suporte para [Vencord](https://vencord.dev/) (Discord Desktop) e [Sunbird](https://sunbird.tools/) (Discord Phoenix). Para isso, ele explora uma vulnerabilidade na implementação das políticas de restrição por localização do Discord.

> [!NOTE]
> Este repositório tem intuito puramente educativo.

<p align="center"><a href="#como-funciona">Como funciona</a> · <a href="#instalação">Instalação</a> · <a href="#configurações">Configurações</a></p>

## Compatibilidade

| Cliente | Mod | Suporte | Detalhes |
| --- | --- | --- | --- |
| [Discord Desktop](https://discord.com/download) (Electron) | [Vencord](https://vencord.dev/) | Completo | [Documentação do Vencord](/vencord/docs/README.pt-BR.md) |
| Discord Phoenix (nativo) | [Sunbird](https://sunbird.tools/) | Completo *(6 alvos desktop verificados)* | [Documentação do Sunbird](/sunbird/docs/README.pt-BR.md) |
| [Vesktop](https://vesktop.dev/) / [Navegador](https://discord.com/app) | [Vencord](https://vencord.dev/) | Parcial *(consulte a [issue #1](https://github.com/caiostoduto/VideoGuardBypasser/issues/1))* | [Documentação do Vencord](/vencord/docs/README.pt-BR.md) |

## Como funciona

A restrição imposta pelo Discord é composta por duas camadas independentes:

### Lado cliente (client-side)

Ao inicializar o aplicativo, o Discord avalia uma flag de experimento (`2026-08-video-guard`<sup>[∗](https://github.com/EduardoVasconceloss/StreamFix/blob/4ab98977fa15e6c841106ef40b89c5034938a02d/streamFix/tunnel/trava.ts#L24)</sup>) com base na sua localização. Quando ativa, a interface bloqueia visualmente os botões de câmera e compartilhamento de tela, além de ocultar transmissões de outras pessoas. Como esse código roda localmente, o plugin desabilita esse bloqueio na interface do cliente.

### Lado servidor (server-side)

Ao entrar em uma chamada de voz ou assistir a uma transmissão no Discord Desktop, o cliente troca mensagens via WebSocket seguro com o servidor de mídia (`*.discord.media`), descobre seu endereço IPv4 público via UDP IP Discovery e envia esse IP e porta ao servidor no pacote `SELECT_PROTOCOL` (opcode `1`). O servidor de mídia usa esse endereço informado pelo próprio cliente para inferir sua localização e aplicar o bloqueio de vídeo.

Isso caracteriza uma vulnerabilidade clássica ([CWE-20](https://cwe.mitre.org/data/definitions/20.html)): o servidor confia em dados enviados pelo cliente sem validá-los. O plugin intercepta o envio do `SELECT_PROTOCOL` (protocolo `udp`) e substitui o endereço IPv4 e a porta por valores aleatórios dentro de faixas não sujeitas à restrição.

> [!TIP]
> Para ver como cada cliente implementa a interceptação (além de instalação manual e compilação), consulte a documentação específica do [Vencord](/vencord/docs/README.pt-BR.md) ou do [Sunbird](/sunbird/docs/README.pt-BR.md).

## Instalação

> [!WARNING]
> O uso deste plugin pode infringir os [Termos de Serviço do Discord](https://discord.com/terms). Use por sua conta e risco.

### Vencord (script automatizado)

Por conta da arquitetura do Vencord, um _userplugin_ precisa ser compilado junto ao código-fonte dele. Um script interativo automatiza todo o processo usando os arquivos da última [Release](https://github.com/caiostoduto/VideoGuardBypasser/releases/latest) (com verificação SHA-256).

<details closed>
<summary>O que o script faz</summary>

1. Verifica os pré-requisitos (`git` e `curl`/`wget`)
2. (Windows) Instala o `git` via `winget` caso necessário
3. Instala Node.js LTS e pnpm localmente se estiverem ausentes ou desatualizados
4. Baixa o plugin da última Release e verifica o SHA-256
5. Compila o Vencord com o plugin
6. (Discord Desktop) Injeta o Vencord no Discord
</details>

#### Windows (PowerShell)

Abra uma janela do PowerShell e execute:

```powershell
irm https://github.com/caiostoduto/VideoGuardBypasser/releases/latest/download/install.ps1 | iex
```

<details closed>
<summary>Especificar a pasta do Vencord</summary>

```powershell
$installer = irm 'https://github.com/caiostoduto/VideoGuardBypasser/releases/latest/download/install.ps1'
& ([scriptblock]::Create($installer)) -VencordDir "$HOME\Vencord"
```
</details>

#### Linux / macOS

Pré-requisitos: `git` e `curl` ou `wget`.

```sh
curl -fsSL https://github.com/caiostoduto/VideoGuardBypasser/releases/latest/download/install.sh | bash
```

<details closed>
<summary>Especificar a pasta do Vencord</summary>

```sh
curl -fsSL https://github.com/caiostoduto/VideoGuardBypasser/releases/latest/download/install.sh \
  | bash -s -- --vencord-dir "$HOME/Vencord"
```
</details>

Depois de instalar, reinicie o Discord. No Discord Desktop, pode ser necessário executar o comando novamente após uma atualização do Discord<sup>[∗](https://www.reddit.com/r/VencordHelp/comments/1w44ddj/issues_after_every_discord_update/)</sup>. Para instalação manual, consulte a [documentação do Vencord](/vencord/docs/README.pt-BR.md).

---

### Sunbird (Discord Phoenix)

O Sunbird tem suporte nativo a repositórios de plugins hospedados em GitHub Releases (com atualizações automáticas):

1. No Discord Phoenix (com o [Sunbird](https://sunbird.tools/) instalado), abra **Configurações → Sunbird → Plugins → Repositories**.
2. Adicione o repositório:
   ```
   caiostoduto/VideoGuardBypasser
   ```
3. Encontre **video-guard-bypasser** no catálogo e clique em **Install**.
4. Aceite o aviso de código nativo do Sunbird quando solicitado — o Sunbird baixará, verificará o SHA-256 e armazenará em cache automaticamente a biblioteca nativa do seu sistema.
5. Caso tenha ativado o plugin no meio de uma sessão e a câmera/Go Live continue bloqueada, reinicie o Discord Phoenix uma vez para que a interceptação do experimento `2026-08-video-guard` ocorra na inicialização.

Para compilação manual, testes locais sem hospedagem HTTPS e detalhes da biblioteca nativa em Rust, consulte a [documentação do Sunbird](/sunbird/docs/README.pt-BR.md).

## Configurações

| Configuração | Valor padrão | Descrição |
| --- | --- | --- |
| **Subnets** | `190.98.192.0/18` | Faixas IPv4 em notação CIDR, separadas por espaços. |
| **Port range** | `10000-20000` | Intervalo inclusivo no formato `mínimo-máximo`; ambas as portas devem estar entre `1024` e `65535`. |

Caso alguma dessas opções seja configurada com um valor inválido, o plugin exibe um aviso de erro e não reescreve o endereço/porta até que a configuração seja corrigida. O plugin do Sunbird conta ainda com opções extras (arquitetura da CPU, URL/SHA-256 customizados e botão de status) detalhadas na [documentação do Sunbird](/sunbird/docs/README.pt-BR.md#configurações).
