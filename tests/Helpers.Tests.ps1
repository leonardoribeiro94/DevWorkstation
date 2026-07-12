<#
    Testes de unidade para scripts/helpers.ps1 — cobrem só lógica pura
    (não instalam nada, não tocam no sistema). Rode com:
        Invoke-Pester ./tests

    Estes testes existem porque dois dos bugs reais encontrados durante o
    desenvolvimento deste projeto (parâmetro de cache inválido do VS
    Installer, aspas aninhadas quebrando o parser de linha de comando)
    eram detectáveis sem precisar rodar a instalação de verdade — só
    testando a string/JSON gerado. Isso é o motivo de existir esta
    categoria de teste, separada de validate.ps1 (que precisa de uma
    máquina real).
#>

BeforeAll {
    . (Join-Path $PSScriptRoot ".." "scripts" "helpers.ps1")
}

Describe "Resolve-ExecutablePath" {
    It "resolve um comando existente para o caminho completo (não devolve o nome cru)" {
        # powershell.exe está sempre presente no runner do CI (windows-latest)
        $resolved = Resolve-ExecutablePath -Name "powershell"
        $resolved | Should -Not -Be "powershell"
        $resolved | Should -Match "powershell\.exe$"
    }

    It "devolve o valor original quando não consegue resolver (ex.: já é um caminho absoluto)" {
        $resolved = Resolve-ExecutablePath -Name "C:\caminho\que\nao\existe\ferramenta.exe"
        $resolved | Should -Be "C:\caminho\que\nao\existe\ferramenta.exe"
    }
}

Describe "Invoke-Step" {
    BeforeAll {
        $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("invoke-step-tests-" + [guid]::NewGuid())
        New-Item -ItemType Directory -Path $tmpDir | Out-Null
    }
    AfterAll {
        Remove-Item -Path $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    }

    It "não lança exceção quando o script termina com exit 0" {
        $script = Join-Path $tmpDir "success.ps1"
        Set-Content -Path $script -Value 'param([string] $RepoRoot); exit 0'

        { Invoke-Step -ScriptPath $script -RepoRoot "C:\fake" -StepDescription "Teste" } | Should -Not -Throw
    }

    It "lança exceção quando o script termina com exit 1" {
        $script = Join-Path $tmpDir "failure.ps1"
        Set-Content -Path $script -Value 'param([string] $RepoRoot); exit 1'

        { Invoke-Step -ScriptPath $script -RepoRoot "C:\fake" -StepDescription "Teste" } | Should -Throw
    }

    It "REGRESSÃO: não falha por causa de LASTEXITCODE poluído por uma checagem interna que já terminou em exit 0" {
        # Reproduz o bug real: um script que internamente roda algo que
        # deixa $LASTEXITCODE diferente de zero (ex.: 'winget list' não
        # encontrando um pacote — resultado normal de uma checagem de
        # idempotência), mas termina com sucesso e 'exit 0' explícito.
        $script = Join-Path $tmpDir "internal-nonzero-then-success.ps1"
        Set-Content -Path $script -Value @'
param([string] $RepoRoot)
# Simula uma checagem interna cujo exit code fica "sujo" (equivalente ao
# winget list retornando não-zero para pacote não encontrado)
cmd.exe /c "exit 42" | Out-Null
# O script termina com sucesso de verdade
exit 0
'@

        { Invoke-Step -ScriptPath $script -RepoRoot "C:\fake" -StepDescription "Teste" } | Should -Not -Throw
    }
}

Describe "ConvertFrom-Jsonc" {
    It "converte JSON puro normalmente (sem comentários)" {
        $result = ConvertFrom-Jsonc -JsoncContent '{"a": 1, "b": "texto"}'
        $result.a | Should -Be 1
        $result.b | Should -Be "texto"
    }

    It "remove comentários de linha inteira e converte o restante" {
        $jsonc = @'
{
    // isso é um comentário
    "a": 1,
    "b": "texto"
}
'@
        $result = ConvertFrom-Jsonc -JsoncContent $jsonc
        $result.a | Should -Be 1
        $result.b | Should -Be "texto"
    }

    It "preserva caminhos com barra invertida (não confunde com comentário)" {
        $jsonc = '{"path": "D:\\Repos\\projeto"}'
        $result = ConvertFrom-Jsonc -JsoncContent $jsonc
        $result.path | Should -Be "D:\Repos\projeto"
    }
}

