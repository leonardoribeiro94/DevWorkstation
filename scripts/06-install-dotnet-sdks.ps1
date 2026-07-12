#Requires -RunAsAdministrator
<#
    06-install-dotnet-sdks.ps1
    Garante que os SDKs .NET listados em config/tools.json ->
    dotnetSdks.install estejam presentes. Idempotente: só instala a
    versão que ainda não aparece em 'dotnet --list-sdks'.

    Redundante na prática se o Visual Studio já foi instalado (ele traz
    os SDKs como Shared Components) — mas garante o mesmo resultado numa
    máquina sem VS, ou se você reordenar o bootstrap.
#>
[CmdletBinding()]
param(
    [string] $RepoRoot = (Split-Path -Parent $PSScriptRoot)
)

. (Join-Path $PSScriptRoot "helpers.ps1")

$logDir = Join-Path $RepoRoot "logs"
Initialize-Logging -LogDirectory $logDir -StepName "install-dotnet-sdks" | Out-Null

$toolsPath = Ensure-LocalConfig -RepoRoot $RepoRoot -FileName "tools.json"
$tools = Get-Content $toolsPath -Raw | ConvertFrom-Json

if (-not (Test-CommandExists -Name "winget")) {
    Write-ErrorLog "winget não encontrado. Instale o 'App Installer' pela Microsoft Store e rode novamente."
    exit 1
}

$installedSdks = if (Test-CommandExists -Name "dotnet") { dotnet --list-sdks } else { @() }

foreach ($sdk in $tools.dotnetSdks.install) {
    $step = Start-Step -Name "Verificar .NET SDK $($sdk.version)"
    $alreadyInstalled = $installedSdks | Where-Object { $_ -match "^$([regex]::Escape($sdk.version))\." }

    if ($alreadyInstalled) {
        Write-StepLog ".NET SDK $($sdk.version) já instalado ($alreadyInstalled). Pulando — idempotente."
        Stop-Step -StepContext $step
        continue
    }

    Stop-Step -StepContext $step
    $step = Start-Step -Name "Instalar .NET SDK $($sdk.version) via winget"
    try {
        Invoke-LoggedProcess -FilePath "winget" -ArgumentList @(
            "install", "--id", $sdk.packageId, "--exact",
            "--accept-package-agreements", "--accept-source-agreements"
        ) -Description "winget install .NET SDK $($sdk.version)"
        Stop-Step -StepContext $step
    }
    catch {
        Write-ErrorLog "Falha ao instalar .NET SDK $($sdk.version): $_"
        exit 1
    }
}

Write-SuccessLog "Etapa 06 (.NET SDKs) concluída."
exit 0
