# Arquitetura do DevWorkstation

Este documento existe para que qualquer pessoa — inclusive quem já
mantém o projeto — não precise redescobrir por que ele é do jeito que é.
`CONTRIBUTING.md` cobre *como* contribuir; este documento cobre *por quê*
as coisas são como são.

## O que este projeto é (e o que não é)

`DevWorkstation` é uma ferramenta de **bootstrap de workstation** — um
conjunto de scripts idempotentes que instalam e configuram ferramentas de
desenvolvimento .NET no Windows. Não é, e não pretende virar:

- Um framework de configuration management (Ansible, Chef, DSC já existem
  e resolvem esse problema melhor do que qualquer coisa que reconstruiríamos
  aqui).
- Um instalador universal para qualquer stack (o escopo é dev .NET backend
  no Windows — front-end puro, mobile, outras linguagens ficam fora por
  decisão, não por limitação técnica).
- Um sistema com estado persistente sobre a realidade do sistema
  operacional (ver seção "Idempotência" abaixo).

Isso importa porque toda proposta de evolução deveria ser avaliada contra
essa definição: *isso ainda é um bootstrap de workstation, ou já virou
outra coisa?*

## Princípios de design

### 1. Fonte única de verdade, por domínio

- Config do Visual Studio vive em `workloads.json`.
- Tudo mais (Git, Docker, SDKs avulsos, extensão MSSQL do VS Code, GitHub
  Desktop) vive em `tools.json`.
- Nenhum dado é duplicado entre os dois.

Artefatos derivados **nunca** são editados à mão nem versionados no Git —
são sempre regenerados a partir da fonte de verdade:

- `.vsconfig` é gerado por `New-VsConfigFile` a cada execução de
  `01-install-vs.ps1`, a partir de `workloads.json`. Isso existia como
  dois arquivos sincronizados manualmente numa versão anterior do
  projeto — foi uma fonte real de bugs (os dois ficavam desalinhados) até
  virar geração automática.
- `workloads.json`/`tools.json` pessoais nunca são versionados — só os
  templates `.example.json` são. `Ensure-LocalConfig` copia do template na
  primeira execução; depois disso, nunca sobrescreve sem confirmação
  explícita.

### 2. Idempotência via inspeção do sistema, nunca via arquivo de estado

Cada script pergunta ao sistema operacional "isso já está instalado?"
antes de agir — não confia num registro próprio de "o que eu acho que já
instalei":

- **Visual Studio**: `vswhere.exe` (utilitário oficial da Microsoft).
- **Ferramentas de CLI** (git, docker, dotnet): `Test-CommandExists`,
  que checa se o comando responde no PATH agora.
- **Apps GUI sem CLI própria** (GitHub Desktop):
  `Test-WingetPackageInstalled`, que consulta `winget list` — a fonte de
  verdade é o próprio registro de pacotes do Windows, não um arquivo
  nosso.
- **Extensões do VS Code** (extensão MSSQL): `code --list-extensions` —
  fonte de verdade é o próprio VS Code, não um arquivo nosso.

Um `state.json` que dissesse `"Docker": "Installed"` seria mais rápido de
consultar, mas seria uma **segunda fonte de verdade que pode mentir** —
se alguém desinstala o Docker manualmente, o arquivo continuaria
afirmando que está tudo certo. A inspeção real é mais lenta, mas nunca
falsifica o estado do sistema. Essa troca é deliberada.

### 3. YAGNI para abstrações — sem camada sem um segundo caso de uso real

O projeto usa `winget` diretamente, sem uma camada de abstração de
"provider" (`winget`/`chocolatey`/`scoop`). Não porque outros gerenciadores
de pacote sejam ruins, mas porque introduzir uma interface para múltiplas
implementações **antes de existir uma segunda implementação real** é
complexidade paga adiantada sem benefício comprovado. Se um dia
chocolatey virar necessidade concreta (não hipotética), a abstração se
extrai então, guiada pelo caso de uso real — não antes.

O mesmo vale para um "manifesto de features" genérico (fontes, SSH, GPG,
Hyper-V) ou um pipeline declarativo (`{"steps": [...]}`, interpretado por
um motor genérico). Ambos foram propostos e conscientemente adiados: são
generalizações razoáveis *em teoria*, mas resolvem problemas que o
projeto não tem hoje, ao custo de trocar "8 scripts PowerShell legíveis"
por "um interpretador de manifesto que alguém precisa entender antes de
contribuir". Ver a seção seguinte para o critério de quando isso muda.

