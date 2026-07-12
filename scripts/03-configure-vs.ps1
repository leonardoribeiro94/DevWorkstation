<#
    03-configure-vs.ps1
    Aplica configurações pós-instalação (CodeLens, Live Share, Hot Reload,
    IntelliCode, tema, Auto Recover) IMPORTANDO um arquivo .vssettings.

    IMPORTANTE — por que isso não é setado opção por opção via código:
    Essas preferências não são flags do instalador nem do .vsconfig — elas
    vivem nas configurações de usuário do IDE (Ferramentas > Opções) e não
    têm uma API de linha de comando estável e documentada para cada opção
    individual. Tentar automatizar isso "flag a flag" é frágil e quebra a
    cada atualização do VS. A forma correta e suportada oficialmente é:

    1. Abra o VS uma vez, ajuste manualmente as opções desejadas:
       - Ferramentas > Opções > Editor de Texto > Todas as Linguagens > CodeLens: desabilitar
       - Ferramentas > Opções > Live Share: desabilitar
       - Ambiente > Geral > Tema: Escuro
       - Ambiente > Documentos > Salvar Automaticamente: habilitar (Auto Recover)
       - Hot Reload e IntelliCode já vêm habilitados por padrão — nenhuma ação
    2. Ferramentas > Importar e Exportar Configurações > Exportar
    3. Salve o arquivo como config/visualstudio.vssettings neste repositório
    4. Rode este script para importar automaticamente em qualquer máquina nova
#>
[CmdletBinding()]
param(
    [string] $RepoRoot = (Split-Path -Parent $PSScriptRoot)
)

. (Join-Path $PSScriptRoot "helpers.ps1")

$logDir = Join-Path $RepoRoot "logs"
Initialize-Logging -LogDirectory $logDir -StepName "configure-vs" | Out-Null

$workloadsPath = Ensure-LocalConfig -RepoRoot $RepoRoot -FileName "workloads.json"
$config = Get-Content $workloadsPath -Raw | ConvertFrom-Json
$settingsFile = Join-Path $RepoRoot "config\visualstudio.vssettings"

$existing = Get-ExistingVSInstallation -ProductId $config.productId
if (-not $existing) {
    Write-ErrorLog "Nenhuma instalação do VS 2026 encontrada. Rode 01-install-vs.ps1 primeiro."
    exit 1
}

if (-not (Test-Path $settingsFile)) {
    Write-WarnLog "config/visualstudio.vssettings não encontrado."
    Write-WarnLog "Configure o VS manualmente uma vez e exporte as configurações (veja o cabeçalho deste script) para automatizar em máquinas futuras."
    Write-StepLog "Etapa 03 pulada — nada a importar ainda."
    exit 0
}

$devenv = Get-ChildItem -Path $existing.installationPath -Filter "devenv.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $devenv) {
    Write-ErrorLog "devenv.exe não encontrado dentro de $($existing.installationPath)."
    exit 1
}

$step = Start-Step -Name "Importar configurações de $settingsFile"
try {
    Invoke-LoggedProcess -FilePath $devenv.FullName `
        -ArgumentList @("/ResetSettings", $settingsFile, "/Command", "File.Exit") `
        -Description "Importar .vssettings"
    Stop-Step -StepContext $step
}
catch {
    Write-ErrorLog "Falha ao importar configurações: $_"
    exit 1
}

Write-SuccessLog "Etapa 03 (configuração pós-instalação) concluída."
exit 0
