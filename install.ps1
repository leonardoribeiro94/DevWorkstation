#Requires -RunAsAdministrator
<#
    install.ps1
    Orquestrador: roda as nove etapas em sequência, abortando no primeiro
    erro. Cada etapa tem seu próprio log em logs/, então uma falha pode
    ser diagnosticada isoladamente sem reler o processo inteiro.

    A ordem de execução aqui (Git/SDKs/VS/extensões/config/Docker/MSSQL/
    Terminal/Shell) é a ordem lógica para uma máquina do zero, mas os NOMES
    dos arquivos em scripts/ não foram renumerados para bater com essa
    ordem — os scripts 01-04 já existiam e já foram usados manualmente
    (ex.: rodar só o Docker de forma isolada), então preservamos os nomes
    para não quebrar esse hábito. A ordem real de execução é definida
    aqui, não pelo prefixo numérico do arquivo.

    Uso:
        .\install.ps1                       # roda tudo
        .\install.ps1 -SkipExtensions       # pula extensões do VS
        .\install.ps1 -SkipConfigure        # pula import de .vssettings
        .\install.ps1 -SkipDocker           # pula Docker Desktop
        .\install.ps1 -SkipGit              # pula Git/GitHub Desktop
        .\install.ps1 -SkipDotNetSdks       # pula SDKs .NET avulsos
        .\install.ps1 -SkipMssqlExtension   # pula extensão MSSQL do VS Code
        .\install.ps1 -SkipTerminal         # pula Windows Terminal
        .\install.ps1 -SkipShell            # pula Oh My Posh/Nerd Font/PSReadLine
#>
[CmdletBinding()]
param(
    [switch] $SkipExtensions,
    [switch] $SkipConfigure,
    [switch] $SkipDocker,
    [switch] $SkipGit,
    [switch] $SkipDotNetSdks,
    [switch] $SkipMssqlExtension,
    [switch] $SkipTerminal,
    [switch] $SkipShell
)

$ErrorActionPreference = "Stop"
$repoRoot = $PSScriptRoot
$scriptsDir = Join-Path $repoRoot "scripts"

. (Join-Path $scriptsDir "helpers.ps1")

Write-Host ""
Write-Host "=== DevWorkstation — Instalação da Workstation ===" -ForegroundColor Magenta
Write-Host ""

try {
    if (-not $SkipGit) {
        Write-StepLog "[1/9] Git + GitHub Desktop"
        Invoke-Step -ScriptPath (Join-Path $scriptsDir "05-install-git.ps1") -RepoRoot $repoRoot -StepDescription "Etapa Git"
    }
    else {
        Write-WarnLog "[1/9] Git/GitHub Desktop pulados (-SkipGit)"
    }

    if (-not $SkipDotNetSdks) {
        Write-StepLog "[2/9] SDKs .NET avulsos"
        Invoke-Step -ScriptPath (Join-Path $scriptsDir "06-install-dotnet-sdks.ps1") -RepoRoot $repoRoot -StepDescription "Etapa SDKs .NET"
    }
    else {
        Write-WarnLog "[2/9] SDKs .NET pulados (-SkipDotNetSdks)"
    }

    Write-StepLog "[3/9] Instalação/modificação do Visual Studio"
    Invoke-Step -ScriptPath (Join-Path $scriptsDir "01-install-vs.ps1") -RepoRoot $repoRoot -StepDescription "Etapa 01 (VS)"

    if (-not $SkipExtensions) {
        Write-StepLog "[4/9] Instalação de extensões do VS"
        Invoke-Step -ScriptPath (Join-Path $scriptsDir "02-install-extensions.ps1") -RepoRoot $repoRoot -StepDescription "Etapa 02 (extensões)"
    }
    else {
        Write-WarnLog "[4/9] Extensões do VS puladas (-SkipExtensions)"
    }

    if (-not $SkipConfigure) {
        Write-StepLog "[5/9] Configuração pós-instalação do VS"
        Invoke-Step -ScriptPath (Join-Path $scriptsDir "03-configure-vs.ps1") -RepoRoot $repoRoot -StepDescription "Etapa 03 (config VS)"
    }
    else {
        Write-WarnLog "[5/9] Configuração do VS pulada (-SkipConfigure)"
    }

    if (-not $SkipDocker) {
        Write-StepLog "[6/9] Instalação do Docker Desktop"
        Invoke-Step -ScriptPath (Join-Path $scriptsDir "04-install-docker.ps1") -RepoRoot $repoRoot -StepDescription "Etapa 04 (Docker)"
    }
    else {
        Write-WarnLog "[6/9] Docker Desktop pulado (-SkipDocker)"
    }

    if (-not $SkipMssqlExtension) {
        Write-StepLog "[7/9] Instalação da extensão MSSQL do VS Code"
        Invoke-Step -ScriptPath (Join-Path $scriptsDir "07-install-vscode-mssql.ps1") -RepoRoot $repoRoot -StepDescription "Etapa MSSQL VS Code"
    }
    else {
        Write-WarnLog "[7/9] Extensão MSSQL do VS Code pulada (-SkipMssqlExtension)"
    }

    if (-not $SkipTerminal) {
        Write-StepLog "[8/9] Windows Terminal"
        Invoke-Step -ScriptPath (Join-Path $scriptsDir "08-install-terminal.ps1") -RepoRoot $repoRoot -StepDescription "Etapa Windows Terminal"
    }
    else {
        Write-WarnLog "[8/9] Windows Terminal pulado (-SkipTerminal)"
    }

    if (-not $SkipShell) {
        Write-StepLog "[9/9] Shell (Oh My Posh + Nerd Font + PSReadLine)"
        Invoke-Step -ScriptPath (Join-Path $scriptsDir "09-configure-shell.ps1") -RepoRoot $repoRoot -StepDescription "Etapa Shell"
    }
    else {
        Write-WarnLog "[9/9] Configuração de shell pulada (-SkipShell)"
    }

    Write-Host ""
    Write-SuccessLog "Instalação completa. Rode .\validate.ps1 para conferir o ambiente."
}
catch {
    Write-ErrorLog "Instalação abortada: $_"
    Write-Host "Verifique os logs em $repoRoot\logs para detalhes de qual etapa falhou." -ForegroundColor Red
    exit 1
}
finally {
    Write-Host ""
}