### 4. Escopo modesto, revisado quando a necessidade for real

Quando surgir uma segunda categoria de configuração genuinamente
diferente de "ferramenta com `packageId` do winget" — por exemplo, algo
que não é um pacote instalável (uma feature do Windows como Hyper-V, uma
fonte, um git hook) — aí sim vale generalizar o `enabled: true/false` que
hoje existe para `githubDesktop`/`vscodeMssql`/`docker` em algo mais
amplo. `vscodeMssql` já é um primeiro sinal nessa direção — usa
`extensionId` em vez de `packageId`, porque não é instalado via winget,
mas ainda cabe na mesma forma de `enabled: true/false`, então não
disparou generalização nenhuma por si só. Até aparecer algo que realmente
não caiba nesse formato, adicionar uma abstração maior é resolver um
problema hipotético.

## Histórico de decisões técnicas (por que o código é assim)

Registro de bugs reais encontrados durante o desenvolvimento e a decisão
técnica que resultou deles — para não serem redescobertos por tentativa e
erro no futuro.

**BOM UTF-8 obrigatório em todo `.ps1`.** Sem BOM, o Windows PowerShell
5.1 (não só o PowerShell 7) interpreta o arquivo no codepage padrão do
sistema em vez de UTF-8. Um caractere acentuado ou travessão (`—`) pode
virar, byte a byte, um caractere de aspas espúrio no meio do script,
quebrando o parser várias linhas depois do caractere real — o erro
reportado (`string sem terminador`) não aponta pra causa real. Todo script
deste projeto é salvo com BOM por esse motivo; `CONTRIBUTING.md` reforça
isso como checklist de PR.

**`Format-ProcessArgument` em vez de `ProcessStartInfo.ArgumentList`.**
`ArgumentList` (a API "correta" e moderna do .NET para evitar bugs de
quoting) só existe no .NET Core/5+ — o runtime do PowerShell 7. No
Windows PowerShell 5.1 (.NET Framework), essa propriedade não existe;
chamá-la falha com "Cannot call a method on a null-valued expression".
Como o projeto precisa funcionar nos dois runtimes (nem todo usuário vai
rodar `pwsh`), a solução foi implementar escape manual de argumentos
(`Format-ProcessArgument`) que funciona em ambos, em vez de depender de
uma API mais nova.

**`--path cache=<valor>`, não `--downloadCache`.** O bootstrap do Visual
Studio não tem um parâmetro chamado `--downloadCache` — isso foi uma
suposição por analogia que nunca existiu na documentação oficial. O
parâmetro real para configurar o local de cache de pacotes é
`--path cache="<caminho>"`. Usar o nome errado falhava silenciosamente
com exit code 87 (`ERROR_INVALID_PARAMETER`), sem indicar qual parâmetro
era o problema.

**`Microsoft.VisualStudio.Community`, não `Microsoft.VisualStudio.2026.Community`,
como ID do winget.** O winget resolve a versão mais recente do canal
Stable automaticamente a partir do ID sem o ano — o pacote com o ano no
nome nunca existiu no repositório do winget.

**`.wslconfig` com limite explícito de memória.** Sem isso, o WSL2 pode
reivindicar até ~50% da RAM total sob demanda e não devolver
imediatamente, competindo com o Visual Studio e o navegador. A fórmula
usada (`Get-RecommendedWslMemoryGB`: 40% da RAM total, piso de 2GB) é uma
regra prática, não uma constante da Microsoft — ajustável por máquina via
`00-setup-profile.ps1` ou edição direta de `tools.json`.

**Encoding de saída de processos externos em `validate.ps1`.**
`[Console]::OutputEncoding` precisa ser forçado para UTF-8 antes de
capturar stdout de `dotnet`/`git`, ou saída acentuada aparece corrompida
nos relatórios no Windows PowerShell (o sintoma era texto como
`N├úo h├í` no lugar de `Não há`).

