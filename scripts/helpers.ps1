<#
    helpers.ps1
    Funções reutilizáveis compartilhadas por todos os scripts de instalação.
    Não é executado diretamente — é dot-sourced pelos outros scripts.

    Observação de nomenclatura: evitamos sobrescrever os cmdlets nativos
    Write-Error/Write-Warning (usar os mesmos nomes causaria recursão e
    mascararia o comportamento padrão do PowerShell), por isso os nomes
    aqui são Write-StepLog, Write-WarnLog, Write-ErrorLog, etc.
#>

$script:LogFile = $null

function Initialize-Logging {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $LogDirectory,
        [Parameter(Mandatory)] [string] $StepName
    )
    Ensure-Directory -Path $LogDirectory
    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $script:LogFile = Join-Path $LogDirectory "$timestamp-$StepName.log"
    "=== Log iniciado em $(Get-Date) para etapa '$StepName' ===" | Out-File -FilePath $script:LogFile -Encoding utf8
    return $script:LogFile
}

function Write-Log {
    param([string] $Message)
    if ($script:LogFile) {
        "[$(Get-Date -Format 'HH:mm:ss')] $Message" | Out-File -FilePath $script:LogFile -Append -Encoding utf8
    }
}

function Write-StepLog {
    param([Parameter(Mandatory)] [string] $Message)
    Write-Host ">> $Message" -ForegroundColor Cyan
    Write-Log "STEP: $Message"
}

function Write-SuccessLog {
    param([Parameter(Mandatory)] [string] $Message)
    Write-Host "[OK] $Message" -ForegroundColor Green
    Write-Log "SUCCESS: $Message"
}

function Write-WarnLog {
    param([Parameter(Mandatory)] [string] $Message)
    Write-Host "[AVISO] $Message" -ForegroundColor Yellow
    Write-Log "WARNING: $Message"
}

function Write-ErrorLog {
    param([Parameter(Mandatory)] [string] $Message)
    Write-Host "[ERRO] $Message" -ForegroundColor Red
    Write-Log "ERROR: $Message"
}

function Start-Step {
    param([Parameter(Mandatory)] [string] $Name)
    Write-StepLog "Iniciando: $Name"
    return @{ Name = $Name; StartedAt = Get-Date }
}

function Stop-Step {
    param([Parameter(Mandatory)] [hashtable] $StepContext)
    $elapsed = (Get-Date) - $StepContext.StartedAt
    Write-SuccessLog "Concluído: $($StepContext.Name) ($([math]::Round($elapsed.TotalSeconds, 1))s)"
}

function Invoke-Step {
    <#
        Roda um script de etapa (ex.: 05-install-git.ps1) e valida o
        resultado via $LASTEXITCODE, com duas proteções:

        1. Reseta $LASTEXITCODE = 0 ANTES de rodar — evita que um valor
           "fantasma" deixado por uma etapa anterior (ou por qualquer
           comando nativo rodado antes) seja lido como se pertencesse a
           esta etapa.
        2. Depois de rodar, só falha se $LASTEXITCODE for diferente de
           zero — cada script de etapa é responsável por terminar com
           'exit 0' explícito no sucesso (ver ARCHITECTURE.md), então
           esse valor reflete o resultado real do script, não um resíduo
           de alguma chamada nativa interna (ex.: 'winget list' retornando
           não-zero para "pacote não encontrado" durante uma checagem de
           idempotência que já foi tratada dentro do próprio script).

        Isso já corrigiu um bug real: uma etapa bem-sucedida (Git/GitHub
        Desktop) sendo reportada como falha por causa de um exit code
        interno de uma checagem 'winget list' que nunca tinha sido
        resetado.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $ScriptPath,
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [string] $StepDescription
    )
    $global:LASTEXITCODE = 0
    & $ScriptPath -RepoRoot $RepoRoot
    if ($LASTEXITCODE -ne 0) {
        throw "$StepDescription retornou exit code $LASTEXITCODE"
    }
}

