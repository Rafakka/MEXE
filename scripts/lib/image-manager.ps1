
. (Join-Path $PSScriptRoot "docker-images.ps1")

function Test-ImageDefinition {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Definition
    )

    $RequiredFields = @(
        "Name",
        "SourceImage",
        "RuntimeImage",
        "Acquisition",
        "BuildContext",
        "PullIfMissing"
    )

    foreach ($Field in $RequiredFields) {
        if (-not $Definition.ContainsKey($Field)) {
            throw "Definição de imagem inválida: campo '$Field' ausente."
        }
    }

    if ([string]::IsNullOrWhiteSpace($Definition.Name)) {
        throw "O campo 'Name' não pode ser vazio."
    }

    if ([string]::IsNullOrWhiteSpace($Definition.SourceImage)) {
        throw "O campo 'SourceImage' não pode ser vazio."
    }

    if ([string]::IsNullOrWhiteSpace($Definition.RuntimeImage)) {
        throw "O campo 'RuntimeImage' não pode ser vazio."
    }

    if ($Definition.Acquisition -notin @("Build", "Pull")) {
        throw "Estratégia de aquisição inválida: '$($Definition.Acquisition)'. Use 'Build' ou 'Pull'."
    }

    if ($Definition.Acquisition -eq "Build") {
        if ([string]::IsNullOrWhiteSpace($Definition.BuildContext)) {
            throw "BuildContext é obrigatório para imagens com Acquisition = 'Build'."
        }
    }

    if ($Definition.PullIfMissing -isnot [bool]) {
        throw "O campo 'PullIfMissing' deve ser booleano."
    }

    return $true
}

function Ensure-ManagedImage {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Definition,

        [switch]$RefreshImages
    )

    Test-ImageDefinition -Definition $Definition | Out-Null

    Write-Host ""
    Write-Host "Preparando imagem: $($Definition.Name)"
    Write-Host "Estratégia: $($Definition.Acquisition)"

    switch ($Definition.Acquisition) {

        "Build" {
            Ensure-LocalBuildImage `
                -Image $Definition.RuntimeImage `
                -BuildContext $Definition.BuildContext `
                -RefreshImages:$RefreshImages
        }

        "Pull" {
            Ensure-LocalPullImage `
                -SourceImage $Definition.SourceImage `
                -RuntimeImage $Definition.RuntimeImage `
                -PullIfMissing:$Definition.PullIfMissing `
                -RefreshImages:$RefreshImages
        }

        default {
            throw "Estratégia não suportada: $($Definition.Acquisition)"
        }
    }

    Write-Host "Imagem '$($Definition.Name)' preparada com sucesso." -ForegroundColor Green
}


function Ensure-ManagedImageAvailable {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Definition,

        [Parameter(Mandatory = $true)]
        [scriptblock]$DistributeImage,

        [switch]$RefreshImages
    )

    Test-ImageDefinition -Definition $Definition | Out-Null

    # Primeiro garante que a imagem esteja preparada localmente.
    Ensure-ManagedImage `
        -Definition $Definition `
        -RefreshImages:$RefreshImages

    # Depois delega a distribuição ao provider selecionado.
    Write-Host "Distribuindo imagem '$($Definition.RuntimeImage)'..."

    & $DistributeImage $Definition.RuntimeImage

    Write-Host "Imagem '$($Definition.Name)' disponível no provider." -ForegroundColor Green
}