**`Invoke-Step` reseta `$LASTEXITCODE` antes de cada etapa, e todo script
de etapa termina com `exit 0`/`exit 1` explícito.** `$LASTEXITCODE` no
PowerShell só é atualizado por invocação direta de um executável nativo
(`git --version`, `& winget ...`) — não por chamadas via
`System.Diagnostics.Process` (como o `Invoke-LoggedProcess` deste
projeto usa) nem pelo simples retorno normal de uma função. Isso causou
um bug real: `Test-WingetPackageInstalled` chama `& winget list` para
checar idempotência, e quando o pacote checado **não** está instalado
(resultado normal e esperado dessa checagem), o `winget list` retorna
exit code diferente de zero. Esse valor ficava em `$LASTEXITCODE` sem
nunca ser resetado, e vazava para fora do script — `install.ps1`
interpretava essa "sujeira" como se a etapa inteira tivesse falhado,
mesmo quando ela tinha terminado com sucesso completo. A correção tem
duas partes: `Test-WingetPackageInstalled` reseta `$LASTEXITCODE = 0`
depois de normalizar o resultado num booleano (o exit code bruto do
`winget list` é um detalhe de implementação interno, não deveria vazar);
e todo script de etapa termina com `exit 0`/`exit 1` explícito, para que
seu exit code reflita deterministicamente o resultado do script, não um
resíduo de qualquer chamada nativa feita em algum ponto no meio dele.

**`--wait` não é válido em `vs_installer.exe modify` direto, só no
bootstrapper via winget.** O comando `modify`, quando chamado diretamente
contra `vs_installer.exe` (usado para atualizar uma instalação já
existente, via `vswhere`), rejeita a flag `--wait` com exit code 87
("Option 'wait' is unknown") — a própria mensagem de erro lista as opções
válidas, e `--wait` não está entre elas. Isso é diferente do fluxo de
instalação nova via winget, cujo `--override` aceita `--wait` porque ali
quem processa a flag é o bootstrapper (`vs_Community.exe`), uma interface
distinta do `setup.exe modify`. A flag foi removida do branch de
`modify`; não há perda de comportamento, porque `Invoke-LoggedProcess` já
bloqueia até o processo terminar via `WaitForExit()`, independente de
qualquer flag interna do instalador.

**Azure Data Studio substituído pela extensão MSSQL do VS Code — não era
um bug de ID, era um produto aposentado.** `winget install
Microsoft.AzureDataStudio` passou a retornar "No package found matching
input criteria" — a causa não era um ID incorreto (o ID sempre esteve
certo), mas sim que a Microsoft aposentou oficialmente o Azure Data
Studio em 28/02/2026 (sem mais atualizações ou correções de segurança), e
o pacote parece ter sido removido do repositório do winget depois disso.
O caminho de substituição recomendado pela própria Microsoft é a
extensão MSSQL para VS Code, que tem instalação por linha de comando
estável (`code --install-extension ms-mssql.mssql`) — isso também serviu
como o "segundo caso de uso real" que justificou puxar do Roadmap a ideia
de provisionar extensões do VS Code. Lição prática: quando um pacote que
antes funcionava passa a não ser encontrado pelo winget, vale checar se o
produto ainda existe antes de assumir que é erro de digitação no ID.

**`Resolve-ExecutablePath` antes de todo `Invoke-LoggedProcess` — .NET
`Process.Start()` não resolve `.cmd`/`.bat` como o PowerShell resolve.**
O comando `code` do VS Code no Windows é um script batch (`code.cmd`),
não um `.exe`. Chamar `code --list-extensions` direto no PowerShell
funciona (o PowerShell aplica a mesma lógica de PATHEXT que o `cmd.exe`
usaria), mas passar `"code"` como `FileName` para
`System.Diagnostics.ProcessStartInfo` falha com "não pode encontrar o
arquivo especificado" — essa API do .NET só localiza o arquivo exato,
sem tentar extensões alternativas. `winget`/`git`/`dotnet` nunca
expuseram esse bug por serem `.exe` reais; a extensão MSSQL do VS Code
foi a primeira ferramenta do projeto cujo ponto de entrada é um shim
`.cmd`, e é exatamente o tipo de coisa comum em ferramentas de CLI do
ecossistema Node/npm no Windows. A correção resolve o nome do comando
para o caminho completo via `Get-Command` (que já entende PATHEXT) antes
de montar o `ProcessStartInfo`, centralizada em `Invoke-LoggedProcess`
para qualquer ferramenta futura com o mesmo formato se beneficiar
automaticamente, sem precisar de correção caso a caso.