function Ensure-LocalConfig {
    <#
        Garante que existe uma config PESSOAL (ex.: workloads.json) a
        partir do template versionado (ex.: workloads.example.json). Se o
        arquivo pessoal já existir, não mexe nele — nunca sobrescreve
        customização do usuário. Se não existir, copia do exemplo e avisa,
        porque os valores do exemplo (paths, RAM do WSL2) são de outra
        máquina e quase certamente precisam de ajuste.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [string] $FileName
    )
    $localPath = Join-Path $RepoRoot "config\$FileName"
    $examplePath = Join-Path $RepoRoot "config\$($FileName -replace '\.json$', '.example.json')"

    if (Test-Path $localPath) {
        return $localPath
    }

    if (-not (Test-Path $examplePath)) {
        throw "Nem $FileName nem o template $($FileName -replace '\.json$', '.example.json') existem em config/. Projeto corrompido ou incompleto."
    }

    Copy-Item -Path $examplePath -Destination $localPath
    Write-WarnLog "$FileName não existia — copiado de $(Split-Path $examplePath -Leaf). REVISE os valores (paths, RAM do WSL2, workloads) antes de confiar na instalação."
    return $localPath
}

function Get-RecommendedWslMemoryGB {
    <#
        Calcula a RAM recomendada para o WSL2 a partir da RAM total da
        máquina: 40% do total, com piso de 2GB. Extraído para helpers.ps1
        (em vez de ficar inline no wizard) para ser testável sem precisar
        rodar Get-CimInstance de verdade.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [int] $TotalRamGB)
    return [math]::Max(2, [math]::Floor($TotalRamGB * 0.4))
}

function Write-ConfigFileIfDifferent {
    <#
        Escreve $Content em $Path, mas só se for diferente do que já está
        lá — se o arquivo existir com conteúdo diferente, faz backup
        (timestampado) antes de sobrescrever; nunca sobrescreve
        silenciosamente uma customização do usuário sem preservar cópia.

        Extraído do padrão que já existia inline em 04-install-docker.ps1
        (para o .wslconfig) quando surgiu um segundo uso real idêntico
        (settings.json do Windows Terminal em 08-install-terminal.ps1) —
        exatamente o critério de generalização descrito em
        ARCHITECTURE.md: só abstrair quando há um segundo caso de uso
        real, não antes.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Content,
        [string] $Description = (Split-Path $Path -Leaf)
    )
    if (Test-Path $Path) {
        $existingContent = Get-Content $Path -Raw
        if ($existingContent.Trim() -eq $Content.Trim()) {
            Write-StepLog "$Description já está com os valores esperados. Nada a fazer."
            return $false
        }
        $backupPath = "$Path.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
        Copy-Item $Path $backupPath
        Write-WarnLog "$Description existente era diferente — backup salvo em $backupPath antes de sobrescrever."
        $Content | Out-File -FilePath $Path -Encoding utf8 -Force
        return $true
    }
    else {
        $Content | Out-File -FilePath $Path -Encoding utf8 -Force
        Write-StepLog "$Description criado em $Path"
        return $true
    }
}

function ConvertFrom-Jsonc {
    <#
        Converte JSONC (JSON com comentários // de linha inteira, formato
        usado pelo settings.json do Windows Terminal) para um objeto
        PowerShell. ConvertFrom-Json nativo não entende comentários.

        LIMITAÇÃO CONHECIDA E ACEITA: a remoção de comentários é uma
        heurística por regex (linha cujo primeiro token não-espaço é
        '//'), não um parser JSONC completo. Comentários no fim de uma
        linha de valor (ex.: `"opacity": 100, // nota`) NÃO são
        removidos corretamente e podem quebrar o parsing — por isso
        08-install-terminal.ps1 sempre faz backup do arquivo original
        antes de reescrever, e avisa se o parsing falhar em vez de
        prosseguir silenciosamente.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $JsoncContent)
    $stripped = ($JsoncContent -split "`n") | Where-Object { $_.TrimStart() -notmatch '^//' } | Out-String
    return $stripped | ConvertFrom-Json
}

