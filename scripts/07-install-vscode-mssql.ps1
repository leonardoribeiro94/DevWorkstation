#Requires -RunAsAdministrator
<#
    07-install-vscode-mssql.ps1
    Instala a extensão MSSQL para VS Code (ms-mssql.mssql). Idempotente.

    Substitui o que antes era 'instalar Azure Data Studio via winget' —
    a Microsoft aposentou o Azure Data Studio em 28/02/2026 (sem mais
    atualizações nem correções de segurança) e recomenda oficialmente a
    extensão MSSQL para VS Code como substituto. O pacote antigo
    (Microsoft.AzureDataStudio) parou de ser resolvido pelo winget depois
    da aposentadoria — não era um ID errado, era um produto descontinuado.
    Ver ARCHITECTURE.md para o registro completo dessa decisão.

    Pré-requisito: VS Code precisa estar instalado e o comando 'code'
    disponível no PATH (não é responsabilidade deste script instalar o
    VS Code em si — este projeto assume que ele já existe, como listado
    no ambiente de referência do README).
#>
[CmdletBinding()]
param(
    [string] $RepoRoot = (Split-Path -Parent $PSScriptRoot)
)

. (Join-Path $PSScriptRoot "helpers.ps1")

$logDir = Join-Path $RepoRoot "logs"
Initialize-Logging -LogDirectory $logDir -StepName "install-vscode-mssql" | Out-Null

$toolsPath = Ensure-LocalConfig -RepoRoot $RepoRoot -FileName "tools.json"
$tools = Get-Content $toolsPath -Raw | ConvertFrom-Json

if ($tools.vscodeMssql.enabled -eq $false) {
    Write-StepLog "Extensão MSSQL do VS Code desabilitada em tools.json (enabled: false). Pulando por escolha do usuário."
    Write-SuccessLog "Etapa 07 (MSSQL para VS Code) concluída — pulada."
    exit 0
}

if (-not (Test-CommandExists -Name "code")) {
    Write-WarnLog "VS Code ('code') não encontrado no PATH. Este projeto assume VS Code já instalado — instale-o manualmente e rode esta etapa de novo. Pulando por enquanto."
    Write-SuccessLog "Etapa 07 (MSSQL para VS Code) concluída — pulada (VS Code ausente)."
    exit 0
}

$extensionId = $tools.vscodeMssql.extensionId

$step = Start-Step -Name "Verificar extensão MSSQL do VS Code"
$installed = code --list-extensions 2>&1 | Out-String
$global:LASTEXITCODE = 0
if ($installed -match [regex]::Escape($extensionId)) {
    Write-StepLog "Extensão $extensionId já instalada. Pulando — idempotente."
    Stop-Step -StepContext $step
}
else {
    Stop-Step -StepContext $step
    $step = Start-Step -Name "Instalar extensão MSSQL do VS Code"
    try {
        Invoke-LoggedProcess -FilePath "code" -ArgumentList @(
            "--install-extension", $extensionId
        ) -Description "code --install-extension $extensionId"
        Stop-Step -StepContext $step
    }
    catch {
        Write-ErrorLog "Falha ao instalar a extensão $extensionId`: $_"
        exit 1
    }
}

Write-SuccessLog "Etapa 07 (MSSQL para VS Code) concluída."
exit 0