**Windows Terminal: `settings.json` é JSONC, não JSON — decisão
consciente de aceitar perda de comentários em troca de configuração
programática.** O `ConvertFrom-Json` nativo do PowerShell não entende
comentários `//`, que o `settings.json` do Windows Terminal usa
extensivamente no template padrão. Duas opções foram consideradas: (1)
não tocar no arquivo programaticamente, só documentar os valores
recomendados para configuração manual (mesma abordagem do `.vssettings`
do VS); (2) implementar um parser JSONC completo. Optamos por um meio
termo pragmático: `ConvertFrom-Jsonc` remove comentários por heurística
de regex (linha cujo primeiro token é `//`), suficiente para o caso real
(o template padrão do Windows Terminal usa comentários de linha inteira,
não comentários no fim de uma linha de valor), com a limitação declarada
explicitamente no código e no README, mais backup obrigatório antes de
qualquer escrita via `Write-ConfigFileIfDifferent`. Diferente do
`.vssettings` do VS (que exige um passo `devenv /ResetSettings` sem
alternativa de edição direta), o `settings.json` do Terminal é só um
arquivo JSON que este projeto já controla — editar programaticamente com
uma limitação documentada foi considerado melhor trade-off do que exigir
mais um passo manual.

**`Write-ConfigFileIfDifferent` extraído de `04-install-docker.ps1`
quando surgiu o segundo uso real idêntico.** O padrão "comparar conteúdo
existente, fazer backup timestampado se diferente, escrever" já existia
inline no script do Docker (para o `.wslconfig`) antes do Windows
Terminal precisar do mesmo padrão exato para o `settings.json`. Esse foi
o segundo caso de uso real que justificou a extração para `helpers.ps1`,
seguindo o mesmo critério já usado para `Get-RecommendedWslMemoryGB` —
generalizar só quando o segundo uso aparece, não antecipadamente.

**Shell (Oh My Posh + Nerd Font + PSReadLine): `$PROFILE` nunca é
sobrescrito por inteiro, diferente de `.wslconfig`/`settings.json`.**
Esses dois arquivos são propriedade do projeto (o valor esperado é
sempre conhecido, o resto do arquivo não importa), então
`Write-ConfigFileIfDifferent` os sobrescreve por completo com backup. O
`$PROFILE` do PowerShell é diferente — é um arquivo que o usuário edita
livremente com seu próprio conteúdo, e não temos como saber o que mais
existe lá. Sobrescrever o arquivo inteiro destruiria customização do
usuário sem aviso. A solução foi `Set-ManagedProfileBlock`: insere/
atualiza só um bloco delimitado por marcadores (`# >>> DevWorkstation-Shell
>>> ... <<<`), deixando o resto do arquivo intocado — mesmo padrão que
ferramentas como `nvm`, `conda` ou `oh-my-zsh` usam nos próprios arquivos
de shell rc, adaptado para PowerShell. Isso é uma categoria de edição de
arquivo genuinamente diferente das duas que já existiam no projeto
(sobrescrita completa vs. edição cirúrgica de bloco), então não foi
generalizada em cima de `Write-ConfigFileIfDifferent` — são funções
separadas com contratos diferentes.

**Nerd Font instalada via `oh-my-posh font install`, não manualmente.**
Instalar uma fonte "na mão" no Windows via script exigiria copiar o
arquivo `.ttf`/`.otf` para a pasta de fontes e registrar no Registro do
Windows (`HKLM/HKCU...\Fonts`) — frágil e fácil de fazer errado. O
próprio Oh My Posh já expõe um subcomando (`font install`) que faz isso
de forma testada e mantida pelos autores da ferramenta; delegar para ele
evitou reconstruir essa lógica.