function Set-ManagedProfileBlock {
    <#
        Insere/atualiza um bloco de texto marcado dentro de um arquivo que
        NÃO é de propriedade exclusiva deste projeto — como $PROFILE do
        PowerShell, que o usuário também edita manualmente. Diferente de
        Write-ConfigFileIfDifferent (que sobrescreve o arquivo inteiro,
        apropriado para .wslconfig/settings.json que este projeto já
        controla por completo), aqui só o conteúdo entre marcadores é
        tocado — o resto do arquivo (customização própria do usuário)
        fica intocado.

        Sempre faz backup antes de qualquer modificação de um arquivo
        pré-existente, mesmo que só o bloco marcado esteja sendo alterado.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $BlockContent,
        [string] $MarkerName = "DevWorkstation"
    )
    $startMarker = "# >>> $MarkerName >>>"
    $endMarker = "# <<< $MarkerName <<<"
    $block = "$startMarker`n$BlockContent`n$endMarker"

    if (-not (Test-Path $Path)) {
        $dir = Split-Path $Path -Parent
        if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $block | Out-File -FilePath $Path -Encoding utf8
        return $true
    }

    $existing = Get-Content $Path -Raw
    $startIdx = $existing.IndexOf($startMarker)
    $endIdx = $existing.IndexOf($endMarker)

    if ($startIdx -ge 0 -and $endIdx -ge $startIdx) {
        $existingBlock = $existing.Substring($startIdx, $endIdx + $endMarker.Length - $startIdx)
        if ($existingBlock.Trim() -eq $block.Trim()) {
            return $false
        }
        $backupPath = "$Path.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
        Copy-Item $Path $backupPath
        $newContent = $existing.Substring(0, $startIdx) + $block + $existing.Substring($endIdx + $endMarker.Length)
        $newContent | Out-File -FilePath $Path -Encoding utf8 -Force
        return $true
    }
    else {
        $backupPath = "$Path.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
        Copy-Item $Path $backupPath
        ($existing.TrimEnd() + "`n`n" + $block + "`n") | Out-File -FilePath $Path -Encoding utf8 -Force
        return $true
    }
}

function Test-FontInstalled {
    <#
        Checa se uma fonte já está instalada, procurando arquivos cujo
        nome contenha $NamePattern nas duas pastas de fontes possíveis
        (por usuário — onde 'oh-my-posh font install' instala sem exigir
        elevação — e a pasta de sistema). Heurística por nome de arquivo,
        não uma checagem de fonte registrada de verdade, mas suficiente
        para idempotência aqui.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $NamePattern)
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA "Microsoft\Windows\Fonts"),
        (Join-Path $env:WINDIR "Fonts")
    )
    foreach ($dir in $candidates) {
        if (Test-Path $dir) {
            $found = Get-ChildItem -Path $dir -Filter "*$NamePattern*" -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($found) { return $true }
        }
    }
    return $false
}

function Ensure-Directory {
    <#
        Cria $Path se não existir. SEMPRE loga quando cria (Write-WarnLog,
        não silencioso) — criar uma pasta nova é um efeito colateral real
        e visível no disco do usuário, não um detalhe interno. Isso já
        mascarou um erro de configuração real neste projeto: um
        paths.repos digitado errado ("D:\Repos" em vez de "D:\Dev\Repos")
        fez este helper criar uma pasta D:\Repos vazia sem nenhum aviso,
        e só apareceu como problema bem depois, quando o Windows Terminal
        abriu lá e comandos como 'cd work' falhavam por a pasta esperada
        não existir ali. Ver ARCHITECTURE.md.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path)
    if (-not (Test-Path -Path $Path)) {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
        Write-WarnLog "Pasta não existia e foi criada: $Path — confirme que este é o caminho certo (erro de digitação em workloads.json/tools.json criaria uma pasta errada silenciosamente sem este aviso)."
    }
}

