# DevWorkstation

[![CI](https://github.com/leonardoribeiro94/DevWorkstation/actions/workflows/ci.yml/badge.svg)](https://github.com/leonardoribeiro94/DevWorkstation/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Automação open source, modular e idempotente para provisionar uma
workstation de desenvolvimento .NET Backend no Windows: Git, GitHub
Desktop, SDKs .NET, Visual Studio, Docker Desktop, a extensão MSSQL do
VS Code, Windows Terminal com um perfil leve, e uma experiência de shell
com Oh My Posh + Nerd Font + PSReadLine preditivo.

Todo script é idempotente (rodar de novo é seguro), logado por etapa, e
configurado por arquivos de exemplo versionados — sem hardcode de
caminhos ou hardware específico de ninguém. Veja `CONTRIBUTING.md` para
os princípios de design e como propor uma ferramenta nova.


## Início rápido

1. Baixe ou clone este repositório.
2. Gere sua config pessoal — duas formas:

   **Opção A — wizard interativo (recomendado):**
   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
   .\scripts\00-setup-profile.ps1
   ```
   Detecta RAM e discos automaticamente, pergunta só o que tem efeito real
   no resultado (usa Azure? quer separar dados num disco secundário? quer
   GitHub Desktop/extensão MSSQL do VS Code?), e já calcula os limites do WSL2 pro
   seu hardware. Se só existir um disco, nem pergunta sobre particionar —
   usa ele para tudo.

   **Opção B — copiar e editar manualmente:**
   ```powershell
   Copy-Item config\workloads.example.json config\workloads.json
   Copy-Item config\tools.example.json config\tools.json
   ```
   Ajuste paths de disco, workloads do Visual Studio, limites de RAM do
   WSL2 (seção `docker.wslConfig` em `tools.json`) para o seu hardware —
   os valores do exemplo refletem a máquina de quem escreveu o projeto,
   não a sua.

   **Se você pular os dois passos acima**, os scripts copiam o exemplo
   automaticamente na primeira execução e avisam no log — mas revise os
   valores antes de confiar na instalação, principalmente os paths de
   disco (`D:\...` pode não existir na sua máquina) e a RAM do WSL2.
3. Abra o PowerShell 7 **como Administrador** e rode:
   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
   .\install.ps1
   ```
4. Valide o resultado (`-Summary` para uma saída mais enxuta):
   ```powershell
   .\validate.ps1
   ```

## Arquitetura

```
DevWorkstation/
├── README.md
├── LICENSE                        # MIT
├── ARCHITECTURE.md                # princípios de design e histórico de decisões técnicas
├── CONTRIBUTING.md                # processo de contribuição (remete a ARCHITECTURE.md)
├── CODE_OF_CONDUCT.md
├── .gitignore                     # config pessoal e artefatos gerados ficam fora do Git
├── install.ps1                    # orquestrador — roda as 7 etapas em sequência
├── validate.ps1                   # checklist de validação pós-instalação
├── .github/
│   ├── workflows/ci.yml           # lint (PSScriptAnalyzer) + testes (Pester) a cada PR
│   └── ISSUE_TEMPLATE/
├── tests/
│   └── Helpers.Tests.ps1          # testes de unidade (Pester) da lógica pura de helpers.ps1
├── config/
│   ├── workloads.example.json     # TEMPLATE versionado do Visual Studio — copie para workloads.json
│   ├── tools.example.json         # TEMPLATE versionado das demais ferramentas — copie para tools.json
│   ├── workloads.json             # sua config pessoal (fora do Git)
│   ├── tools.json                 # sua config pessoal (fora do Git)
│   ├── manifest.json              # versão/canal esperados do VS — validado antes de instalar (não é pessoal, fica no Git)
│   ├── visualstudio.vssettings    # (opcional, você cria) preferências de IDE exportadas
│   └── vsix/                      # (opcional, você baixa) pacotes .vsix das extensões do VS
├── scripts/
│   ├── helpers.ps1                # funções de log, timing, execução e config compartilhadas
│   ├── 00-setup-profile.ps1       # wizard interativo — gera workloads.json e tools.json personalizados
│   ├── 01-install-vs.ps1          # instala OU modifica o VS (idempotente, via vswhere)
│   ├── 02-install-extensions.ps1  # instala .vsix do VS já baixados; pergunta sobre ReSharper
│   ├── 03-configure-vs.ps1        # importa visualstudio.vssettings, se existir
│   ├── 04-install-docker.ps1      # Docker Desktop + .wslconfig dimensionado (idempotente)
│   ├── 05-install-git.ps1         # Git + GitHub Desktop (idempotente)
│   ├── 06-install-dotnet-sdks.ps1 # SDKs .NET pinados em tools.json (idempotente)
│   ├── 07-install-vscode-mssql.ps1 # extensão MSSQL do VS Code (idempotente; substitui Azure Data Studio, aposentado)
│   ├── 08-install-terminal.ps1     # Windows Terminal + perfil leve (idempotente)
│   └── 09-configure-shell.ps1      # Oh My Posh + Nerd Font + PSReadLine (idempotente)
├── logs/                          # um arquivo de log por execução de cada etapa (fora do Git)
└── reports/                       # relatórios de validate.ps1 (fora do Git)
```

Cada etapa é um script independente que pode ser rodado isoladamente — se
algo falhar, você diagnostica olhando o log daquela etapa específica, sem
precisar reler o processo inteiro.

**Nota sobre a numeração dos arquivos:** os nomes `01` a `04` já existiam
antes de o projeto crescer para cobrir Git/SDKs/extensão MSSQL/Terminal, e
já foram usados manualmente (ex.: rodar só o Docker isolado). Para não
quebrar esse hábito, os arquivos não foram renumerados — a ordem lógica
de execução para uma máquina do zero (Git → SDKs → VS → extensões →
configuração → Docker → extensão MSSQL → Terminal → Shell) é definida em
`install.ps1`, não pelo prefixo do nome do arquivo.

## Execução

Abra o PowerShell 7 **como Administrador** (Windows PowerShell 5.1
funciona também, mas o projeto assume `pwsh` como padrão):

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\install.ps1
```

Rodar só uma etapa isoladamente:

```powershell
.\scripts\05-install-git.ps1
.\scripts\06-install-dotnet-sdks.ps1
.\scripts\01-install-vs.ps1
.\scripts\02-install-extensions.ps1
.\scripts\03-configure-vs.ps1
.\scripts\04-install-docker.ps1
.\scripts\07-install-vscode-mssql.ps1
.\scripts\08-install-terminal.ps1
.\scripts\09-configure-shell.ps1
```

Pular etapas no orquestrador:

```powershell
.\install.ps1 -SkipExtensions -SkipConfigure -SkipDocker -SkipGit -SkipDotNetSdks -SkipMssqlExtension -SkipTerminal -SkipShell
```

Valide o resultado:

```powershell
.\validate.ps1            # modo padrão: tabela + detalhes de qualquer falha, direto no console
.\validate.ps1 -Summary   # modo enxuto: só a tabela e o total — pensado para ler de relance
```

Isso gera um relatório em `reports/validation-<timestamp>.txt` com o
resultado de cada verificação (SDKs, runtimes, MSBuild, Git, Docker,
GitHub Desktop, extensão MSSQL do VS Code, templates Web API e gRPC compilando de
fato — não só "pacote instalado"), independente do modo escolhido no
console.

## Dois arquivos de configuração, dois escopos

- **`config/workloads.json`**: só o que é específico do Visual Studio
  (workloads, extensões do VS, paths de cache/download).
- **`config/tools.json`**: tudo que não é VS-específico — Git, GitHub
  Desktop, SDKs .NET avulsos, Docker Desktop, extensão MSSQL do VS Code. Cada
  entrada tem o `packageId` do winget e, quando aplicável, configuração
  própria (ex.: `docker.wslConfig`).

Nenhum dos dois é versionado no Git (veja `.gitignore`) — o que é
versionado são os templates `workloads.example.json` e `tools.example.json`.
Todo script chama `Ensure-LocalConfig` (`helpers.ps1`) antes de ler a
config: se o arquivo pessoal não existir, copia do exemplo automaticamente
e avisa no log; se já existir, nunca sobrescreve.

Separar os dois evita reproduzir o mesmo problema que já corrigimos uma
vez (Docker configurado dentro de `workloads.json`, misturando conceitos).

O `.vsconfig` (formato exigido pelo VS Installer) continua sendo **gerado
automaticamente** a cada execução de `01-install-vs.ps1`, em
`logs/visualstudio.generated.vsconfig` — não é versionado no Git, porque é
um artefato derivado de `workloads.json`, não configuração em si.

Antes de gerar o `.vsconfig`, o script também valida `config/manifest.json`
(productId/channelId esperados) contra `workloads.json` — se alguém mudar
de canal (Preview) ou edição (Professional/Enterprise) num dos dois
arquivos sem atualizar o outro, a instalação para com um erro claro em vez
de aplicar um `.vsconfig` incompatível silenciosamente.

## Idempotência

Cada etapa usa a checagem apropriada ao tipo de ferramenta antes de
instalar:

- **VS** (`01-install-vs.ps1`): `vswhere.exe` (utilitário oficial da
  Microsoft) detecta instância existente → `modify` em vez de reinstalar.
- **Ferramentas de linha de comando** (Git, Docker, `dotnet`):
  `Test-CommandExists` — se o comando já responde no PATH, pula.
- **Apps GUI sem CLI própria** (GitHub Desktop): `Test-WingetPackageInstalled`,
  que consulta `winget list --id <id> --exact` — não há comando de
  terminal para checar esses apps diretamente, então a fonte de verdade é
  o próprio registro do winget.
- **Extensões do VS Code** (extensão MSSQL): checagem própria via
  `code --list-extensions`, já que é uma extensão, não um pacote do
  winget.

Rodar qualquer etapa (ou `install.ps1` inteiro) várias vezes é seguro.

## Inclusão e remoção de workloads/ferramentas

**Workloads do VS**: edite `config/workloads.json` → array `workloads`,
usando os IDs oficiais (ex.: `Microsoft.VisualStudio.Workload.NetWeb`), e
rode `.\scripts\01-install-vs.ps1` novamente.

Referência de IDs: [Visual Studio workload and component IDs](https://learn.microsoft.com/en-us/visualstudio/install/workload-component-id-vs-community).

**Outras ferramentas** (Git, Docker, SDKs .NET, extensão MSSQL do VS Code,
GitHub Desktop): edite `config/tools.json` e rode a etapa correspondente de novo.
Para adicionar uma nova ferramenta ao projeto, siga o padrão dos scripts
`05`-`07`: adicione uma entrada em `tools.json` com o `packageId` do
winget, e um script curto que usa `Test-CommandExists` ou
`Test-WingetPackageInstalled` para idempotência antes de instalar.

## Atualização do Visual Studio e das demais ferramentas

Este projeto cobre provisionamento inicial, não atualização contínua.
Deixe o VS notificar sobre atualizações (canal **Current**, não Preview) e
aplique manualmente pelo Visual Studio Installer. Para as demais
ferramentas, `winget upgrade --all` funciona, mas por escolha — nunca
automatizado/agendado neste projeto, porque uma atualização de IDE ou de
Docker Desktop no meio de uma tarefa pode mudar comportamento sem aviso.

## Instalação de extensões do Visual Studio

`02-install-extensions.ps1` **não baixa** extensões automaticamente — o
Marketplace não tem uma API de download estável por linha de comando.
Baixe o `.vsix` manualmente uma vez (página da extensão no Marketplace →
Download) e salve em `config/vsix/<id-da-extensão>.vsix`, usando os IDs já
listados em `config/workloads.json`. O script então instala via
`VSIXInstaller.exe /quiet`.

`ReSharper` está em `optionalPrompt`: o script pergunta antes de instalar,
porque é uma extensão pesada que sobrepõe o Roslyn nativo — só faz sentido
se você não estiver usando o Rider para o mesmo projeto.

## Docker Desktop

`04-install-docker.ps1` instala o Docker Desktop via winget
(`tools.json` → `docker.packageId`) e escreve `%USERPROFILE%\.wslconfig`
com limites de memória/CPU dimensionados para 16 GB de RAM
(`docker.wslConfig`), evitando que o WSL2 reivindique RAM livremente e
compita com o Visual Studio.

O `.wslconfig` é comparado com o valor esperado antes de sobrescrever —
se já estiver correto, não faz nada; se for diferente, faz backup do
arquivo antigo antes de substituir.

**Não automatizado, por falta de flag de linha de comando estável:** mover
o disco virtual do WSL2 para `D:\DockerData` (`docker.diskImageLocation`)
precisa ser feito manualmente uma vez, em Settings → Resources → Advanced
→ Disk image location, dentro do Docker Desktop. O script avisa isso no
log a cada execução.

Depois de instalar ou alterar o `.wslconfig`, rode `wsl --shutdown` e
reabra o Docker Desktop para aplicar as mudanças.

## Shell (Oh My Posh + Nerd Font + PSReadLine)

`09-configure-shell.ps1` monta uma experiência de terminal "de dev de
verdade" em três peças, cada uma escolhida com um motivo específico:

- **PSReadLine com sugestões preditivas** (`Set-PSReadLineOption
  -PredictionSource History -PredictionViewStyle ListView`) — o "autocomplete"
  propriamente dito. Já vem embutido no PowerShell 7; não precisa
  instalar nada, só configurar (e só se a versão for >= 2.2.0, checado em
  runtime).
- **Oh My Posh** — prompt com tema, instalado via winget. Escolhido em
  vez de alternativas por ser um binário Go único (sem runtime pesado
  tipo Python/Node por trás), relevante no hardware de referência deste
  projeto.
- **Nerd Font** (variante de Cascadia Code) — necessária pros
  ícones/glyphs do tema renderizarem em vez de aparecerem como
  quadradinhos. Instalada via `oh-my-posh font install`, não manualmente
  — é o caminho mais confiável, evitando lidar com registro de fontes na
  mão.

**Nunca sobrescreve seu `$PROFILE` inteiro.** `Set-ManagedProfileBlock`
(`helpers.ps1`) só insere/atualiza um bloco marcado
(`# >>> DevWorkstation-Shell >>> ... <<<`), preservando qualquer
customização que você já tenha no perfil. Backup automático antes de
qualquer alteração num `$PROFILE` pré-existente.

Cada peça tem seu próprio `enabled: true/false` em `tools.json` →
`shell.ohMyPosh` / `shell.psReadLine` — pode desligar qualquer uma
isoladamente. O tema do Oh My Posh (`shell.ohMyPosh.theme`) é livre para
trocar por qualquer um da lista embutida (fica em `$env:POSH_THEMES_PATH`
depois de instalado).

## Windows Terminal

`08-install-terminal.ps1` verifica/instala o Windows Terminal (Windows 11
já vem com ele na maioria dos casos — a instalação via winget cobre
instalações mínimas onde ele não vem por padrão) e configura um perfil
leve para o dia a dia:

- **Fonte**: Cascadia Code, já embutida no próprio pacote — sem download
  extra, sem decisão de armazenamento adicional.
- **Leve por padrão**: sem acrílico/transparência (`useAcrylic: false`,
  `opacity: 100`) — menor custo de renderização em notebooks, coerente
  com o resto do projeto (`tools.json` → `windowsTerminal.lightweight`).
- **`startingDirectory`** aponta para o mesmo disco de repositórios já
  definido em `workloads.json` (`paths.repos`) — reaproveita a decisão de
  disco feita no wizard/config em vez de assumir um valor novo.
- **PowerShell 7 como perfil padrão** (`defaultProfile`) — sem isso,
  novas abas abrem no Windows PowerShell 5.1 por padrão do próprio
  Windows Terminal, e o prompt do Oh My Posh (configurado só no
  `$PROFILE` do pwsh por `09-configure-shell.ps1`) nunca aparece. O GUID
  é lido do próprio `settings.json` (nunca hardcoded). Desative com
  `windowsTerminal.setDefaultProfileToPwsh: false` se preferir manter o
  padrão de fábrica.

**Limitação conhecida e documentada**: o `settings.json` do Windows
Terminal é JSONC (aceita comentários `//`). A leitura usa
`ConvertFrom-Jsonc` (`helpers.ps1`), que remove comentários por
heurística de regex — não é um parser JSONC completo, então comentários
existentes no arquivo são perdidos na reescrita. Por isso o script sempre
faz backup do arquivo original antes de tocar nele
(`Write-ConfigFileIfDifferent`), e você pode simplesmente desabilitar a
configuração automática via `enabled: false` em `tools.json` se preferir
manter o `settings.json` intocado.

Se o Windows Terminal acabou de ser instalado e nunca foi aberto, o
`settings.json` ainda não existe — o script detecta isso, avisa, e pula a
etapa de configuração até você abrir o app uma vez.

## Restauração de configurações do VS (CodeLens, Live Share, tema, etc.)

Essas preferências não são flags de instalador — vivem nas opções internas
do IDE. A forma suportada de automatizar é:

1. Configure o VS manualmente uma vez (CodeLens off, Live Share off, tema
   Dark, Auto Recover on — Hot Reload e IntelliCode já vêm ativos por
   padrão).
2. `Ferramentas > Importar e Exportar Configurações > Exportar`.
3. Salve como `config/visualstudio.vssettings`.
4. Rode `.\scripts\03-configure-vs.ps1` — ele importa esse arquivo em
   qualquer máquina nova via `devenv.exe /ResetSettings`.

Sem esse arquivo presente, a etapa 03 é pulada (não falha) e avisa no log.

## Setup interativo (00-setup-profile.ps1)

Gera `workloads.json`/`tools.json` a partir de perguntas, em vez de edição
manual de JSON. Detecta RAM (`Get-CimInstance Win32_ComputerSystem`) e
discos fixos (`Get-CimInstance Win32_LogicalDisk`) automaticamente, e só
pergunta sobre separar dados num disco secundário **se houver mais de um
disco fixo** — com um único disco, usa ele para tudo sem perguntar.

O que o wizard decide:
- RAM do WSL2: 40% da RAM total detectada (ajustável na pergunta),
  deixando margem para o SO, o VS e o navegador.
- Paths (`downloadCache`, `repos`, `diskImageLocation`): montados a partir
  da letra de disco escolhida.
- Workload Azure do VS: incluído ou não, conforme a resposta.
- GitHub Desktop / extensão MSSQL do VS Code: cada um vira `enabled: true/false`
  em `tools.json` — os scripts `05` e `07` checam essa flag antes de
  instalar.

O que o wizard **não** pergunta, por decisão: workload por workload do VS,
versões específicas de SDK, extensões individuais. Essas são decisões de
baixo impacto perceptível ou muito específicas do projeto da pessoa —
ajuste fino continua sendo edição direta do JSON gerado.

Nunca sobrescreve config existente sem confirmação (`-Force` para pular a
pergunta). Suporta modo não-interativo para CI/automação:

```powershell
.\scripts\00-setup-profile.ps1 -NonInteractive -RamGB 16 -SecondaryDrive D -UseAzure:$false -Force
```

## Ligando/desligando ferramentas individuais

`tools.json` suporta `enabled: true/false` em `githubDesktop`,
`vscodeMssql` e `docker` — os scripts correspondentes (`04`, `05`,
`07`) pulam a instalação (sem erro, só um log informativo) quando
`enabled: false`. `git` e `dotnetSdks` não têm essa flag porque são
considerados base do projeto, não opcionais.

## Testes

Testes de unidade (Pester) cobrem lógica pura — geração de `.vsconfig`,
escape de argumentos de linha de comando — sem exigir instalação real:

```powershell
Invoke-Pester ./tests
```

Um CI (`.github/workflows/ci.yml`) roda esses testes e o PSScriptAnalyzer
a cada push/PR. `validate.ps1` continua sendo o teste de integração —
roda numa máquina real, depois de instalar.

## Contribuindo

Veja `ARCHITECTURE.md` para os princípios de design e o histórico de
decisões técnicas (por que certas escolhas foram feitas, incluindo bugs
reais que motivaram elas). Veja `CONTRIBUTING.md` para o processo prático
— como propor uma ferramenta nova, estilo de código, processo de PR.
Issues e PRs seguem o `CODE_OF_CONDUCT.md`.

## Licença

MIT — veja `LICENSE`.

## Roadmap (não implementado)

Fora do escopo atual, mas mapeado como possível evolução:

- Provisionamento do Rider, SSH, GPG, certificados de desenvolvimento
- `update.ps1` (winget upgrade + atualização de extensões, disparado
  manualmente — nunca automático/agendado, pelo mesmo motivo já explicado
  na seção "Atualização")
- `backup.ps1` / `restore.ps1` (Git config, `.vssettings`, snippets,
  templates — útil na troca de notebook; a lista de extensões instaladas
  pode ser exportada, mas os `.vsix` do VS em si continuam exigindo
  download manual do Marketplace, pela mesma limitação da etapa 02)

Nenhum desses itens está implementado hoje — ficam aqui só como registro
de direção, para não inflar o projeto atual com código que não tem uso
real ainda.
