#Requires -RunAsAdministrator
<#
    05-install-git.ps1
    Instala Git e GitHub Desktop via winget. Idempotente.

    Nota de arquitetura: se você está rodando este script, o Git
    provavelmente já existe (foi como você obteve este repo, a menos que
    tenha baixado via zip). Esta etapa importa de verdade ao provisionar
    uma máquina totalmente nova a partir do zip do projeto — cobre o caso
    "zero dependências prévias".
#>
[CmdletBinding()]
param(
    [string] $RepoRoot = (Split-Path -Parent $PSScriptRoot)
)

. (Join-Path $PSScriptRoot "helpers.ps1")

$logDir = Join-Path $RepoRoot "logs"
Initialize-Logging -LogDirectory $logDir -StepName "install-git" | Out-Null

$toolsPath = Ensure-LocalConfig -RepoRoot $RepoRoot -FileName "tools.json"
$tools = Get-Content $toolsPath -Raw | ConvertFrom-Json

if (-not (Test-CommandExists -Name "winget")) {
    Write-ErrorLog "winget não encontrado. Instale o 'App Installer' pela Microsoft Store e rode novamente."
    exit 1
}

# --- Git ---
$step = Start-Step -Name "Verificar Git"
if (Test-CommandExists -Name "git") {
    Write-StepLog "Git já instalado ($(git --version)). Pulando — idempotente."
    Stop-Step -StepContext $step
}
else {
    Stop-Step -StepContext $step
    $step = Start-Step -Name "Instalar Git via winget"
    try {
        Invoke-LoggedProcess -FilePath "winget" -ArgumentList @(
            "install", "--id", $tools.git.packageId, "--exact",
            "--accept-package-agreements", "--accept-source-agreements"
        ) -Description "winget install Git"
        Stop-Step -StepContext $step
    }
    catch {
        Write-ErrorLog "Falha ao instalar Git: $_"
        exit 1
    }
}

# --- GitHub Desktop ---
if ($tools.githubDesktop.enabled -eq $false) {
    Write-StepLog "GitHub Desktop desabilitado em tools.json (enabled: false). Pulando por escolha do usuário."
}
else {
    $step = Start-Step -Name "Verificar GitHub Desktop"
    if (Test-WingetPackageInstalled -PackageId $tools.githubDesktop.packageId) {
        Write-StepLog "GitHub Desktop já instalado. Pulando — idempotente."
        Stop-Step -StepContext $step
    }
    else {
        Stop-Step -StepContext $step
        $step = Start-Step -Name "Instalar GitHub Desktop via winget"
        try {
            Invoke-LoggedProcess -FilePath "winget" -ArgumentList @(
                "install", "--id", $tools.githubDesktop.packageId, "--exact",
                "--accept-package-agreements", "--accept-source-agreements"
            ) -Description "winget install GitHub Desktop"
            Stop-Step -StepContext $step
        }
        catch {
            Write-ErrorLog "Falha ao instalar GitHub Desktop: $_"
            exit 1
        }
    }
}

Write-SuccessLog "Etapa 05 (Git + GitHub Desktop) concluída."
exit 0
