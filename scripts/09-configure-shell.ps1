#Requires -RunAsAdministrator
<#
    09-configure-shell.ps1
    Configura uma experiência de shell "de dev de verdade": Oh My Posh
    (prompt com tema) + Nerd Font (glyphs/ícones) + PSReadLine com
    sugestões preditivas (autocomplete baseado em histórico).

    Por que essa combinação e não outra: Oh My Posh é um binário Go único
    (rápido, sem runtime pesado tipo Python/Node por trás — relevante no
    hardware de referência deste projeto), amplamente adotado, com temas
    prontos. PSReadLine já vem embutido no PowerShell 7 — nenhuma
    instalação nova, só configuração — e as sugestões preditivas
    (Predictive IntelliSense) são o recurso que mais se parece com
    "autocomplete" pedido: sugere comandos inteiros baseado no seu
    histórico enquanto você digita.

    NUNCA sobrescreve $PROFILE inteiro — só insere/atualiza um bloco
    marcado (Set-ManagedProfileBlock, em helpers.ps1), preservando
    qualquer customização própria que você já tenha lá. Sempre faz backup
    antes de tocar num $PROFILE pré-existente.

    O tema do Oh My Posh é referenciado só pelo NOME (não por
    "$env:POSH_THEMES_PATH\<tema>.omp.json") — o pacote MSIX instalado
    via winget não inclui mais os arquivos de tema localmente nem define
    essa variável de ambiente; usar o caminho antigo faz o prompt mostrar
    "CONFIG NOT FOUND" em vez do tema. Ver ARCHITECTURE.md.
#>
[CmdletBinding()]
param(
    [string] $RepoRoot = (Split-Path -Parent $PSScriptRoot)
)

. (Join-Path $PSScriptRoot "helpers.ps1")

$logDir = Join-Path $RepoRoot "logs"
Initialize-Logging -LogDirectory $logDir -StepName "configure-shell" | Out-Null

$toolsPath = Ensure-LocalConfig -RepoRoot $RepoRoot -FileName "tools.json"
$tools = Get-Content $toolsPath -Raw | ConvertFrom-Json
$shellConfig = $tools.shell

if (-not (Test-CommandExists -Name "winget")) {
    Write-ErrorLog "winget não encontrado. Instale o 'App Installer' pela Microsoft Store e rode novamente."
    exit 1
}

# --- Oh My Posh ---
$ohMyPoshInstalled = $false
if ($shellConfig.ohMyPosh.enabled -eq $false) {
    Write-StepLog "Oh My Posh desabilitado em tools.json (enabled: false). Pulando."
}
else {
    $step = Start-Step -Name "Verificar Oh My Posh"
    if (Test-CommandExists -Name "oh-my-posh") {
        Write-StepLog "Oh My Posh já instalado. Pulando — idempotente."
        $ohMyPoshInstalled = $true
        Stop-Step -StepContext $step
    }
    else {
        Stop-Step -StepContext $step
        $step = Start-Step -Name "Instalar Oh My Posh via winget"
        try {
            Invoke-LoggedProcess -FilePath "winget" -ArgumentList @(
                "install", "--id", $shellConfig.ohMyPosh.packageId, "--exact",
                "--accept-package-agreements", "--accept-source-agreements"
            ) -Description "winget install Oh My Posh"
            Stop-Step -StepContext $step
            $ohMyPoshInstalled = $true
            Write-WarnLog "Oh My Posh instalado. Pode ser necessário abrir um novo terminal para o PATH atualizar antes do próximo passo funcionar."
        }
        catch {
            Write-ErrorLog "Falha ao instalar Oh My Posh: $_"
            exit 1
        }
    }
}

