<#
    validate.ps1
    Roda o checklist de validação do ambiente e grava um relatório em
    reports/. Sobre msbuild: rodado via 'dotnet msbuild' para não
    depender do Developer PowerShell (vsdevcmd), que só carrega o PATH
    do MSBuild se o terminal foi aberto a partir do menu do VS.
#>
[CmdletBinding()]
param(
    [string] $RepoRoot = $PSScriptRoot,
    [switch] $Summary
)

# Força UTF-8 na leitura de stdout de processos externos (dotnet, git,
# etc.) — sem isso, saída acentuada de ferramentas .NET aparece corrompida
# nos relatórios (ex.: "N├úo h├í" em vez de "Não há") no Windows PowerShell.
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

. (Join-Path $RepoRoot "scripts\helpers.ps1")

$toolsPath = Ensure-LocalConfig -RepoRoot $RepoRoot -FileName "tools.json"
$tools = Get-Content $toolsPath -Raw | ConvertFrom-Json

Ensure-Directory -Path (Join-Path $RepoRoot "reports")
$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$reportFile = Join-Path $RepoRoot "reports\validation-$timestamp.txt"

$results = [ordered]@{}
$overallStart = Get-Date

function Run-Check {
    param([string] $Name, [scriptblock] $Check)
    if (-not $Summary) {
        Write-Host "  verificando: $Name..." -ForegroundColor DarkGray -NoNewline
    }
    $checkStart = Get-Date
    try {
        $output = & $Check 2>&1 | Out-String
        $elapsedMs = [math]::Round(((Get-Date) - $checkStart).TotalMilliseconds)
        $results[$Name] = @{ Status = "OK"; Output = $output.Trim(); ElapsedMs = $elapsedMs }
        Write-Log "OK ($($elapsedMs)ms): $Name"
    }
    catch {
        $elapsedMs = [math]::Round(((Get-Date) - $checkStart).TotalMilliseconds)
        $results[$Name] = @{ Status = "FALHOU"; Output = $_.Exception.Message; ElapsedMs = $elapsedMs }
        Write-Log "FALHOU ($($elapsedMs)ms): $Name -> $_"
    }
    if (-not $Summary) {
        # Apaga a linha "verificando: ..." (o resultado final aparece na tabela)
        Write-Host "`r$(' ' * 80)`r" -NoNewline
    }
}

Write-Host "=== Validação do ambiente DevWorkstation ===" -ForegroundColor Magenta

Run-Check ".NET SDKs instalados"      { dotnet --list-sdks }
Run-Check ".NET Runtimes instalados"  { dotnet --list-runtimes }
Run-Check "dotnet --info"             { dotnet --info }
Run-Check "MSBuild (via dotnet)"      { dotnet msbuild -version }
Run-Check "Git"                       { git --version }
Run-Check "Docker"                    { docker version }
Run-Check "Docker Compose"            { docker compose version }

foreach ($sdk in $tools.dotnetSdks.install) {
    Run-Check ".NET SDK $($sdk.version) presente" {
        $found = dotnet --list-sdks | Where-Object { $_ -match "^$([regex]::Escape($sdk.version))\." }
        if (-not $found) { throw "SDK $($sdk.version) não encontrado em 'dotnet --list-sdks'" }
        $found
    }
}

Run-Check "GitHub Desktop instalado (winget)" {
    if (-not (Test-WingetPackageInstalled -PackageId $tools.githubDesktop.packageId)) {
        throw "Pacote $($tools.githubDesktop.packageId) não encontrado via winget list"
    }
    "OK"
}

Run-Check "Extensão MSSQL do VS Code instalada" {
    if (-not (Test-CommandExists -Name "code")) {
        throw "VS Code ('code') não encontrado no PATH — não é possível checar a extensão"
    }
    $installed = code --list-extensions 2>&1 | Out-String
    $global:LASTEXITCODE = 0
    if ($installed -notmatch [regex]::Escape($tools.vscodeMssql.extensionId)) {
        throw "Extensão $($tools.vscodeMssql.extensionId) não encontrada em 'code --list-extensions'"
    }
    "OK"
}

