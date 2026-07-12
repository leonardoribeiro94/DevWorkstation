#Requires -RunAsAdministrator
<#
    08-install-terminal.ps1
    Verifica/instala o Windows Terminal e configura um perfil leve para
    PowerShell 7: fonte Cascadia Code (já embutida no pacote, sem
    download extra), sem acrílico/transparência (menor custo de
    renderização em notebooks de baixa potência), startingDirectory
    apontando para o mesmo disco de repositórios já definido em
    workloads.json (paths.repos), e o PowerShell 7 (pwsh) como perfil
    padrão — sem isso, novas abas abrem no Windows PowerShell 5.1 por
    padrão do próprio Windows Terminal, onde o Oh My Posh configurado por
    09-configure-shell.ps1 nunca aparece (esse script só toca o $PROFILE
    do pwsh).

    Windows 11 já vem com o Windows Terminal pré-instalado na maioria dos
    casos; a etapa de instalação via winget é só para cobrir o caso de
    uma instalação mínima/Server/LTSC onde ele não vem por padrão.

    LIMITAÇÃO CONHECIDA: o settings.json do Windows Terminal é JSONC
    (aceita comentários //). A leitura usa ConvertFrom-Jsonc (helpers.ps1),
    que remove comentários por heurística de regex, não um parser JSONC
    completo — comentários ficam perdidos depois da reescrita. Por isso
    sempre fazemos backup do arquivo original antes de tocar nele (ver
    Write-ConfigFileIfDifferent).
#>
[CmdletBinding()]
param(
    [string] $RepoRoot = (Split-Path -Parent $PSScriptRoot)
)

. (Join-Path $PSScriptRoot "helpers.ps1")

$logDir = Join-Path $RepoRoot "logs"
Initialize-Logging -LogDirectory $logDir -StepName "install-terminal" | Out-Null

$toolsPath = Ensure-LocalConfig -RepoRoot $RepoRoot -FileName "tools.json"
$tools = Get-Content $toolsPath -Raw | ConvertFrom-Json
$workloadsPath = Ensure-LocalConfig -RepoRoot $RepoRoot -FileName "workloads.json"
$workloads = Get-Content $workloadsPath -Raw | ConvertFrom-Json
$terminalConfig = $tools.windowsTerminal

if ($terminalConfig.enabled -eq $false) {
    Write-StepLog "Windows Terminal desabilitado em tools.json (enabled: false). Pulando por escolha do usuário."
    Write-SuccessLog "Etapa 08 (Windows Terminal) concluída — pulada."
    exit 0
}

if (-not (Test-CommandExists -Name "winget")) {
    Write-ErrorLog "winget não encontrado. Instale o 'App Installer' pela Microsoft Store e rode novamente."
    exit 1
}

$step = Start-Step -Name "Verificar instalação existente do Windows Terminal"
$terminalInstalled = Test-CommandExists -Name "wt"
Stop-Step -StepContext $step

if ($terminalInstalled) {
    Write-StepLog "Windows Terminal já instalado (comando 'wt' encontrado no PATH). Pulando instalação — idempotente."
}
else {
    $step = Start-Step -Name "Instalar Windows Terminal via winget"
    try {
        Invoke-LoggedProcess -FilePath "winget" -ArgumentList @(
            "install", "--id", $terminalConfig.packageId, "--exact",
            "--accept-package-agreements", "--accept-source-agreements"
        ) -Description "winget install Windows Terminal"
        Stop-Step -StepContext $step
        Write-WarnLog "Windows Terminal instalado. Abra-o manualmente uma vez antes de configurar (o settings.json só existe depois do primeiro lançamento)."
    }
    catch {
        Write-ErrorLog "Falha na instalação via winget: $_"
        exit 1
    }
}

$step = Start-Step -Name "Localizar settings.json do Windows Terminal"
$packageDir = Get-ChildItem -Path (Join-Path $env:LOCALAPPDATA "Packages") -Filter "Microsoft.WindowsTerminal_*" -Directory -ErrorAction SilentlyContinue | Select-Object -First 1
$settingsPath = if ($packageDir) { Join-Path $packageDir.FullName "LocalState\settings.json" } else { $null }
Stop-Step -StepContext $step

if (-not $settingsPath -or -not (Test-Path $settingsPath)) {
    Write-WarnLog "settings.json do Windows Terminal não encontrado — abra o Windows Terminal manualmente uma vez (isso cria o arquivo) e rode esta etapa de novo."
    Write-SuccessLog "Etapa 08 (Windows Terminal) concluída — configuração pulada (settings.json ainda não existe)."
    exit 0
}

$step = Start-Step -Name "Configurar perfil leve (fonte, sem acrílico, starting directory)"
try {
    $rawContent = Get-Content $settingsPath -Raw
    $settings = ConvertFrom-Jsonc -JsoncContent $rawContent

    if (-not $settings.profiles) { $settings | Add-Member -NotePropertyName "profiles" -NotePropertyValue ([pscustomobject]@{}) -Force }
    if (-not $settings.profiles.defaults) { $settings.profiles | Add-Member -NotePropertyName "defaults" -NotePropertyValue ([pscustomobject]@{}) -Force }

    $defaults = $settings.profiles.defaults
    $fontObj = [pscustomobject]@{ face = $terminalConfig.font.family; size = $terminalConfig.font.size }
    $defaults | Add-Member -NotePropertyName "font" -NotePropertyValue $fontObj -Force
    $defaults | Add-Member -NotePropertyName "useAcrylic" -NotePropertyValue $terminalConfig.lightweight.useAcrylic -Force
    $defaults | Add-Member -NotePropertyName "opacity" -NotePropertyValue $terminalConfig.lightweight.opacity -Force
    if ($workloads.paths.repos -and (Test-Path $workloads.paths.repos)) {
        $defaults | Add-Member -NotePropertyName "startingDirectory" -NotePropertyValue $workloads.paths.repos -Force
    }

    # Define o PowerShell 7 (pwsh) como perfil padrão — sem isso, novas
    # abas/janelas abrem no Windows PowerShell 5.1 por padrão do próprio
    # Windows Terminal, o que é inconsistente com o resto do projeto
    # (README já assume pwsh como padrão) e faz o prompt do Oh My Posh
    # "sumir", já que 09-configure-shell.ps1 só configura o $PROFILE do
    # pwsh, não o do Windows PowerShell 5.1. O GUID é lido do próprio
    # settings.json (perfil dinâmico gerado com source
    # 'Windows.Terminal.PowershellCore'), nunca hardcoded — evita
    # depender de um GUID fixo que pode variar entre instalações.
    if ($terminalConfig.setDefaultProfileToPwsh -ne $false) {
        $pwshProfile = $settings.profiles.list | Where-Object { $_.source -eq "Windows.Terminal.PowershellCore" } | Select-Object -First 1
        if ($pwshProfile -and $pwshProfile.guid) {
            $settings | Add-Member -NotePropertyName "defaultProfile" -NotePropertyValue $pwshProfile.guid -Force
        }
        else {
            Write-WarnLog "Não foi possível localizar o perfil do PowerShell 7 em settings.json (source 'Windows.Terminal.PowershellCore') — defaultProfile não foi alterado. Isso é esperado se o pwsh não estiver instalado."
        }
    }

    $newContent = $settings | ConvertTo-Json -Depth 20
    $wasChanged = Write-ConfigFileIfDifferent -Path $settingsPath -Content $newContent -Description "settings.json do Windows Terminal"
    if ($wasChanged) {
        Write-WarnLog "Comentários originais do settings.json (se houver) foram removidos na reescrita — é uma limitação conhecida do parser JSONC simplificado usado aqui."
    }
    Stop-Step -StepContext $step
}
catch {
    Write-ErrorLog "Falha ao configurar settings.json: $_. O arquivo original não foi tocado além do backup (se aplicável)."
    exit 1
}

Write-SuccessLog "Etapa 08 (Windows Terminal) concluída."
exit 0
