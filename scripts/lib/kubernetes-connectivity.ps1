


function Start-KubernetesPortForward {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Service,

        [Parameter(Mandatory = $true)]
        [int]$LocalPort,

        [Parameter(Mandatory = $true)]
        [int]$RemotePort,

        [string]$Namespace = "default"
    )

    Write-Host "`nIniciando Kubernetes port-forward..." -ForegroundColor Cyan

    $Arguments = @(
        "port-forward"
        "-n"
        $Namespace
        "svc/$Service"
        "${LocalPort}:${RemotePort}"
    )

    $Process = Start-Process `
        -FilePath "kubectl" `
        -ArgumentList $Arguments `
        -PassThru

    if (-not $Process) {
        throw "Não foi possível iniciar o Kubernetes port-forward."
    }

    Write-Host "Port-forward iniciado. PID: $($Process.Id)" -ForegroundColor Green

    return $Process
}

function Stop-KubernetesPortForward {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $false)]
        [System.Diagnostics.Process]$Process
    )

    if (-not $Process) {
        return
    }

    if (-not $Process.HasExited) {
        Stop-Process -Id $Process.Id -Force
        Write-Host "Port-forward encerrado." -ForegroundColor Yellow
    }
}