function Test-WingetPackageInstalled {
    <#
        Checa idempotência via 'winget list' para apps que não expõem um
        comando de terminal próprio (GUI puro, como GitHub Desktop e Azure
        Data Studio) — diferente do Test-CommandExists, que só funciona
        para ferramentas de linha de comando (git, docker, etc.).

        IMPORTANTE: 'winget list' retorna exit code diferente de zero
        quando o pacote NÃO é encontrado — que é um resultado normal e
        esperado aqui (é literalmente o que estamos checando). Sem reset,
        esse exit code fica em $LASTEXITCODE e pode ser lido erroneamente
        por código chamador mais tarde (ex.: install.ps1 checando o exit
        code de um script inteiro) como se o SCRIPT tivesse falhado,
        quando na verdade foi só uma checagem interna já tratada aqui.
        Isso já causou uma instalação bem-sucedida ser reportada como
        falha — por isso o reset explícito abaixo.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $PackageId)
    try {
        $output = & winget list --id $PackageId --exact --accept-source-agreements 2>&1 | Out-String
        $global:LASTEXITCODE = 0
        return ($output -match [regex]::Escape($PackageId))
    }
    catch {
        $global:LASTEXITCODE = 0
        return $false
    }
}

function Test-CommandExists {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Name)
    return [bool](Get-Command -Name $Name -ErrorAction SilentlyContinue)
}

function Format-ProcessArgument {
    <#
        Escapa um argumento para uso seguro em ProcessStartInfo.Arguments.
        Só envolve em aspas quando o argumento contém espaço (nenhum valor
        usado neste projeto contém aspas internas, então não precisamos do
        algoritmo completo de escape de barras invertidas do Win32).

        Por que isso existe em vez de ProcessStartInfo.ArgumentList: essa
        propriedade só existe no .NET Core/5+ (runtime do PowerShell 7).
        No Windows PowerShell 5.1 (.NET Framework), ArgumentList não existe
        e a chamada falha com "Cannot call a method on a null-valued
        expression" — por isso montamos a string manualmente aqui, de um
        jeito que funciona nos dois runtimes.
    #>
    param([Parameter(Mandatory)] [string] $Argument)
    if ($Argument -match '\s') {
        return '"' + ($Argument -replace '"', '\"') + '"'
    }
    return $Argument
}

function Resolve-ExecutablePath {
    <#
        Resolve um nome de comando (ex.: "code") para o caminho completo
        do executável real (ex.: "C:\...\bin\code.cmd"), usando o mesmo
        mecanismo de busca do PowerShell (Get-Command, que já entende
        PATHEXT — .exe, .cmd, .bat).

        Por que isso é necessário: ProcessStartInfo/System.Diagnostics.Process
        (usado por Invoke-LoggedProcess) NÃO faz a mesma resolução de
        extensão que o PowerShell faz ao interpretar um comando nativo.
        Ferramentas cujo ponto de entrada é um script .cmd/.bat — como o
        `code` do VS Code, que é um wrapper batch, não um .exe — falham
        com "não pode encontrar o arquivo especificado" quando passadas
        como FileName cru para o Process do .NET, mesmo estando no PATH e
        funcionando normalmente quando chamadas direto no PowerShell (ex.:
        `code --list-extensions`). winget/git/dotnet nunca teriam esse
        problema por serem .exe reais, mas qualquer ferramenta futura
        baseada em Node/npm (shim .cmd é o padrão nesse ecossistema no
        Windows) teria o mesmo bug — por isso a resolução é centralizada
        aqui, não corrigida caso a caso.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Name)
    $cmd = Get-Command -Name $Name -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source) {
        return $cmd.Source
    }
    # Não resolvido via Get-Command (ex.: já é um caminho absoluto) —
    # devolve como veio; ProcessStartInfo lida bem com caminhos completos.
    return $Name
}

