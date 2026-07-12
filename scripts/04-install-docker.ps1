#Requires -RunAsAdministrator
<#
    04-install-docker.ps1
    Instala o Docker Desktop via winget (idempotente — pula se já
    instalado) e escreve %USERPROFILE%\.wslconfig com limites de memória
    dimensionados para o hardware (16 GB RAM), evitando que o WSL2
    reivindique RAM livremente e compita com o Visual Studio.

    Não mexe no local do disco virtual do WSL2 (D:\DockerData) — isso é
    feito manualmente pela UI do Docker Desktop na primeira execução
    (Settings > Resources > Advanced > Disk image location), porque não
    há uma flag de linha de comando estável para isso no instalador.
#>
[CmdletBinding()]
param(
    [string] $RepoRoot = (Split-Path -Parent $PSScriptRoot)
)

. (Join-Path $PSScriptRoot "helpers.ps1")

$logDir = Join-Path $RepoRoot "logs"
Initialize-Logging -LogDirectory $logDir -StepName "install-docker" | Out-Null

$toolsPath = Ensure-LocalConfig -RepoRoot $RepoRoot -FileName "tools.json"
$tools = Get-Content $toolsPath -Raw | ConvertFrom-Json
$dockerConfig = $tools.docker

if ($dockerConfig.enabled -eq $false) {
    Write-StepLog "Docker Desktop desabilitado em tools.json (enabled: false). Pulando por escolha do usuário."
    Write-SuccessLog "Etapa 04 (Docker Desktop) concluída — pulada."
    exit 0
}

if (-not (Test-CommandExists -Name "winget")) {
    Write-ErrorLog "winget não encontrado. Instale o 'App Installer' pela Microsoft Store e rode novamente."
    exit 1
}

$step = Start-Step -Name "Verificar instalação existente do Docker Desktop"
$dockerInstalled = Test-CommandExists -Name "docker"
Stop-Step -StepContext $step

if ($dockerInstalled) {
    Write-StepLog "Docker já instalado (comando 'docker' encontrado no PATH). Pulando instalação — idempotente."
}
else {
    $step = Start-Step -Name "Instalar Docker Desktop via winget"
    try {
        Invoke-LoggedProcess -FilePath "winget" -ArgumentList @(
            "install", "--id", $dockerConfig.packageId, "--exact",
            "--accept-package-agreements", "--accept-source-agreements"
        ) -Description "winget install Docker Desktop"
        Stop-Step -StepContext $step
        Write-WarnLog "Docker Desktop instalado. É necessário abrir o app uma vez e reiniciar a máquina antes de usar."
    }
    catch {
        Write-ErrorLog "Falha na instalação via winget: $_"
        exit 1
    }
}

$step = Start-Step -Name "Escrever .wslconfig (limites de memória/CPU)"
$wslConfigPath = Join-Path $env:USERPROFILE ".wslconfig"
$wsl = $dockerConfig.wslConfig

$wslConfigContent = @"
[wsl2]
memory=$($wsl.memory)
processors=$($wsl.processors)
swap=$($wsl.swap)
localhostForwarding=true
"@

Write-ConfigFileIfDifferent -Path $wslConfigPath -Content $wslConfigContent -Description ".wslconfig" | Out-Null
Stop-Step -StepContext $step

Write-WarnLog "Se o .wslconfig foi criado/alterado agora, rode 'wsl --shutdown' e reabra o Docker Desktop para aplicar."
Write-StepLog "Lembrete manual (sem flag de linha de comando estável): mova o disco do WSL2 para $($dockerConfig.diskImageLocation) via Settings > Resources > Advanced no Docker Desktop."
Write-SuccessLog "Etapa 04 (Docker Desktop) concluída."
exit 0
