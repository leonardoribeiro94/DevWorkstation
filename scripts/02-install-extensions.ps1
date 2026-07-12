<#
    02-install-extensions.ps1
    Instala extensões via VSIXInstaller.exe (modo silencioso).

    IMPORTANTE — limitação real desta etapa:
    O Marketplace do Visual Studio não oferece uma API estável de download
    direto de .vsix por linha de comando (as URLs de download variam por
    versão e mudam sem aviso). Este script assume que os pacotes .vsix já
    foram baixados manualmente uma vez e colocados em config/vsix/.
    Isso é mais confiável do que tentar automatizar o download, que quebra
    silenciosamente quando a Microsoft muda a estrutura do Marketplace.

    Como preparar (uma única vez, manual):
    1. Baixe os .vsix desejados em https://marketplace.visualstudio.com
       (botão "Download" na página de cada extensão).
    2. Coloque os arquivos em config/vsix/, com o nome do arquivo igual
       ao identificado em config/workloads.json -> extensions.install
#>
[CmdletBinding()]
param(
    [string] $RepoRoot = (Split-Path -Parent $PSScriptRoot)
)

. (Join-Path $PSScriptRoot "helpers.ps1")

$logDir = Join-Path $RepoRoot "logs"
Initialize-Logging -LogDirectory $logDir -StepName "install-extensions" | Out-Null

$workloadsPath = Ensure-LocalConfig -RepoRoot $RepoRoot -FileName "workloads.json"
$config = Get-Content $workloadsPath -Raw | ConvertFrom-Json
$vsixDir = Join-Path $RepoRoot "config\vsix"
Ensure-Directory -Path $vsixDir

$existing = Get-ExistingVSInstallation -ProductId $config.productId
if (-not $existing) {
    Write-ErrorLog "Nenhuma instalação do VS 2026 encontrada. Rode 01-install-vs.ps1 primeiro."
    exit 1
}

$vsixInstaller = Get-ChildItem -Path $existing.installationPath -Filter "VSIXInstaller.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $vsixInstaller) {
    Write-ErrorLog "VSIXInstaller.exe não encontrado dentro de $($existing.installationPath)."
    exit 1
}

function Install-VsixIfPresent {
    param([string] $ExtensionId)

    $vsixFile = Join-Path $vsixDir "$ExtensionId.vsix"
    if (-not (Test-Path $vsixFile)) {
        Write-WarnLog "Arquivo não encontrado: $vsixFile — baixe manualmente do Marketplace e rode novamente. Pulando."
        return
    }

    $step = Start-Step -Name "Instalar extensão: $ExtensionId"
    try {
        Invoke-LoggedProcess -FilePath $vsixInstaller.FullName `
            -ArgumentList @("/quiet", "/admin", $vsixFile) `
            -Description "Instalar $ExtensionId"
        Stop-Step -StepContext $step
    }
    catch {
        Write-WarnLog "Falha ao instalar $ExtensionId (pode já estar instalada). Detalhe: $_"
    }
}

foreach ($ext in $config.extensions.install) {
    Install-VsixIfPresent -ExtensionId $ext
}

if ($config.extensions.optionalPrompt -and $config.extensions.optionalPrompt.Count -gt 0) {
    foreach ($ext in $config.extensions.optionalPrompt) {
        $answer = Read-Host "Instalar '$ext'? É pesada e sobrepõe o Roslyn nativo — recomendado só se você NÃO for usar o Rider para este projeto (s/N)"
        if ($answer -match '^[sSyY]') {
            Install-VsixIfPresent -ExtensionId $ext
        }
        else {
            Write-StepLog "Pulando $ext por escolha do usuário."
        }
    }
}

Write-StepLog "Extensões marcadas como 'não instalar' (referência, nenhuma ação): $($config.extensions.doNotInstall -join ', ')"
Write-SuccessLog "Etapa 02 (extensões) concluída."
exit 0