function Invoke-LoggedProcess {
    <#
        Executa um processo externo, redireciona stdout/stderr para o log
        e lança exceção se o exit code for diferente de zero — usado por
        todos os scripts para garantir que falhas silenciosas não passem.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $FilePath,
        [Parameter(Mandatory)] [string[]] $ArgumentList,
        [string] $Description = $FilePath
    )
    Write-StepLog "Executando: $Description"
    Write-Log "CMD: $FilePath $($ArgumentList -join ' | ')"

    $resolvedFilePath = Resolve-ExecutablePath -Name $FilePath

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $resolvedFilePath
    $psi.Arguments = (($ArgumentList | ForEach-Object { Format-ProcessArgument $_ }) -join ' ')
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    $proc.Start() | Out-Null

    $stdout = $proc.StandardOutput.ReadToEnd()
    $stderr = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()

    if ($stdout) { Write-Log "STDOUT: $stdout" }
    if ($stderr) { Write-Log "STDERR: $stderr" }

    if ($proc.ExitCode -ne 0) {
        Write-ErrorLog "$Description falhou com exit code $($proc.ExitCode). Veja $script:LogFile"
        throw "Falha ao executar: $Description (exit code $($proc.ExitCode))"
    }

    return $stdout
}

function Get-VSWherePath {
    <#
        Localiza o vswhere.exe, utilitário oficial da Microsoft para
        detectar instalações existentes do Visual Studio. É instalado
        junto com o VS Installer, independente do produto/edição.
    #>
    $path = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
    if (Test-Path $path) { return $path }
    return $null
}

function New-VsConfigFile {
    <#
        Gera o arquivo .vsconfig (formato exigido pelo VS Installer) a
        partir de config/workloads.json, que passa a ser a ÚNICA fonte de
        verdade. Elimina o risco de workloads.json e visualstudio.vsconfig
        ficarem dessincronizados — o .vsconfig é sempre um artefato
        derivado, gerado a cada execução, e não é versionado no Git.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [pscustomobject] $Config,
        [Parameter(Mandatory)] [string] $OutputPath
    )

    $vsconfig = [ordered]@{
        version    = "1.0"
        components = $Config.workloads
    }

    $vsconfig | ConvertTo-Json -Depth 5 | Out-File -FilePath $OutputPath -Encoding utf8
    Write-Log "vsconfig gerado em $OutputPath a partir de workloads.json"
    return $OutputPath
}

function Assert-ManifestCompatible {
    <#
        Confere se o manifest.json (versão/canal esperados do VS) é
        compatível com o que está sendo instalado, evitando que o script
        rode silenciosamente contra uma versão incompatível no futuro.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [pscustomobject] $Config
    )

    $manifestPath = Join-Path $RepoRoot "config\manifest.json"
    if (-not (Test-Path $manifestPath)) {
        Write-WarnLog "manifest.json não encontrado — pulando checagem de compatibilidade de versão."
        return
    }

    $manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json

    if ($manifest.productId -and $manifest.productId -ne $Config.productId) {
        throw "manifest.json espera productId '$($manifest.productId)' mas workloads.json define '$($Config.productId)'. Corrija antes de continuar."
    }
    if ($manifest.channelId -and $manifest.channelId -ne $Config.channelId) {
        throw "manifest.json espera channelId '$($manifest.channelId)' mas workloads.json define '$($Config.channelId)'. Corrija antes de continuar."
    }

    Write-Log "manifest.json compatível: $($manifest.productId) / $($manifest.channelId) / $($manifest.version)"
}

function Get-ExistingVSInstallation {
    <#
        Retorna o objeto de instalação existente (via vswhere -format json)
        ou $null se não houver nenhuma instância do VS 2026 instalada.
        Base real da idempotência do 01-install-vs.ps1.
    #>
    [CmdletBinding()]
    param([string] $ProductId = "Microsoft.VisualStudio.Product.Community")

    $vswhere = Get-VSWherePath
    if (-not $vswhere) {
        Write-WarnLog "vswhere.exe não encontrado — assumindo que não há instalação prévia."
        return $null
    }

    $json = & $vswhere -products $ProductId -format json 2>$null
    if (-not $json) { return $null }

    $installations = $json | ConvertFrom-Json
    if ($installations -and $installations.Count -gt 0) {
        return $installations[0]
    }
    return $null
}
