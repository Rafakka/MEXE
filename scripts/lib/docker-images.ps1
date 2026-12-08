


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
