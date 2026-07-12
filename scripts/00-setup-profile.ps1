#Requires -RunAsAdministrator
<#
    00-setup-profile.ps1
    Wizard interativo: detecta hardware (RAM, discos fixos), pergunta as
    decisões que têm efeito real e mensurável (Azure sim/não, separar
    dados em disco secundário, quais ferramentas opcionais instalar), e
    gera config/workloads.json e config/tools.json a partir dos templates
    .example.json — sem exigir que a pessoa edite JSON manualmente.

    Não pergunta workload por workload do VS nem vira um configurador
    universal — cobre só o que muda o resultado de forma perceptível. Para
    ajuste fino além disso, edite os JSONs gerados diretamente.

    Uso interativo:
        .\scripts\00-setup-profile.ps1

    Uso não-interativo (CI, provisionamento automatizado):
        .\scripts\00-setup-profile.ps1 -NonInteractive -RamGB 16 `
            -SecondaryDrive D -UseAzure:$false -Force
#>
[CmdletBinding()]
param(
    [string] $RepoRoot = (Split-Path -Parent $PSScriptRoot),
    [switch] $NonInteractive,
    [Nullable[int]] $RamGB = $null,
    [string] $SecondaryDrive = $null,
    [switch] $UseAzure,
    [switch] $SkipGitHubDesktop,
    [switch] $SkipMssqlExtension,
    [switch] $Force
)

. (Join-Path $PSScriptRoot "helpers.ps1")

$logDir = Join-Path $RepoRoot "logs"
Initialize-Logging -LogDirectory $logDir -StepName "setup-profile" | Out-Null

function Read-WithDefault {
    param([string] $Prompt, [string] $Default)
    $answer = Read-Host "$Prompt [$Default]"
    if ([string]::IsNullOrWhiteSpace($answer)) { return $Default }
    return $answer
}

function Read-YesNo {
    param([string] $Prompt, [bool] $DefaultYes = $true)
    $suffix = if ($DefaultYes) { "S/n" } else { "s/N" }
    $answer = Read-Host "$Prompt [$suffix]"
    if ([string]::IsNullOrWhiteSpace($answer)) { return $DefaultYes }
    return $answer -match '^[sSyY]'
}

Write-Host ""
Write-Host "=== DevWorkstation — Setup Interativo ===" -ForegroundColor Magenta
Write-Host ""

# --- Checar config existente ---
$workloadsLocal = Join-Path $RepoRoot "config\workloads.json"
$toolsLocal = Join-Path $RepoRoot "config\tools.json"
$existing = (Test-Path $workloadsLocal) -or (Test-Path $toolsLocal)

if ($existing -and -not $Force) {
    if ($NonInteractive) {
        Write-ErrorLog "config/workloads.json e/ou tools.json já existem. Rode com -Force para sobrescrever, ou apague-os manualmente antes."
        exit 1
    }
    Write-Host "config/workloads.json e/ou config/tools.json já existem." -ForegroundColor Yellow
    $overwrite = Read-YesNo -Prompt "Sobrescrever com um novo perfil?" -DefaultYes $false
    if (-not $overwrite) {
        Write-StepLog "Cancelado pelo usuário — config existente preservada."
        exit 0
    }
}

# --- Detecção de hardware ---
$step = Start-Step -Name "Detectar RAM e discos"
$detectedRamGB = [math]::Round((Get-CimInstance -ClassName Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
$disks = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DriveType=3" |
    Select-Object DeviceID, @{n = "FreeGB"; e = { [math]::Round($_.FreeSpace / 1GB, 1) } }, @{n = "SizeGB"; e = { [math]::Round($_.Size / 1GB, 1) } } |
    Sort-Object DeviceID
$processorCount = [Environment]::ProcessorCount
Stop-Step -StepContext $step

Write-Host ""
Write-Host "Detectado: $detectedRamGB GB de RAM, $processorCount threads de CPU, $($disks.Count) disco(s) fixo(s):" -ForegroundColor Cyan
$disks | ForEach-Object { Write-Host "  $($_.DeviceID) — $($_.FreeGB) GB livres de $($_.SizeGB) GB" }
Write-Host ""

# --- Perguntas (ou valores passados via parâmetro, em modo não-interativo) ---
if ($NonInteractive) {
    $finalRamGB = if ($RamGB) { $RamGB } else { $detectedRamGB }
    $finalSecondaryDrive = $SecondaryDrive
    $installAzure = $UseAzure.IsPresent
    $installGitHubDesktop = -not $SkipGitHubDesktop.IsPresent
    $installMssqlExtension = -not $SkipMssqlExtension.IsPresent
}
else {
    $finalRamGB = [int](Read-WithDefault -Prompt "Quanta RAM tem sua máquina (GB)?" -Default $detectedRamGB)

    $finalSecondaryDrive = $null
    $otherDisks = $disks | Where-Object { $_.DeviceID -ne "C:" }
    if ($otherDisks.Count -ge 1) {
        $wantSplit = Read-YesNo -Prompt "Foi detectado mais de um disco. Quer separar repositórios/cache/dados do Docker num disco secundário (melhor para performance)?" -DefaultYes $true
        if ($wantSplit) {
            $suggestedDrive = ($otherDisks | Sort-Object FreeGB -Descending | Select-Object -First 1).DeviceID.TrimEnd(':')
            $finalSecondaryDrive = Read-WithDefault -Prompt "Qual letra de disco usar?" -Default $suggestedDrive
        }
    }
    else {
        Write-StepLog "Só foi encontrado o disco C: — usando ele para tudo, sem perguntar sobre particionamento."
    }

    $installAzure = Read-YesNo -Prompt "Seu(s) projeto(s) usam Azure na infraestrutura (Functions, App Service, etc.)?" -DefaultYes $false
    $installGitHubDesktop = Read-YesNo -Prompt "Instalar GitHub Desktop (GUI sobre o Git)?" -DefaultYes $true
    $installMssqlExtension = Read-YesNo -Prompt "Instalar a extensão MSSQL do VS Code (cliente de banco — Azure Data Studio foi aposentado)?" -DefaultYes $true
}

$drive = if ($finalSecondaryDrive) { $finalSecondaryDrive.TrimEnd(':') } else { "C" }
$wslMemGB = Get-RecommendedWslMemoryGB -TotalRamGB $finalRamGB
$wslProcessors = [math]::Max(2, [math]::Floor($processorCount / 2))

Write-Host ""
Write-Host "Resumo do perfil:" -ForegroundColor Cyan
Write-Host "  RAM considerada: $finalRamGB GB -> WSL2 configurado com ${wslMemGB}GB / $wslProcessors CPUs / 2GB swap"
Write-Host "  Disco para repos/cache/Docker: $drive`:\"
Write-Host "  Workload Azure no VS: $installAzure"
Write-Host "  GitHub Desktop: $installGitHubDesktop"
Write-Host "  Extensão MSSQL do VS Code: $installMssqlExtension"
Write-Host ""