**`defaultProfile` do Windows Terminal precisa apontar pro pwsh
explicitamente, senão o Oh My Posh "some".** Configurar
`profiles.defaults` (fonte, acrílico, starting directory) afeta todos os
perfis do Windows Terminal — Windows PowerShell 5.1, PowerShell 7, CMD.
Mas `09-configure-shell.ps1` só escreve o bloco do Oh My Posh/PSReadLine
no `$PROFILE` do **pwsh** (`$PROFILE.CurrentUserAllHosts` resolve para um
caminho diferente em cada host — `Documents\PowerShell\profile.ps1` no
pwsh vs. `Documents\WindowsPowerShell\profile.ps1` no 5.1). Sem forçar o
`defaultProfile`, o Windows Terminal continua abrindo o Windows
PowerShell 5.1 por padrão (comportamento de fábrica), então o usuário via
a fonte nova funcionando mas o prompt do Oh My Posh nunca aparecia — o
sintoma parecia "o tema não carregou", mas a causa real era "abriu o
shell errado". A correção busca o GUID do perfil do pwsh dentro do
próprio `settings.json` (via `source: "Windows.Terminal.PowershellCore"`,
o identificador do gerador de perfil dinâmico do pwsh), nunca um GUID
hardcoded — GUIDs de perfil podem variar entre instalações.

**Oh My Posh: tema referenciado por nome, não por
`$env:POSH_THEMES_PATH\<tema>.omp.json` — o path antigo produz "CONFIG
NOT FOUND" no prompt.** A documentação histórica do Oh My Posh (e boa
parte dos tutoriais ainda em circulação, incluindo a própria Microsoft
Learn) usa `--config "$env:POSH_THEMES_PATH\jandedobbeleer.omp.json"`.
Isso parou de funcionar para instalações via winget: o pacote distribuído
é um MSIX, que não inclui mais os arquivos de tema localmente nem define
`POSH_THEMES_PATH` (limitação da própria plataforma MSIX, confirmada
pelos mantenedores do projeto). Com a variável vazia, o path monta
errado (`\jandedobbeleer.omp.json`, sem prefixo válido), e em vez de um
erro que para a execução, o Oh My Posh silenciosamente renderiza um
segmento de erro (`CONFIG NOT FOUND`) dentro do próprio prompt — o
sintoma engana, porque o resto do prompt (cores, segmentos de git/pasta)
continua aparecendo normalmente, então parece "quase funcionando" em vez
de claramente quebrado. A correção é referenciar o tema só pelo nome
(`--config "jandedobbeleer"`, sem path nem extensão) — o próprio Oh My
Posh resolve e cacheia o tema.

**`Ensure-Directory` loga quando cria uma pasta — silêncio mascarou um
erro de configuração real.** `paths.repos` em `workloads.json` continha
`D:\Repos`, mas os projetos reais do usuário viviam em `D:\Dev\Repos` —
um valor desatualizado desde uma fase bem inicial do projeto, antes da
estrutura real de pastas estar clara. `01-install-vs.ps1` chama
`Ensure-Directory` nesse path, e o helper criava a pasta faltante sem
nenhum log — então `D:\Repos` (vazia) foi criada silenciosamente,
convivendo ao lado de `D:\Dev` no Explorer sem ninguém notar. O sintoma só
apareceu bem mais tarde, numa camada totalmente diferente do projeto (o
Windows Terminal configurado para abrir em `paths.repos`): `cd work`
falhava porque a pasta `D:\Repos` de fato existia, mas estava vazia — o
`work` de verdade ficava em `D:\Dev\Repos\Work`. Um path errado que
deveria ter falhado ruidosamente (pasta não existe) foi silenciosamente
"consertado" pela criação automática, adiando a descoberta do erro real.
Lição: qualquer efeito colateral visível no disco do usuário (criar
pasta, mover arquivo) deve ser logado sempre, mesmo em operações
consideradas "auxiliares" — o custo de um log a mais é baixo, o custo de
mascarar um erro de configuração é alto e difícil de rastrear depois.

## Quando propor uma abstração nova

Antes de abrir uma Issue propondo uma camada genérica nova (provider
abstrato, sistema de plugins, pipeline declarativo, manifesto universal
de features), responda:

1. **Existe um segundo caso de uso real hoje**, não hipotético, que a
   abstração resolveria?
2. A versão sem abstração (mais um `if`, mais um campo no JSON, mais um
   script numerado) já ficou **comprovadamente** difícil de manter, ou
   isso é uma preocupação antecipada?
3. A generalização proposta ainda é compatível com "qualquer contribuidor
   entende o script lendo de cima a baixo, sem aprender uma DSL nova"?

Se a resposta a qualquer uma for "não" ou "não tenho certeza", a resposta
correta é registrar a ideia no Roadmap do `README.md` e esperar o segundo
caso de uso real aparecer — não implementar preventivamente.
