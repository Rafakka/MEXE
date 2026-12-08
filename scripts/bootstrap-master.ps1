
[CmdletBinding()]
param (
    [Parameter(Mandatory = $true)]
    [ValidateSet("local", "development", "staging", "production")]
    [string]$Environment,

    [Parameter(Mandatory = $true)]
    [ValidateSet("kind", "azure-aks", "aws-eks", "gcp-gke")]
    [string]$Provider,

    [Parameter(Mandatory = $true)]
    [ValidateSet("smoke", "kube", "func", "all")]
    [string]$Mode
)

$ErrorActionPreference = "Stop"

$MexeRoot = Split-Path -Parent $PSScriptRoot
$ScriptsRoot = $PSScriptRoot

function Assert-Command {
    param (
        [string]$Command,
        [string]$Name
    )

    if (-not (Get-Command $Command -ErrorAction SilentlyContinue)) {
        throw "Pré-requisito ausente: $Name"
    }

    Write-Host "$Name OK." -ForegroundColor Green
}

function Assert-Path {
    param (
        [string]$Path,
        [string]$Name
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Recurso obrigatório ausente: $Name ($Path)"
    }

    Write-Host "$Name OK." -ForegroundColor Green
}

function Assert-Docker {
    Assert-Command -Command "docker" -Name "Docker"

    docker info | Out-Null

    if ($LASTEXITCODE -ne 0) {
        throw "Docker Engine não está disponível."
    }

    Write-Host "Docker Engine OK." -ForegroundColor Green
}

function Assert-CommonPrerequisites {
    Write-Host "`n== Common prerequisites ==" -ForegroundColor Yellow
    Assert-Path -Path $ScriptsRoot -Name "scripts directory"
}

function Assert-KindPrerequisites {
    Write-Host "`n== Kind provider prerequisites ==" -ForegroundColor Yellow

    Assert-Docker
    Assert-Command -Command "kind" -Name "Kind"
    Assert-Path -Path (Join-Path $MexeRoot "cluster.yaml") -Name "cluster.yaml"
}

function Assert-KubernetesDeploymentPrerequisites {
    Write-Host "`n== Kubernetes deployment prerequisites ==" -ForegroundColor Yellow

    Assert-Command -Command "kubectl" -Name "kubectl"
    Assert-Path -Path (Join-Path $MexeRoot "k8s") -Name "k8s directory"
}

function Assert-ModePrerequisites {
    Assert-CommonPrerequisites

    switch ($Mode) {
        "smoke" {
            Assert-Docker
            Assert-Command -Command "kubectl" -Name "kubectl"
        }
        "kube" {
            Assert-KindPrerequisites
            Assert-KubernetesDeploymentPrerequisites
        }
        "func" {
            Write-Host "Backend será verificado pelo teste funcional." -ForegroundColor Green
        }
        "all" {
            Assert-KindPrerequisites
            Assert-KubernetesDeploymentPrerequisites
        }
    }
}

function Build-MexeImages {
    Write-Host "`n== Building MEXE images ==" -ForegroundColor Yellow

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

    Write-Host "Build das imagens MEXE concluído." -ForegroundColor Green
}

function Invoke-MexeScript {
    param (
        [string]$ScriptName
    )

    $ScriptPath = Join-Path $ScriptsRoot $ScriptName

    Assert-Path -Path $ScriptPath -Name $ScriptName

    Write-Host "`nExecutando: $ScriptName" -ForegroundColor Cyan

    & $ScriptPath

    if (-not $?) {
        throw "O script '$ScriptName' falhou."
    }

    Write-Host "$ScriptName concluído." -ForegroundColor Green
}

try {
    Write-Host "======================================" -ForegroundColor Cyan
    Write-Host "          MEXE Bootstrap" -ForegroundColor Cyan
    Write-Host "======================================" -ForegroundColor Cyan

    Write-Host "Environment: $Environment"
    Write-Host "Provider:    $Provider"
    Write-Host "Mode:        $Mode"

    if ($Provider -ne "kind") {
        throw "Provider '$Provider' ainda não possui adapter implementado."
    }

    Assert-ModePrerequisites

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

    Write-Host "`nMEXE BOOTSTRAP PASSED" -ForegroundColor Green
}
catch {
    Write-Host "`nMEXE BOOTSTRAP ABORTED" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}

