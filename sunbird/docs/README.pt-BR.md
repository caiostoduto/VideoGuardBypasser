<h1 align="center">VideoGuardBypasser — Sunbird (Discord Phoenix)</h1>

<p align="center">
    <a href="/docs/README.pt-BR.md">← Voltar ao README principal</a>
</p>

<p align="center"><a href="/sunbird/docs/README.en.md">English</a> · <strong>Português (Brasil)</strong></p>

Detalhes técnicos de implementação e guia de instalação local da versão [Sunbird](https://sunbird.tools/) do VideoGuardBypasser para **Discord Phoenix** (Desktop).

Para a instalação rápida via repositório do Sunbird (com atualizações automáticas), consulte o [README principal](/docs/README.pt-BR.md#sunbird-discord-phoenix).

> [!IMPORTANT]
> Esta versão requer uma build do **Sunbird** com [sunbird-tools/sunbird#1044](https://github.com/sunbird-tools/sunbird/pull/1044) (`phoenix.voice.onSend`, permissão `gateway-send`). Em versões antigas do Sunbird sem esse suporte, o plugin exibe um aviso e desativa a reescrita de `SelectProtocol`.

## Implementação técnica

Toda a versão para Sunbird reside em um único plugin TypeScript/JavaScript puro — **[video-guard-bypasser.ts](/sunbird/video-guard-bypasser.ts)** (convertido para `.js` sem dependências via `stripTypeScriptTypes` do Node 24+ durante o build/release, tipado com [phoenix.d.ts](/sunbird/phoenix.d.ts)). Não há biblioteca nativa em Rust nem patch binário.

O plugin solicita as permissões `gateway`, `gateway-send` e `discord`, tratando as duas camadas de bloqueio:

1. **Bloqueio de experimento no cliente (`2026-08-video-guard`)**:
   - Intercepta `phoenix.gateway.ready`, `phoenix.gateway.stateUpdate` e respostas HTTP de experimentos (`phoenix.discord.onResponse` contendo `experiments`).
   - Remove `2026-08-video-guard` dos payloads Apex (`apex_experiments` / `assignments`) e define entradas legadas em `experiments` para a variante `-1`. *(Se ativado no meio da sessão após o Phoenix já ter carregado experimentos, reinicie o Discord Phoenix uma vez.)*
2. **Bloqueio no servidor de mídia (`SELECT_PROTOCOL`, Voice Op `1`)**:
   - Intercepta pacotes de saída op `1` do gateway de voz via `phoenix.voice.onSend(1, ...)`.
   - Para payloads com `protocol === "udp"`, valida `subnets` e `portRange`, substitui `data.address` e `data.port` por um endereço IPv4 aleatório das faixas CIDR configuradas e uma porta aleatória em `mínimo–máximo`, preservando os demais campos e sem registrar o IP real nos logs.
   - Se alguma configuração for inválida, exibe um aviso localizado (`pt-BR` ou `en`) sem repetição e repassa os payloads originais sem alteração (sem fallback silencioso).

## Suporte de plataformas

Requer uma build Desktop do Sunbird com [sunbird-tools/sunbird#1044](https://github.com/sunbird-tools/sunbird/pull/1044).

| Plataforma | Arquitetura | Observações |
| --- | --- | --- |
| macOS | `arm64` / `x86_64` | Plugin JS puro (sem artefato nativo) |
| Linux | `x86_64` / `arm64` | Plugin JS puro (sem artefato nativo) |
| Windows | `x86_64` / `arm64` | Plugin JS puro (sem artefato nativo) |

## Desenvolvimento local

### Gerar e instalar localmente (Node 24+)

Converte `sunbird/video-guard-bypasser.ts` para `dist/video-guard-bypasser.js` e opcionalmente copia o arquivo direto para a pasta `plugins/` do Sunbird:

```sh
node scripts/dev-sunbird.ts            # gera dist/video-guard-bypasser.js
node scripts/dev-sunbird.ts --install  # também copia para a pasta plugins/ do Sunbird
```

Você também pode informar `--plugins-dir <caminho>` para usar outro diretório de plugins.

### Sincronizar `phoenix.d.ts`

```sh
pnpm sync:types             # baixa crates/runtime/phoenix.d.ts da branch main do Sunbird
pnpm sync:types -- --local  # sincroniza do checkout local ../sunbird
```

### Instalação manual

1. Execute `node scripts/dev-sunbird.ts` para gerar `dist/video-guard-bypasser.js`.
2. No Discord Phoenix, abra **Configurações → Sunbird → Plugins → + File** e selecione `dist/video-guard-bypasser.js`.
3. Clique em **Check hook status** (ou abra o DevTools com `Cmd+Shift+X` / `Ctrl+Shift+X`) para confirmar `Hook de SelectProtocol ativo`.

## Configurações

| Configuração | Valor padrão | Descrição |
| --- | --- | --- |
| **Subnets** | `190.98.192.0/18` | Faixas IPv4 em notação CIDR, separadas por espaços. |
| **Port range** | `10000-20000` | Intervalo inclusivo no formato `mínimo-máximo`; ambas as portas devem estar entre `1024` e `65535`. |
| **Check hook status** | *(botão)* | Mostra se o hook de `SelectProtocol` no gateway de voz está ativo e quantos endpoints já foram reescritos. |
