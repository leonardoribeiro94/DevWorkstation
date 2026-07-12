# Contribuindo com o DevWorkstation

Obrigado pelo interesse! Este projeto automatiza o provisionamento de uma
workstation de desenvolvimento .NET no Windows.

**Leia `ARCHITECTURE.md` antes de propor qualquer mudança estrutural** —
ele documenta por que o projeto é modular do jeito que é, por que
idempotência é feita por inspeção do sistema (não por arquivo de estado),
e o critério usado para decidir quando uma abstração nova é justificada
versus quando é generalização prematura. Ignorar esse documento é a causa
mais provável de um PR estrutural ser pedido para redesenhar.

## Como propor uma ferramenta nova

Siga o padrão dos scripts `05`-`09` (Git, SDKs .NET, extensão MSSQL do VS Code, Windows Terminal, Shell):

1. Adicione uma entrada em `config/tools.example.json` com o `packageId`
   do winget e qualquer configuração própria da ferramenta.
2. Crie `scripts/NN-install-<ferramenta>.ps1`:
   - `#Requires -RunAsAdministrator` se a instalação exigir.
   - Dot-source `helpers.ps1`.
   - `Ensure-LocalConfig` para garantir que a config pessoal existe.
   - Checagem de idempotência **antes** de instalar (`Test-CommandExists`
     para ferramentas de CLI; `Test-WingetPackageInstalled` para apps GUI
     sem comando próprio).
   - Log de cada etapa via `Start-Step`/`Stop-Step`/`Write-*Log`.
3. Registre a etapa em `install.ps1` (com sua própria flag `-Skip*`).
4. Adicione uma verificação correspondente em `validate.ps1`.
5. Documente a nova etapa no README (árvore de arquivos + seção própria,
   se a ferramenta tiver configuração não trivial).

## Testes

Testes de unidade (Pester) vivem em `tests/` e cobrem lógica pura —
geração de `.vsconfig`, parsing de argumentos, etc. — sem exigir
instalação real de nada. Rode com:

```powershell
Invoke-Pester ./tests
```

`validate.ps1` continua existindo como teste de integração (roda numa
máquina real, depois de instalar). PRs que mudam lógica em `helpers.ps1`
devem vir acompanhados de teste Pester correspondente sempre que possível.

## Estilo de código PowerShell

- `[CmdletBinding()]` em toda função/script com parâmetros.
- Nomes de função em `Verbo-Substantivo` (verbos aprovados do PowerShell:
  `Get-Verb` lista os válidos).
- Sem `Write-Host` colorido demais — use os helpers (`Write-StepLog`,
  `Write-SuccessLog`, `Write-WarnLog`, `Write-ErrorLog`) para manter o
  padrão visual consistente entre scripts.
- Scripts `.ps1` devem ser salvos com **BOM UTF-8** (não UTF-8 sem BOM) —
  sem isso, caracteres acentuados quebram a execução no Windows
  PowerShell 5.1 (não só no PowerShell 7). Isso já causou bugs reais neste
  projeto; verifique antes de commitar.

## Processo de PR

1. Abra uma Issue descrevendo o problema/proposta antes de um PR grande —
   evita retrabalho se a direção não fizer sentido para o escopo do
   projeto.
2. PRs pequenos e focados são mais fáceis de revisar que um PR que muda
   arquitetura e adiciona feature ao mesmo tempo.
3. Rode `.\validate.ps1` numa máquina real antes de abrir o PR, se a
   mudança afeta instalação.
4. Descreva no PR: o que muda, por que, e como foi testado.
