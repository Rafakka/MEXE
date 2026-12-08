
$ErrorActionPreference = "Stop"

$BackendUrl = "http://localhost:18000"
$PortForward = $null

. (Join-Path $PSScriptRoot "lib/kubernetes-connectivity.ps1")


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
    $PortForward = Start-KubernetesPortForward -Service "mexe-backend" -LocalPort 18000 -RemotePort 8000

    $BackendUrl = "http://localhost:$($PortForward.LocalPort)"

    Write-Host "`n[1/2] Backend Health"
    Wait-ForReady -Name "Backend /health" -Url "$BackendUrl/health"

    Write-Host "`n[2/2] Backend Ready + Blend"
    Wait-ForReady -Name "Backend /ready" -Url "$BackendUrl/ready"

    Write-Host "`n=== FUNCTIONAL BOOTSTRAP PASSED ===" -ForegroundColor Green
}
finally {
    if ($PortForward) {
        Stop-KubernetesPortForward `
            -Process $PortForward.Process `
            -OutputFile $PortForward.OutputFile `
            -ErrorFile $PortForward.ErrorFile
    }
}