# --- Gerar workloads.json ---
$step = Start-Step -Name "Gerar config/workloads.json"
$workloadsExamplePath = Join-Path $RepoRoot "config\workloads.example.json"
$workloads = Get-Content $workloadsExamplePath -Raw | ConvertFrom-Json

$workloadList = [System.Collections.Generic.List[string]]::new()
$workloadList.AddRange([string[]]$workloads.workloads)
if ($installAzure -and ($workloadList -notcontains "Microsoft.VisualStudio.Workload.Azure")) {
    $workloadList.Add("Microsoft.VisualStudio.Workload.Azure")
}
$workloads.workloads = $workloadList.ToArray()
$workloads.paths.downloadCache = "$drive`:\VSDownloadCache"
$workloads.paths.repos = "$drive`:\Repos"
$workloads.PSObject.Properties.Remove('_comentario')

$workloads | ConvertTo-Json -Depth 6 | Out-File -FilePath $workloadsLocal -Encoding utf8 -Force
Stop-Step -StepContext $step

# --- Gerar tools.json ---
$step = Start-Step -Name "Gerar config/tools.json"
$toolsExamplePath = Join-Path $RepoRoot "config\tools.example.json"
$tools = Get-Content $toolsExamplePath -Raw | ConvertFrom-Json

$tools.githubDesktop.enabled = $installGitHubDesktop
$tools.vscodeMssql.enabled = $installMssqlExtension
$tools.docker.diskImageLocation = "$drive`:\DockerData"
$tools.docker.wslConfig.memory = "${wslMemGB}GB"
$tools.docker.wslConfig.processors = $wslProcessors
$tools.docker.wslConfig.swap = "2GB"
$tools.PSObject.Properties.Remove('_comentario')

$tools | ConvertTo-Json -Depth 6 | Out-File -FilePath $toolsLocal -Encoding utf8 -Force
Stop-Step -StepContext $step

Write-Host ""
Write-SuccessLog "Perfil gerado. Revise config/workloads.json e config/tools.json antes de rodar .\install.ps1 — o wizard cobre as decisões principais, mas ajuste fino (workloads individuais do VS, versões de SDK) ainda é edição manual do JSON."
exit 0