Describe "Write-ConfigFileIfDifferent" {
    BeforeAll {
        $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("write-config-tests-" + [guid]::NewGuid())
        New-Item -ItemType Directory -Path $tmpDir | Out-Null
    }
    AfterAll {
        Remove-Item -Path $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    }

    It "cria o arquivo quando ele não existe" {
        $path = Join-Path $tmpDir "novo.txt"
        $changed = Write-ConfigFileIfDifferent -Path $path -Content "conteudo"
        $changed | Should -BeTrue
        Get-Content $path -Raw | Should -Match "conteudo"
    }

    It "não altera nem faz backup quando o conteúdo já é igual" {
        $path = Join-Path $tmpDir "igual.txt"
        Set-Content -Path $path -Value "mesmo conteudo" -NoNewline
        $changed = Write-ConfigFileIfDifferent -Path $path -Content "mesmo conteudo"
        $changed | Should -BeFalse
        (Get-ChildItem $tmpDir -Filter "igual.txt.bak-*").Count | Should -Be 0
    }

    It "faz backup antes de sobrescrever quando o conteúdo é diferente" {
        $path = Join-Path $tmpDir "diferente.txt"
        Set-Content -Path $path -Value "conteudo antigo" -NoNewline
        $changed = Write-ConfigFileIfDifferent -Path $path -Content "conteudo novo"
        $changed | Should -BeTrue
        Get-Content $path -Raw | Should -Match "conteudo novo"
        (Get-ChildItem $tmpDir -Filter "diferente.txt.bak-*").Count | Should -Be 1
    }
}

Describe "Ensure-Directory" {
    BeforeAll {
        $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("ensure-dir-tests-" + [guid]::NewGuid())
    }
    AfterAll {
        Remove-Item -Path $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    }

    It "cria a pasta quando ela não existe" {
        $target = Join-Path $tmpDir "pasta-nova"
        Test-Path $target | Should -BeFalse
        Ensure-Directory -Path $target
        Test-Path $target | Should -BeTrue
    }

    It "não falha quando a pasta já existe" {
        $target = Join-Path $tmpDir "pasta-existente"
        New-Item -ItemType Directory -Path $target -Force | Out-Null
        { Ensure-Directory -Path $target } | Should -Not -Throw
    }
}

Describe "Set-ManagedProfileBlock" {
    BeforeAll {
        $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("profile-block-tests-" + [guid]::NewGuid())
        New-Item -ItemType Directory -Path $tmpDir | Out-Null
    }
    AfterAll {
        Remove-Item -Path $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    }

    It "cria o arquivo com o bloco marcado quando ele não existe" {
        $path = Join-Path $tmpDir "profile-novo.ps1"
        $changed = Set-ManagedProfileBlock -Path $path -BlockContent "linha-1" -MarkerName "Teste"
        $changed | Should -BeTrue
        $content = Get-Content $path -Raw
        $content | Should -Match "# >>> Teste >>>"
        $content | Should -Match "linha-1"
        $content | Should -Match "# <<< Teste <<<"
    }

    It "preserva conteúdo do usuário fora do bloco marcado" {
        $path = Join-Path $tmpDir "profile-existente.ps1"
        Set-Content -Path $path -Value "Write-Host 'customização do usuário'"
        Set-ManagedProfileBlock -Path $path -BlockContent "linha-nova" -MarkerName "Teste" | Out-Null
        $content = Get-Content $path -Raw
        $content | Should -Match "customização do usuário"
        $content | Should -Match "linha-nova"
    }

    It "não altera nada quando o bloco já está igual (idempotente)" {
        $path = Join-Path $tmpDir "profile-idempotente.ps1"
        Set-ManagedProfileBlock -Path $path -BlockContent "linha-x" -MarkerName "Teste" | Out-Null
        $changed = Set-ManagedProfileBlock -Path $path -BlockContent "linha-x" -MarkerName "Teste"
        $changed | Should -BeFalse
    }

    It "atualiza só o bloco quando o conteúdo do bloco muda, preservando o resto" {
        $path = Join-Path $tmpDir "profile-atualiza.ps1"
        Set-Content -Path $path -Value "# comentário do usuário no topo"
        Set-ManagedProfileBlock -Path $path -BlockContent "versao-1" -MarkerName "Teste" | Out-Null
        $changed = Set-ManagedProfileBlock -Path $path -BlockContent "versao-2" -MarkerName "Teste"
        $changed | Should -BeTrue
        $content = Get-Content $path -Raw
        $content | Should -Match "comentário do usuário no topo"
        $content | Should -Match "versao-2"
        $content | Should -Not -Match "versao-1"
    }
}

