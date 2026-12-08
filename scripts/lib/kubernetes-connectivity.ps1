
function Test-KubernetesPortForwardReady {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 65535)]
        [int]$Port
    )

    $Client = $null

    try {
        $Client = [System.Net.Sockets.TcpClient]::new()
        $Client.Connect("127.0.0.1", $Port)
        return $true
    }
    catch {
        return $false
    }
    finally {
        if ($Client) {
            $Client.Dispose()
        }
    }
}

function Test-KubernetesLocalPort {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 65535)]
        [int]$Port
    )

    $Listener = $null

    try {
        $Listener = [System.Net.Sockets.TcpListener]::new(
            [System.Net.IPAddress]::Loopback,
            $Port
        )

        $Listener.Start()
        return $true
    }
    catch [System.Net.Sockets.SocketException] {
        return $false
    }
    finally {
        if ($Listener) {
            $Listener.Stop()
        }
    }
}

function Get-KubernetesAvailablePort {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 65535)]
        [int]$PreferredPort,

        [ValidateRange(1, 100)]
        [int]$MaxAttempts = 20
    )

    for ($Offset = 0; $Offset -lt $MaxAttempts; $Offset++) {
        $CandidatePort = $PreferredPort + $Offset

        if ($CandidatePort -gt 65535) {
            break
        }

        if (Test-KubernetesLocalPort -Port $CandidatePort) {
            if ($CandidatePort -ne $PreferredPort) {
                Write-Host "Porta $PreferredPort ocupada. Alternativa encontrada: $CandidatePort" -ForegroundColor Yellow
            }

            return $CandidatePort
        }
    }

    throw "Não foi encontrada uma porta disponível a partir de $PreferredPort."
}

function Start-KubernetesPortForward {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Service,

        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 65535)]
        [int]$LocalPort,

        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 65535)]
        [int]$RemotePort,

        [string]$Namespace = "default",

        [ValidateRange(1, 120)]
        [int]$StartupTimeoutSeconds = 15
    )

    Write-Host "`nIniciando Kubernetes port-forward..." -ForegroundColor Cyan

    $SelectedPort = Get-KubernetesAvailablePort -PreferredPort $LocalPort

    $Arguments = @(
        "port-forward"
        "-n"
        $Namespace
        "svc/$Service"
        "${SelectedPort}:${RemotePort}"
    )

    $Process = $null

    try {
        $Process = Start-Process `
            -FilePath "kubectl" `
            -ArgumentList $Arguments `
            -PassThru

        if (-not $Process) {
            throw "Não foi possível iniciar o Kubernetes port-forward."
        }

        Write-Host "Aguardando estabelecimento do port-forward..." -ForegroundColor Cyan

        $Deadline = (Get-Date).AddSeconds($StartupTimeoutSeconds)
        $ConnectionReady = $false

        while ((Get-Date) -lt $Deadline) {
            $Process.Refresh()

            if ($Process.HasExited) {
                throw "O processo kubectl encerrou inesperadamente. Exit code: $($Process.ExitCode)"
            }

            if (Test-KubernetesPortForwardReady -Port $SelectedPort) {
                $ConnectionReady = $true
                break
            }

            Start-Sleep -Milliseconds 250
        }

        if (-not $ConnectionReady) {
            throw "Port-forward não ficou disponível dentro de ${StartupTimeoutSeconds}s."
        }

        Write-Host "Port-forward estabelecido. PID: $($Process.Id)" -ForegroundColor Green
        Write-Host "Conexão: localhost:$SelectedPort -> $Service`:$RemotePort"

        return [PSCustomObject]@{
            Process   = $Process
            LocalPort = $SelectedPort
        }
    }
    catch {
        if ($Process) {
            $Process.Refresh()

            if (-not $Process.HasExited) {
                Stop-Process -Id $Process.Id -Force
            }
        }

        throw
    }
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

    $Process.Refresh()

    if (-not $Process.HasExited) {
        Stop-Process -Id $Process.Id -Force
        Write-Host "Port-forward encerrado." -ForegroundColor Yellow
    }
}

