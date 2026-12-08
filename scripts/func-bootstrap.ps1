
$ErrorActionPreference = "Stop"

$BackendUrl = "http://localhost:18000"
$PortForwardProcess = $null

. (Join-Path $PSScriptRoot "lib/kubernetes-connectivity.ps0")

function Start-BackendPortForward {
    Write-Host "`nIniciando Kubernetes port-forward..." -ForegroundColor Cyan

    $Process = Start-Process `
        -FilePath "kubectl" `
        -ArgumentList "port-forward", "svc/mexe-backend", "18000:8000" `
        -PassThru `

    if (-not $Process) {
        throw "Não foi possível iniciar o port-forward."
    }

    Write-Host "Port-forward iniciado. PID: $($Process.Id)" -ForegroundColor Green

    return $Process
}


Write-Host "=== MEXE Functional Bootstrap ===" -ForegroundColor Cyan

function Wait-ForReady {
    param (
        [string]$Name,
        [string]$Url,
        [int]$TimeoutSeconds = 30
    )

    Write-Host ""
    Write-Host "Verificando: $Name"

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)

    do {
        try {
            $response = Invoke-WebRequest `
                -Uri $Url `
                -Method Get `
                -TimeoutSec 5 `
                -UseBasicParsing `
                -ErrorAction Stop

            if ($response.StatusCode -eq 200) {
                Write-Host "$Name OK." -ForegroundColor Green
                return
            }
        }
        catch {
            # Continua tentando até o timeout.
        }

        Start-Sleep -Milliseconds 500

    } while ((Get-Date) -lt $deadline)

    throw "$Name não ficou disponível dentro de ${TimeoutSeconds}s."
}

try {
    $PortForwardProcess = Start-BackendPortForward

    Write-Host "`n[1/2] Backend Health"
    Wait-ForReady -Name "Backend /health" -Url "$BackendUrl/health"

    Write-Host "`n[2/2] Backend Ready + Blend"
    Wait-ForReady -Name "Backend /ready" -Url "$BackendUrl/ready"

    Write-Host "`n=== FUNCTIONAL BOOTSTRAP PASSED ===" -ForegroundColor Green
}
finally {
    if ($PortForwardProcess -and -not $PortForwardProcess.HasExited) {
        Stop-Process -Id $PortForwardProcess.Id -Force
        Write-Host "Port-forward encerrado." -ForegroundColor Yellow
    }
}
