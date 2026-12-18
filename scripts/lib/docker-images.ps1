


function Test-DockerImageExists {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Image
    )

    # docker image ls retorna uma lista vazia quando não encontra
    # a imagem, sem gerar o erro esperado de docker image inspect.
    $ImageIds = @(docker image ls --quiet --no-trunc $Image)

    if ($LASTEXITCODE -ne 0) {
        throw "Falha ao consultar o cache local do Docker."
    }

    return ($ImageIds.Count -gt 0)
}

function Get-ImageFingerprint {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Image
    )

    if ($Image -like "ghcr.io/*") {
        $InspectOutput = docker image inspect $Image --format '{{json .RepoDigests}}'

        if ($LASTEXITCODE -ne 0) {
            throw "Não foi possível inspecionar a imagem '$Image'."
        }

        $RepoDigests = @($InspectOutput | ConvertFrom-Json)
        $Repository = $Image -replace ':[^/:]+$', ''

        $RepoDigest = $RepoDigests |
            Where-Object { $_ -like "$Repository@sha256:*" } |
            Select-Object -First 1

        if (-not $RepoDigest) {
            throw "Não foi possível obter o digest do registry para '$Image'."
        }

        return $RepoDigest.Substring($RepoDigest.IndexOf("@") + 1)
    }

    $ImageId = docker image inspect $Image --format '{{.Id}}'

    if ($LASTEXITCODE -ne 0) {
        throw "Não foi possível obter o ID da imagem local '$Image'."
    }

    return $ImageId.Trim()
}

function Ensure-LocalBuildImage {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Image,

        [Parameter(Mandatory = $true)]
        [string]$BuildContext,

        [switch]$RefreshImages
    )

    $Dockerfile = Join-Path $BuildContext "Dockerfile"

    if (-not (Test-Path $Dockerfile -PathType Leaf)) {
        throw "Dockerfile não encontrado: $Dockerfile"
    }

    $ImageExists = Test-DockerImageExists -Image $Image

    if (-not $ImageExists -or $RefreshImages) {

        if ($RefreshImages) {
            Write-Host "Reconstruindo imagem local: $Image"
        }
        else {
            Write-Host "Imagem local ausente. Construindo: $Image"
        }

        docker build `
            --tag $Image `
            --file $Dockerfile `
            $BuildContext

        if ($LASTEXITCODE -ne 0) {
            throw "Falha ao construir a imagem '$Image'."
        }
    }
    else {
        Write-Host "Imagem local '$Image' encontrada. Reutilizando cache." -ForegroundColor Green
    }
}

function Ensure-LocalPullImage {
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourceImage,

        [Parameter(Mandatory = $true)]
        [string]$RuntimeImage,

        [switch]$PullIfMissing,

        [switch]$RefreshImages
    )

    $RuntimeExists = Test-DockerImageExists -Image $RuntimeImage

    if ($RuntimeExists -and -not $RefreshImages) {
        Write-Host "Imagem de runtime '$RuntimeImage' encontrada. Reutilizando cache." -ForegroundColor Green
        return
    }

    $SourceExists = Test-DockerImageExists -Image $SourceImage

    if ($RefreshImages -or -not $SourceExists) {

        if (-not $RefreshImages -and -not $PullIfMissing) {
            throw "Imagem de origem '$SourceImage' não encontrada e PullIfMissing está desabilitado."
        }

        if ($RefreshImages) {
            Write-Host "Atualizando imagem de origem: $SourceImage"
        }
        else {
            Write-Host "Imagem de origem ausente. Baixando: $SourceImage"
        }

        docker pull $SourceImage

        if ($LASTEXITCODE -ne 0) {
            throw "Falha ao baixar a imagem '$SourceImage'."
        }
    }

    if ($SourceImage -ne $RuntimeImage) {
        Write-Host "Aplicando tag local: $SourceImage -> $RuntimeImage"

        docker tag $SourceImage $RuntimeImage

        if ($LASTEXITCODE -ne 0) {
            throw "Falha ao aplicar a tag '$RuntimeImage' na imagem '$SourceImage'."
        }
    }

    if (-not (Test-DockerImageExists -Image $RuntimeImage)) {
        throw "Imagem de runtime '$RuntimeImage' não está disponível após a aquisição."
    }

    Write-Host "Imagem de runtime '$RuntimeImage' preparada." -ForegroundColor Green
}
