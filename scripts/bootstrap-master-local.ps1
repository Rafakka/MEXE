
param (
    [Parameter(
        Position = 0,
        Mandatory = $true
    )]
    [ValidateSet("smoke", "kube", "func", "all")]
    [string]$Mode
)

$ErrorActionPreference = "Stop"

$MexeRoot = Split-Path -Parent $PSScriptRoot

function Build-MexeImages {

    Write-Host ""
    Write-Host "======================================" -ForegroundColor Cyan
    Write-Host "Construindo imagens MEXE" -ForegroundColor Cyan
    Write-Host "======================================"

    Push-Location $MexeRoot

    try {
        docker compose build

        if ($LASTEXITCODE -ne 0) {
            throw "Falha ao construir imagens Docker."
        }
    }
    finally {
        Pop-Location
    }

    Write-Host ""
    Write-Host "Build das imagens MEXE concluído." -ForegroundColor Green
}

Write-Host "======================================" -ForegroundColor Cyan
Write-Host "       MEXE Local Bootstrap" -ForegroundColor Cyan
Write-Host "======================================" -ForegroundColor Cyan

function Assert-Command {
    param (
        [string]$Command,
        [string]$Name
    )

    if (-not (Get-Command $Command -ErrorAction SilentlyContinue)) {
        Write-Host ""
        Write-Host "ERRO: $Name não está instalado ou não está no PATH." -ForegroundColor Red
        Write-Host "Instale $Name e execute o bootstrap novamente."
        throw "Pré-requisito ausente: $Name"
    }

    Write-Host "$Name OK." -ForegroundColor Green
}

function Assert-Docker {
    Assert-Command `
        -Command "docker" `
        -Name "Docker"

    docker info | Out-Null

    if ($LASTEXITCODE -ne 0) {
        Write-Host ""
        Write-Host "ERRO: Docker está instalado, mas não está disponível." -ForegroundColor Red
        Write-Host "Verifique se o Docker Engine está em execução e execute o bootstrap novamente."
        throw "Docker não está disponível."
    }

    Write-Host "Docker Engine OK." -ForegroundColor Green
}

function Assert-Path {
    param (
        [string]$Path,
        [string]$Name
    )

    if (-not (Test-Path $Path)) {
        Write-Host ""
        Write-Host "ERRO: $Name não encontrado:" -ForegroundColor Red
        Write-Host $Path
        throw "Recurso obrigatório ausente: $Name"
    }

    Write-Host "$Name OK." -ForegroundColor Green
}


function Assert-CommonPrerequisites {
    Write-Host "`n== Common prerequisites ==" -ForegroundColor Yellow

    Assert-Path -Path (Join-Path $MexeRoot "scripts") -Name "scripts directory"
}

function Assert-DockerPrerequisites {
    Write-Host "`n== Docker prerequisites ==" -ForegroundColor Yellow
    Assert-Docker
}

function Assert-KubernetesPrerequisites {
    Write-Host "`n== Kubernetes prerequisites ==" -ForegroundColor Yellow
    Assert-Command -Command "kubectl" -Name "kubectl"
}

function Assert-KindPrerequisites {
    Write-Host "`n== Kind provider prerequisites ==" -ForegroundColor Yellow

    Assert-DockerPrerequisites
    Assert-Command -Command "kind" -Name "Kind"
    Assert-Path -Path (Join-Path $MexeRoot "cluster.yaml") -Name "cluster.yaml"
}

function Assert-KubernetesDeploymentPrerequisites {
    Write-Host "`n== Kubernetes deployment prerequisites ==" -ForegroundColor Yellow

    Assert-KubernetesPrerequisites
    Assert-Path -Path (Join-Path $MexeRoot "k8s") -Name "k8s directory"
}

function Assert-ModePrerequisites {
    Assert-CommonPrerequisites

    switch ($Mode) {
        "smoke" {
            Assert-DockerPrerequisites
            Assert-KubernetesPrerequisites
        }
        "kube" {
            Assert-KindPrerequisites
            Assert-KubernetesDeploymentPrerequisites
        }
        "func" {
            Write-Host "Nenhum provider local necessário. O teste verificará o backend." -ForegroundColor Green
        }
        "all" {
            Assert-KindPrerequisites
            Assert-KubernetesDeploymentPrerequisites
        }
    }

    Write-Host "`n== Prerequisites OK ==" -ForegroundColor Green
}

function Invoke-MexeScript {
    param (
        [string]$ScriptName
    )

    $ScriptPath = Join-Path $PSScriptRoot $ScriptName

    if (-not (Test-Path $ScriptPath)) {
        throw "Script '$ScriptName' não encontrado."
    }

    Write-Host ""
    Write-Host "======================================" -ForegroundColor Cyan
    Write-Host "Executando: $ScriptName" -ForegroundColor Cyan
    Write-Host "======================================" -ForegroundColor Cyan

    & $ScriptPath

    if (-not $?) {
        throw "O script '$ScriptName' falhou."
    }

    Write-Host ""
    Write-Host "$ScriptName concluído." -ForegroundColor Green
    }

try {

    Assert-ModePrerequisites

    Write-Host ""
    Write-Host "Modo selecionado: $Mode" -ForegroundColor Cyan

    switch ($Mode) {
    "smoke" {
        Build-MexeImages
        Invoke-MexeScript -ScriptName "smoke-test.ps1"
       }

    "kube" {
       Invoke-MexeScript -ScriptName "kube-bootstrap.ps1"
       }

    "func" {
        Invoke-MexeScript -ScriptName "func-bootstrap.ps1"
        }

    "all" {
        Build-MexeImages
        Invoke-MexeScript -ScriptName "kube-bootstrap.ps1"
        Invoke-MexeScript -ScriptName "smoke-test.ps1"
        Invoke-MexeScript -ScriptName "func-bootstrap.ps1"
        }
    }

    Write-Host ""
    Write-Host "======================================" -ForegroundColor Green
    Write-Host "       MEXE BOOTSTRAP PASSED" -ForegroundColor Green
    Write-Host "======================================" -ForegroundColor Green
}
catch {

    Write-Host ""
    Write-Host "======================================" -ForegroundColor Red
    Write-Host "       MEXE BOOTSTRAP ABORTED" -ForegroundColor Red
    Write-Host "======================================" -ForegroundColor Red

    Write-Host ""
    Write-Host $_.Exception.Message -ForegroundColor Red

    exit 1
}