Describe "New-VsConfigFile" {
    It "gera um .vsconfig válido a partir da lista de workloads" {
        $config = [pscustomobject]@{
            workloads = @(
                "Microsoft.VisualStudio.Workload.NetWeb",
                "Microsoft.VisualStudio.Workload.Data"
            )
        }
        $outputPath = Join-Path ([System.IO.Path]::GetTempPath()) "test.vsconfig"

        New-VsConfigFile -Config $config -OutputPath $outputPath | Out-Null
        $result = Get-Content $outputPath -Raw | ConvertFrom-Json

        $result.version | Should -Be "1.0"
        $result.components | Should -Contain "Microsoft.VisualStudio.Workload.NetWeb"
        $result.components | Should -Contain "Microsoft.VisualStudio.Workload.Data"
        $result.components.Count | Should -Be 2

        Remove-Item $outputPath -ErrorAction SilentlyContinue
    }

    It "reflete uma lista vazia de workloads sem quebrar" {
        $config = [pscustomobject]@{ workloads = @() }
        $outputPath = Join-Path ([System.IO.Path]::GetTempPath()) "test-empty.vsconfig"

        New-VsConfigFile -Config $config -OutputPath $outputPath | Out-Null
        $result = Get-Content $outputPath -Raw | ConvertFrom-Json

        $result.version | Should -Be "1.0"

        Remove-Item $outputPath -ErrorAction SilentlyContinue
    }
}

Describe "Format-ProcessArgument" {
    It "não altera argumentos sem espaço" {
        Format-ProcessArgument -Argument "--quiet" | Should -Be "--quiet"
    }

    It "não altera paths sem espaço, mesmo com barras invertidas" {
        Format-ProcessArgument -Argument "D:\VSDownloadCache" | Should -Be "D:\VSDownloadCache"
    }

    It "envolve em aspas argumentos com espaço" {
        $result = Format-ProcessArgument -Argument "--wait --quiet --path cache=D:\VSDownloadCache"
        $result | Should -Be '"--wait --quiet --path cache=D:\VSDownloadCache"'
    }

    It "não produz aspas aninhadas ambíguas (regressão do bug de exit code 87)" {
        # Historicamente este projeto quebrou a instalação do VS por montar
        # a string de override com aspas manuais aninhadas. Este teste
        # existe para não regredir: o resultado deve ter exatamente UM par
        # de aspas envolvendo o argumento inteiro, nunca aspas no meio.
        $arg = "--wait --quiet --norestart --path cache=D:\VSDownloadCache --config D:\logs\visualstudio.generated.vsconfig"
        $result = Format-ProcessArgument -Argument $arg

        ($result.ToCharArray() | Where-Object { $_ -eq '"' }).Count | Should -Be 2
        $result.StartsWith('"') | Should -BeTrue
        $result.EndsWith('"') | Should -BeTrue
    }
}

Describe "Get-RecommendedWslMemoryGB" {
    It "calcula 40% da RAM total para uma máquina de 16GB" {
        Get-RecommendedWslMemoryGB -TotalRamGB 16 | Should -Be 6
    }

    It "calcula 40% da RAM total para uma máquina de 32GB" {
        Get-RecommendedWslMemoryGB -TotalRamGB 32 | Should -Be 12
    }

    It "nunca retorna menos que 2GB, mesmo em máquinas com pouca RAM" {
        Get-RecommendedWslMemoryGB -TotalRamGB 4 | Should -Be 2
    }
}

Describe "Test-WingetPackageInstalled" {
    It "retorna falso quando o comando winget não existe" {
        Mock -CommandName winget -MockWith { throw "comando não encontrado" }
        $result = Test-WingetPackageInstalled -PackageId "Algum.Pacote.Inexistente"
        $result | Should -BeFalse
    }
}
