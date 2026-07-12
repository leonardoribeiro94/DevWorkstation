#Requires -RunAsAdministrator
<#
    01-install-vs.ps1
    Instala o Visual Studio 2026 Community, ou modifica uma instalação
    existente para garantir que os workloads corretos estejam presentes.
    Idempotente: nunca reinstala do zero se já existe uma instância.
#>
[CmdletBinding()]
param(
    [string] $RepoRoot = (Split-Path -Parent $PSScriptRoot)
)

. (Join-Path $PSScriptRoot "helpers.ps1")

$logDir = Join-Path $RepoRoot "logs"
Initialize-Logging -LogDirectory $logDir -StepName "install-vs" | Out-Null

$workloadsPath = Ensure-LocalConfig -RepoRoot $RepoRoot -FileName "workloads.json"
$config = Get-Content $workloadsPath -Raw | ConvertFrom-Json
$downloadCache = $config.paths.downloadCache
$reposPath = $config.paths.repos

Ensure-Directory -Path $downloadCache
Ensure-Directory -Path $reposPath

$step = Start-Step -Name "Validar manifest.json (versão/canal esperados)"
try {
    Assert-ManifestCompatible -RepoRoot $RepoRoot -Config $config
    Stop-Step -StepContext $step
}
catch {
    Write-ErrorLog $_
    exit 1
}

$step = Start-Step -Name "Gerar .vsconfig a partir de workloads.json (fonte única de verdade)"
$vsconfigPath = Join-Path $RepoRoot "logs\visualstudio.generated.vsconfig"
New-VsConfigFile -Config $config -OutputPath $vsconfigPath | Out-Null
Stop-Step -StepContext $step

$step = Start-Step -Name "Verificar instalação existente do VS 2026"
$existing = Get-ExistingVSInstallation -ProductId $config.productId
Stop-Step -StepContext $step

if (-not (Test-CommandExists -Name "winget")) {
    Write-ErrorLog "winget não encontrado. Instale o 'App Installer' pela Microsoft Store e rode novamente."
    exit 1
}

if ($existing) {
    Write-StepLog "Instalação existente encontrada em: $($existing.installationPath)"
    $step = Start-Step -Name "Modificar instalação existente (garantir workloads corretos)"

    $installerExe = Join-Path (Split-Path $existing.installationPath -Parent) "..\Installer\vs_installer.exe"
    $installerExe = Resolve-Path $installerExe -ErrorAction SilentlyContinue

    if (-not $installerExe) {
        $installerExe = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vs_installer.exe"
    }

    # IMPORTANTE: --wait NÃO é uma opção válida para 'vs_installer.exe
    # modify' invocado diretamente (diferente do bootstrapper via winget,
    # que aceita --wait dentro do --override). Passar --wait aqui falha
    # com exit code 87 ("Option 'wait' is unknown"), confirmado pela
    # própria lista de opções que o instalador imprime no erro. O
    # 'modify' já bloqueia até terminar por padrão em modo --quiet — não
    # precisa da flag, e nosso Invoke-LoggedProcess já espera o processo
    # terminar via WaitForExit() de qualquer forma.
    $modifyArgs = @(
        "modify"
        "--installPath", $existing.installationPath
        "--config", $vsconfigPath
        "--path", "cache=$downloadCache"
        "--quiet"
        "--norestart"
    )

    try {
        Invoke-LoggedProcess -FilePath $installerExe -ArgumentList $modifyArgs -Description "Modificar VS 2026 (workloads via .vsconfig)"
        Stop-Step -StepContext $step
    }
    catch {
        Write-ErrorLog "Falha ao modificar a instalação existente: $_"
        exit 1
    }
}
else {
    Write-StepLog "Nenhuma instalação existente encontrada. Prosseguindo com instalação nova."
    $step = Start-Step -Name "Instalar VS 2026 Community via winget"

    # --override recebe UM único argumento contendo os parâmetros do
    # bootstrapper separados por espaço. Format-ProcessArgument (em
    # helpers.ps1) cuida de quotar esse argumento inteiro corretamente —
    # o bootstrapper, por sua vez, separa por espaço internamente — por
    # isso os paths em config/workloads.json não devem conter espaços.
    $overrideArgs = "--wait --quiet --norestart --path cache=$downloadCache --config $vsconfigPath"

    try {
        Invoke-LoggedProcess -FilePath "winget" -ArgumentList @(
            "install", "--id", "Microsoft.VisualStudio.Community", "--exact",
            "--accept-package-agreements", "--accept-source-agreements",
            "--override", $overrideArgs
        ) -Description "winget install Visual Studio 2026 Community"
        Stop-Step -StepContext $step
    }
    catch {
        Write-ErrorLog "Falha na instalação via winget: $_"
        exit 1
    }
}

Write-SuccessLog "Etapa 01 (instalação/modificação do VS 2026) concluída."
exit 0
