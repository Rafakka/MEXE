
function Get-KubernetesProcessDiagnostics {
    [CmdletBinding()]
    param (
        [string]$OutputFile,
        [string]$ErrorFile
    )

    $Diagnostics = @()

    foreach ($File in @($OutputFile, $ErrorFile)) {
        if ($File -and (Test-Path -LiteralPath $File)) {
            $Content = Get-Content -LiteralPath $File -Raw -ErrorAction SilentlyContinue

            if (-not [string]::IsNullOrWhiteSpace($Content)) {
                $Diagnostics += $Content.Trim()
            }
        }
    }

    if ($Diagnostics.Count -gt 0) {
        return ($Diagnostics -join "`n")
    }

    return "Nenhuma mensagem adicional foi capturada pelo processo."
}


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

        [string]$Address = "localhost",

        [ValidateRange(1, 120)]
        [int]$StartupTimeoutSeconds = 15
    )

    Write-Host "`nIniciando Kubernetes port-forward..." -ForegroundColor Cyan

    $SelectedPort = Get-KubernetesAvailablePort -PreferredPort $LocalPort

    $Arguments = @(
        "port-forward"
        "--address"
        $Address
        "-n"
        $Namespace
        "svc/$Service"
        "${SelectedPort}:${RemotePort}"
    )

    $Process = $null

    $OutputFile = [System.IO.Path]::GetTempFileName()
    $ErrorFile = [System.IO.Path]::GetTempFileName()

    try {
        $Process = Start-Process `
            -FilePath "kubectl" `
            -ArgumentList $Arguments `
            -PassThru `
            -RedirectStandardOutput $OutputFile `
            -RedirectStandardError $ErrorFile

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
            OutputFile = $OutputFile
            ErrorFile = $ErrorFile
        }
    }
    catch {
       $OriginalError = $_.Exception.Message

        try {
            if ($Process) {
                $Process.Refresh()

                if (-not $Process.HasExited) {
                    Stop-Process -Id $Process.Id -Force
                }
            }

            $Diagnostics = Get-KubernetesProcessDiagnostics `
                -OutputFile $OutputFile `
                -ErrorFile $ErrorFile
        }
        catch {
            $Diagnostics = "Não foi possível recuperar os detalhes do processo: $($_.Exception.Message)"
        }
        finally {
            Remove-Item -LiteralPath $OutputFile, $ErrorFile -Force -ErrorAction SilentlyContinue
        }

        throw "$OriginalError`nDetalhes do kubectl:`n$Diagnostics"
    }
}

function Stop-KubernetesPortForward {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $false)]
        [System.Diagnostics.Process]$Process,

        [string]$OutputFile,

        [string]$ErrorFile
    )

    if ($Process) {
        $Process.Refresh()

        if (-not $Process.HasExited) {
            Stop-Process -Id $Process.Id -Force
            Write-Host "Port-forward encerrado." -ForegroundColor Yellow
        }
    }

    $TemporaryFiles = @($OutputFile, $ErrorFile) |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) }

    if ($TemporaryFiles.Count -gt 0) {
        Remove-Item -LiteralPath $TemporaryFiles -Force -ErrorAction SilentlyContinue
    }
}