# --- Nerd Font ---
if ($ohMyPoshInstalled -and $shellConfig.ohMyPosh.enabled -ne $false) {
    $step = Start-Step -Name "Verificar Nerd Font ($($shellConfig.nerdFont.installedFontNamePattern))"
    $fontInstalled = Test-FontInstalled -NamePattern $shellConfig.nerdFont.installedFontNamePattern
    Stop-Step -StepContext $step

    if ($fontInstalled) {
        Write-StepLog "Nerd Font já instalada. Pulando — idempotente."
    }
    elseif (Test-CommandExists -Name "oh-my-posh") {
        $step = Start-Step -Name "Instalar Nerd Font via 'oh-my-posh font install'"
        try {
            Invoke-LoggedProcess -FilePath "oh-my-posh" -ArgumentList @(
                "font", "install", $shellConfig.nerdFont.ohMyPoshFontName
            ) -Description "oh-my-posh font install $($shellConfig.nerdFont.ohMyPoshFontName)"
            Stop-Step -StepContext $step
            Write-WarnLog "Nerd Font instalada. Feche e reabra o Windows Terminal para os ícones do prompt renderizarem corretamente."
        }
        catch {
            Write-ErrorLog "Falha ao instalar a Nerd Font: $_"
            exit 1
        }
    }
    else {
        Write-WarnLog "Oh My Posh não encontrado no PATH desta sessão (provavelmente acabou de ser instalado) — pulando instalação da Nerd Font por enquanto. Rode esta etapa de novo numa sessão nova."
    }
}

# --- $PROFILE: PSReadLine preditivo + inicialização do Oh My Posh ---
$step = Start-Step -Name "Configurar `$PROFILE (PSReadLine + Oh My Posh)"

$blockLines = [System.Collections.Generic.List[string]]::new()

if ($shellConfig.psReadLine.enabled -ne $false) {
    $blockLines.Add('$psrlVersion = (Get-Module PSReadLine -ListAvailable | Sort-Object Version -Descending | Select-Object -First 1).Version')
    $blockLines.Add('if ($psrlVersion -and $psrlVersion -ge [version]"2.2.0") {')
    $blockLines.Add("    Set-PSReadLineOption -PredictionSource History -PredictionViewStyle $($shellConfig.psReadLine.predictionViewStyle)")
    $blockLines.Add('}')
}

if ($shellConfig.ohMyPosh.enabled -ne $false) {
    # Referenciar o tema só pelo NOME (sem path, sem extensão) — não por
    # "$env:POSH_THEMES_PATH\<tema>.omp.json". O pacote MSIX do Oh My
    # Posh (instalado via winget) não inclui mais os arquivos de tema
    # localmente nem define POSH_THEMES_PATH; usar esse caminho antigo
    # resolve para uma string inválida e o prompt mostra "CONFIG NOT
    # FOUND" em vez do tema. Passando só o nome, o Oh My Posh resolve
    # (e cacheia) o tema sozinho.
    $blockLines.Add('if (Get-Command oh-my-posh -ErrorAction SilentlyContinue) {')
    $blockLines.Add("    oh-my-posh init pwsh --config `"$($shellConfig.ohMyPosh.theme)`" | Invoke-Expression")
    $blockLines.Add('}')
}

if ($blockLines.Count -eq 0) {
    Write-StepLog "PSReadLine e Oh My Posh ambos desabilitados em tools.json — nada para configurar em `$PROFILE."
    Stop-Step -StepContext $step
}
else {
    $blockContent = $blockLines -join "`n"
    $profilePath = $PROFILE.CurrentUserAllHosts
    $changed = Set-ManagedProfileBlock -Path $profilePath -BlockContent $blockContent -MarkerName "DevWorkstation-Shell"
    if ($changed) {
        Write-StepLog "`$PROFILE atualizado em $profilePath (bloco marcado 'DevWorkstation-Shell')."
    }
    else {
        Write-StepLog "`$PROFILE já estava com o bloco esperado. Nada a fazer."
    }
    Stop-Step -StepContext $step
}

Write-WarnLog "Abra um novo terminal (ou rode '. `$PROFILE') para o prompt e as sugestões preditivas entrarem em vigor."
Write-SuccessLog "Etapa 09 (shell: Oh My Posh + Nerd Font + PSReadLine) concluída."
exit 0
