<h1 align="center">VideoGuardBypasser — Vencord</h1>

<p align="center">
    <a href="/docs/README.pt-BR.md">← Voltar ao README principal</a>
</p>

<p align="center"><a href="/vencord/docs/README.en.md">English</a> · <strong>Português (Brasil)</strong></p>

Documentação técnica e instalação manual da versão [Vencord](https://vencord.dev/) do VideoGuardBypasser ([vencord/index.ts](/vencord/index.ts)).

Para a instalação automatizada via script (recomendada), consulte o [README principal](/docs/README.pt-BR.md#vencord-script-automatizado).

## Implementação técnica

O plugin utiliza dois `patches` de webpack em memória do Vencord:

### 1. Lado cliente (`2026-08-video-guard`)

Em vez de gravar overrides persistentes no `ApexExperimentStore`, o plugin aplica um patch em memória diretamente no módulo webpack que define o experimento `name:"2026-08-video-guard"`, reescrevendo `videoEnabled:!1` para `videoEnabled:!0` em todas as variações ([vencord/index.ts](/vencord/index.ts#L204-L210)):

- Nada é persistido no armazenamento local do Discord.
- Ao desativar ou desinstalar o plugin (e reiniciar o Discord), o comportamento original volta automaticamente.
- Elimina condições de corrida na inicialização antes do login.

### 2. Lado servidor (`selectProtocol`)

O segundo patch intercepta o método `selectProtocol` no módulo do WebSocket de voz ([vencord/index.ts](/vencord/index.ts#L211-L219)) e delega para `onSelectProtocol` ([vencord/index.ts](/vencord/index.ts#L238-L263)):

- Quando `protocol === "udp"`, seleciona um IPv4 aleatório de forma uniforme entre todas as sub-redes CIDR configuradas em **Subnets** (excluindo endereço de rede e broadcast para prefixos `≤ /30`) e uma porta aleatória dentro de **Port range**.
- Caso **Subnets** ou **Port range** seja inválido, exibe uma notificação de erro (uma vez por valor inválido distinto) e retorna `data` sem alterações, sem usar fallback silencioso.

> [!NOTE]
> **Vesktop e Navegador**: no Web/Vesktop, o cliente negocia WebRTC via ICE/SDP em vez de enviar `protocol: "udp"` com IP/porta no `selectProtocol`. Consulte a [issue #1](https://github.com/caiostoduto/VideoGuardBypasser/issues/1) para detalhes de compatibilidade.

## Instalação manual

Este é um _userplugin_ do [Vencord](https://vencord.dev) e precisa ser compilado como parte de um checkout do código-fonte dele. Antes de prosseguir, leia o guia [Building Vencord](https://docs.vencord.dev/installing/#building-vencord).

```sh
# Compilando o Vencord (https://docs.vencord.dev/installing/#building-vencord)
git clone https://github.com/Vendicated/Vencord
cd Vencord
pnpm install --frozen-lockfile

# Custom Plugins (https://docs.vencord.dev/installing/custom-plugins/)
mkdir -p src/userplugins/videoGuardBypasser
curl -fsSL https://github.com/caiostoduto/VideoGuardBypasser/releases/latest/download/vencord-index.ts -o src/userplugins/videoGuardBypasser/index.ts

pnpm build # ou pnpm buildWeb
pnpm inject # apenas se Discord Desktop
```

Depois de instalar, reinicie o Discord. No Discord Desktop, pode ser necessário rodar `pnpm inject` novamente após uma atualização do Discord<sup>[∗](https://www.reddit.com/r/VencordHelp/comments/1w44ddj/issues_after_every_discord_update/)</sup>.

## Desenvolvimento dos instaladores

Os instaladores (`install.sh` e `install.ps1`) são mantidos de forma modular em [installer/sh/](/installer/sh) e [installer/ps1/](/installer/ps1) e empacotados em arquivos únicos na Release por [scripts/build-release.ts](/scripts/build-release.ts).

Para gerar um pacote de teste localmente (Node 24+):

```sh
node scripts/build-release.ts --tag v0.0.0-dev --out dist
```

## Configurações

| Configuração | Valor padrão | Descrição |
| --- | --- | --- |
| **Subnets** | `190.98.192.0/18` | Faixas IPv4 em notação CIDR, separadas por espaços. |
| **Port range** | `10000-20000` | Intervalo inclusivo no formato `mínimo-máximo`; ambas as portas devem estar entre `1024` e `65535`. |