Run-Check "Windows Terminal instalado" {
    if (-not (Test-CommandExists -Name "wt")) {
        throw "Comando 'wt' não encontrado no PATH"
    }
    "OK"
}

Run-Check "Oh My Posh instalado" {
    if (-not (Test-CommandExists -Name "oh-my-posh")) {
        throw "Comando 'oh-my-posh' não encontrado no PATH"
    }
    "OK"
}

Run-Check "Nerd Font instalada" {
    if (-not (Test-FontInstalled -NamePattern $tools.shell.nerdFont.installedFontNamePattern)) {
        throw "Nenhum arquivo de fonte casando com '$($tools.shell.nerdFont.installedFontNamePattern)' encontrado"
    }
    "OK"
}

Run-Check "Template Web API (dotnet new webapi)" {
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("vs-validate-webapi-" + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $tmp | Out-Null
    Push-Location $tmp
    try {
        dotnet new webapi -n ValidationWebApi --no-restore | Out-Null
        dotnet build (Join-Path $tmp "ValidationWebApi") --nologo
    }
    finally {
        Pop-Location
        Remove-Item -Path $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Run-Check "Template gRPC (dotnet new grpc)" {
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("vs-validate-grpc-" + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $tmp | Out-Null
    Push-Location $tmp
    try {
        dotnet new grpc -n ValidationGrpc --no-restore | Out-Null
        dotnet build (Join-Path $tmp "ValidationGrpc") --nologo
    }
    finally {
        Pop-Location
        Remove-Item -Path $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

$overallElapsed = (Get-Date) - $overallStart

# --- Relatório detalhado em arquivo (inalterado) ---
$lines = @("Relatório de validação — $timestamp", "")
foreach ($key in $results.Keys) {
    $lines += "### $key — $($results[$key].Status) ($($results[$key].ElapsedMs) ms)"
    $lines += $results[$key].Output
    $lines += ""
}
$lines | Out-File -FilePath $reportFile -Encoding utf8

# --- Tabela de checklist no console ---
Write-Host ""
$maxNameLength = ($results.Keys | Measure-Object -Property Length -Maximum).Maximum
foreach ($key in $results.Keys) {
    $r = $results[$key]
    $mark = if ($r.Status -eq "OK") { "V" } else { "X" }
    $color = if ($r.Status -eq "OK") { "Green" } else { "Red" }
    $paddedName = $key.PadRight($maxNameLength)
    $timeStr = "$($r.ElapsedMs) ms".PadLeft(8)
    Write-Host "  $mark  $paddedName  $timeStr" -ForegroundColor $color
}

$failed = $results.Values | Where-Object { $_.Status -eq "FALHOU" }
$okCount = $results.Count - $failed.Count

Write-Host ""
Write-Host "  Tempo total: $([math]::Round($overallElapsed.TotalSeconds, 1))s — $okCount/$($results.Count) verificações OK" -ForegroundColor Cyan
Write-Host "  Relatório detalhado: $reportFile" -ForegroundColor DarkGray
Write-Host ""

# Modo padrão (sem -Summary): mostra o output de cada falha direto no
# console, para não precisar abrir o arquivo de relatório só para
# depurar. -Summary omite isso de propósito — é o modo "só quero saber
# se está tudo OK", pensado para rodar rápido e ler de relance.
if (-not $Summary -and $failed.Count -gt 0) {
    Write-Host "--- Detalhes das falhas ---" -ForegroundColor Red
    foreach ($key in $results.Keys) {
        if ($results[$key].Status -eq "FALHOU") {
            Write-Host ""
            Write-Host "  $key`:" -ForegroundColor Red
            Write-Host "  $($results[$key].Output)"
        }
    }
    Write-Host ""
}

if ($failed.Count -gt 0) {
    Write-ErrorLog "$($failed.Count) verificação(ões) falharam. Veja o relatório para detalhes."
    exit 1
}
else {
    Write-SuccessLog "Todas as verificações passaram."
}
