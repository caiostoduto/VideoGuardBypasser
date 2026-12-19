<h1 align="center">VideoGuardBypasser — Sunbird (Discord Phoenix)</h1>

<p align="center">
    <a href="/docs/README.pt-BR.md">← Voltar ao README principal</a>
</p>

<p align="center"><a href="/sunbird/docs/README.en.md">English</a> · <strong>Português (Brasil)</strong></p>

Documentação técnica, compilação a partir do código-fonte e instalação local da versão [Sunbird](https://sunbird.tools/) do VideoGuardBypasser para **Discord Phoenix** (Desktop).

Para a instalação rápida via repositório do Sunbird (com atualizações automáticas), consulte o [README principal](/docs/README.pt-BR.md#sunbird-discord-phoenix).

## Implementação técnica

A API JS/WASM do Sunbird (`phoenix.gateway.onSend`) intercepta apenas o gateway principal do Discord (`libdiscord_gateway`), não o WebSocket separado de voz (`*.discord.media`) onde o pacote `SelectProtocol` (Voice Op `1`) é enviado.

Para funcionar no Sunbird oficial sem modificá-lo, este port é dividido em duas partes:

1. **[video-guard-bypasser.ts](/sunbird/video-guard-bypasser.ts)** — Plugin escrito em TypeScript (convertido para `.js` sem dependências via `stripTypeScriptTypes` do Node 24+ durante o build/release, usando [phoenix.d.ts](/sunbird/phoenix.d.ts)) que:
   - Expõe as configurações (`Subnets`, `Port range`, arquitetura da CPU, URL/SHA-256 customizados e botão de status) com suporte a `pt-BR` e `en`.
   - Desabilita o experimento `2026-08-video-guard` nos eventos `READY` (`phoenix.gateway.ready`) e nas respostas HTTP de experimentos (`phoenix.discord.onResponse` em `*experiments*`), cobrindo tanto o formato Apex (`apex_experiments` / `assignments`) quanto o legado (`experiments`). *(Se ativado no meio da sessão após o Phoenix já ter carregado experimentos, reinicie o Discord Phoenix uma vez.)*
   - Carrega a biblioteca nativa via `phoenix.native.load(url, sha256)` e sincroniza a configuração via `vgb_configure`. Valores inválidos exibem erro e desativam a reescrita na biblioteca nativa (sem fallback silencioso).
2. **[native/](/sunbird/native)** — Biblioteca nativa em Rust (`cdylib`, `video-guard-bypasser-native`) que:
   - Usa `SunbirdApi.index` e `phoenix-sigs` para localizar o construtor JSON de `SelectProtocol` UDP em `libdiscord/crates/voice/src/protocol.rs` por interseção das funções que carregam `"protocol"`, `"data"`, `"address"`, `"port"`, `"mode"`, `"codecs"` e `"rtc_connection_id"` (sem offsets fixos).
   - Salva o endereço encontrado por build do Discord via `SunbirdApi.cache` para que inicializações seguintes instalem o hook instantaneamente.
   - Instala o hook via `SunbirdApi.hook` (ShadowHook) com um trampolim *tail-jump* em assembly que lê `(address.ptr, address.len, port)`, valida que `address` é um IPv4 válido, substitui ambos por um endpoint aleatório em um buffer `thread_local!` e salta diretamente para a função original preservando `sret` e quaisquer argumentos extras em registradores ou pilha.

## Suporte de plataformas

| Plataforma | Arquitetura | Status |
| --- | --- | --- |
| macOS | `arm64` (Apple Silicon) | Verificado ao vivo no Discord Phoenix (`2.0.101321`) |
| macOS | `x86_64` | Locator e ABI verificados offline (`2.0.101321`) |
| Linux | `x86_64` | Locator e ABI verificados offline (`2.0.101321`) |
| Linux | `arm64` | Locator e ABI verificados offline (`0.1.0.2498`) |
| Windows | `x86_64` | Locator e ABI verificados offline (`2.0.101321`) |
| Windows | `arm64` | Locator e ABI verificados offline (`2.0.101321`) |

## Desenvolvimento local e verificação offline

### Script único de desenvolvimento local (Node 24+ e Rust)

Para compilar a biblioteca nativa, copiá-la automaticamente para o cache local `native/` do Sunbird (sem hospedagem HTTPS) e gerar `dist/video-guard-bypasser.js` já configurado com o SHA-256 local:

```sh
node scripts/dev-sunbird.ts            # gera dist/video-guard-bypasser.js
node scripts/dev-sunbird.ts --install  # também copia direto para a pasta plugins/ do Sunbird
```

### Verificar o locator offline em qualquer binário do Discord Phoenix

É possível testar `locate::select_protocol_udp` contra binários PE64 (Windows), ELF (Linux) ou Mach-O (macOS) diretamente de qualquer sistema operacional:

```sh
cargo run --release --features offline --manifest-path sunbird/native/Cargo.toml --bin check-binary -- <caminho-do-binario-discord>
```

## Compilando a biblioteca nativa

Pré-requisito: toolchain Rust (edition 2024).

```sh
cd sunbird/native
cargo build --release
```

A biblioteca compilada será gerada em:
- **macOS**: `target/release/libvideo_guard_bypasser_native.dylib`
- **Linux**: `target/release/libvideo_guard_bypasser_native.so`
- **Windows**: `target/release/video_guard_bypasser_native.dll`

Calcule o checksum SHA-256:

```sh
shasum -a 256 target/release/libvideo_guard_bypasser_native.dylib
```

## Instalação manual / testes locais (sem hospedagem HTTPS)

O `phoenix.native.load(url, sha256)` exige uma URL `https://` e um SHA-256 de 64 caracteres hexadecimais, **mas** o Sunbird verifica seu cache local `native/` antes de fazer qualquer download. Se `<sunbird_home>/native/<sha256>.<ext>` já existir e bater com o `sha256`, nenhuma requisição de rede é feita:

- **macOS**: `~/Library/Application Support/libdiscord/sunbird/native/<sha256>.dylib`
- **Linux**: `~/.local/share/discord-phoenix/sunbird/native/<sha256>.so`
- **Windows**: `%LOCALAPPDATA%\DiscordPhoenix\sunbird\native\<sha256>.dll`

Exemplo no macOS:

```sh
LIB=sunbird/native/target/release/libvideo_guard_bypasser_native.dylib
SHA=$(shasum -a 256 "$LIB" | awk '{print $1}')
mkdir -p "$HOME/Library/Application Support/libdiscord/sunbird/native"
cp "$LIB" "$HOME/Library/Application Support/libdiscord/sunbird/native/${SHA}.dylib"
echo "SHA-256: $SHA"
```

Em seguida:
1. No Discord Phoenix, abra **Configurações → Sunbird → Plugins → + File** e selecione `dist/video-guard-bypasser.js` (gerado por `node scripts/dev-sunbird.ts`).
2. Aceite o aviso de código nativo do Sunbird quando solicitado.
3. Abra a página de configurações do plugin e preencha:
   - **Custom native library URL**: qualquer URL `https://` fictícia (ex.: `https://local.invalid/vgb.dylib`)
   - **Custom native library SHA-256**: o `$SHA` exibido acima
4. A biblioteca é carregada automaticamente assim que ambos os campos forem válidos. Clique em **Check native hook status** (ou abra o DevTools com `Cmd+Shift+X` / `Ctrl+Shift+X`) para confirmar `SelectProtocol interceptado`.

## Configurações

| Configuração | Valor padrão | Descrição |
| --- | --- | --- |
| **Subnets** | `190.98.192.0/18` | Faixas IPv4 em notação CIDR, separadas por espaços. |
| **Port range** | `10000-20000` | Intervalo inclusivo no formato `mínimo-máximo`; ambas as portas devem estar entre `1024` e `65535`. |
| **CPU architecture** | `arm64` (macOS) / `x86_64` (Windows e Linux) | Seleciona qual entrada de `NATIVE_BUILDS` carregar quando URL/SHA-256 customizados estão vazios. |
| **Custom native library URL** | *(vazio)* | URL `https://` opcional que sobrescreve `NATIVE_BUILDS`. |
| **Custom native library SHA-256** | *(vazio)* | Checksum SHA-256 (64 hex) correspondente à URL customizada. |
| **Check native hook status** | *(botão)* | Mostra se o hook de `SelectProtocol` UDP está ativo e quantos endpoints já foram reescritos. |
