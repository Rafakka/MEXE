

function Reset-KindCluster {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$ClusterName,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$ClusterConfig,

        [Parameter(Mandatory = $true)]
        [bool]$SecurityExporterEnabled,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$SecurityResultsDir
    )

    $ErrorActionPreference = "Stop"

    $ControlPlaneName = "$ClusterName-control-plane"

    # ------------------------------------------------------------
    # Configurar provider do Kind
    # ------------------------------------------------------------

    $env:KIND_EXPERIMENTAL_PROVIDER = "docker"

    # ------------------------------------------------------------
    # Validar configuração
    # ------------------------------------------------------------

    if (-not (Test-Path $ClusterConfig -PathType Leaf)) {
        throw "Configuração do Kind não encontrada: $ClusterConfig"
    }

    # ------------------------------------------------------------
    # Remover cluster existente
    # ------------------------------------------------------------

    Write-Host "`nVerificando cluster Kind existente..." -ForegroundColor Cyan

    $KindClusters = @(kind get clusters 2>&1)
    $KindExitCode = $LASTEXITCODE

    if ($KindExitCode -eq 0) {

        if ($KindClusters -contains $ClusterName) {

            Write-Host "Removendo cluster '$ClusterName' existente..." -ForegroundColor Yellow

            kind delete cluster --name $ClusterName

            if ($LASTEXITCODE -ne 0) {
                throw "Falha ao remover o cluster '$ClusterName'."
            }
        }
    }
    else {

        $NoClustersFound = $KindClusters -match "No kind clusters found"

        if (-not $NoClustersFound) {
            throw "Falha ao consultar os clusters Kind: $KindClusters"
        }
    }

    # ------------------------------------------------------------
    # Remover container órfão
    # ------------------------------------------------------------

    Write-Host "`nVerificando container control-plane..." -ForegroundColor Cyan

    $ExistingContainer = docker ps -a `
        --filter "name=^/$ControlPlaneName$" `
        --format "{{.Names}}"

    if ($LASTEXITCODE -ne 0) {
        throw "Falha ao consultar containers Docker."
    }

    if ($ExistingContainer -contains $ControlPlaneName) {

        Write-Host "Removendo container órfão '$ControlPlaneName'..." -ForegroundColor Yellow

        docker rm -f $ControlPlaneName

        if ($LASTEXITCODE -ne 0) {
            throw "Falha ao remover container '$ControlPlaneName'."
        }
    }

    # ------------------------------------------------------------
    # Preparar configuração temporária
    # ------------------------------------------------------------

    $KindConfig = Join-Path `
        ([System.IO.Path]::GetTempPath()) `
        "$([System.IO.Path]::GetRandomFileName()).yaml"

    try {

        $ClusterYaml = Get-Content $ClusterConfig -Raw

        if ($SecurityExporterEnabled) {

            if (-not (Test-Path $SecurityResultsDir -PathType Container)) {
                throw "Security results habilitado, mas o diretório não existe: $SecurityResultsDir"
            }

            $SecurityMount = @"
    extraMounts:
      - hostPath: $SecurityResultsDir
        containerPath: /mnt/mexe-security-results
        readOnly: true
"@

            $ClusterYaml = $ClusterYaml -replace `
                '(?m)^(\s+image:\s+kindest/node:[^\r\n]+)', `
                "`$1`n$SecurityMount"
        }

        Set-Content `
            -Path $KindConfig `
            -Value $ClusterYaml `
            -Encoding UTF8

        Write-Host "`nConfiguração temporária do Kind criada." -ForegroundColor Green
        Get-Content $KindConfig

        # ------------------------------------------------------------
        # Criar cluster
        # ------------------------------------------------------------

        Write-Host "`nCriando cluster '$ClusterName'..." -ForegroundColor Cyan

        kind create cluster `
            --config $KindConfig `
            --name $ClusterName `
            --wait 5m `
            --retain

        if ($LASTEXITCODE -ne 0) {
            throw "Falha ao criar o cluster '$ClusterName'."
        }

        Write-Host "Cluster '$ClusterName' criado com sucesso." -ForegroundColor Green
    }
    finally {

        Remove-Item `
            -Path $KindConfig `
            -Force `
            -ErrorAction SilentlyContinue
    }

    # ------------------------------------------------------------
    # Retornar informações do cluster
    # ------------------------------------------------------------

    return [PSCustomObject]@{
        Provider        = "kind"
        ClusterName     = $ClusterName
        ControlPlane    = $ControlPlaneName
        SecurityMounted = $SecurityExporterEnabled
    }
    }

function Connect-KindCluster {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$ClusterName,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$KubeconfigPath
    )

    $ErrorActionPreference = "Stop"

    $ControlPlaneName = "$ClusterName-control-plane"

    Write-Host "`nVerificando container do control-plane..." -ForegroundColor Cyan

    $ControlPlaneRunning = docker inspect `
        --format '{{.State.Running}}' `
        $ControlPlaneName 2>$null

    if ($LASTEXITCODE -ne 0) {
        throw "Não foi possível localizar o container '$ControlPlaneName'."
    }

    if ($ControlPlaneRunning.Trim() -ne "true") {
        throw "O container '$ControlPlaneName' não está em execução."
    }

    Write-Host "Control-plane em execução." -ForegroundColor Green

    Write-Host "`nExportando kubeconfig do Kind..." -ForegroundColor Cyan

    kind export kubeconfig `
        --name $ClusterName `
        --kubeconfig $KubeconfigPath

    if ($LASTEXITCODE -ne 0) {
        throw "Não foi possível exportar o kubeconfig."
    }

    $env:KUBECONFIG = $KubeconfigPath

    kubectl config use-context "kind-$ClusterName"

    if ($LASTEXITCODE -ne 0) {
        throw "Não foi possível selecionar o contexto kind-$ClusterName."
    }

    Write-Host "Kubeconfig configurado." -ForegroundColor Green
}


function Test-KindSecurityResults {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$ClusterName,

        [Parameter(Mandatory = $true)]
        [bool]$SecurityExporterEnabled,

        [Parameter(Mandatory = $true)]
        [string]$SecurityResultsDir
    )

    Write-Host "`nVerificando security/results dentro do Kind..."

    if (-not $SecurityExporterEnabled) {
        Write-Host "Security exporter desabilitado. Verificação ignorada." -ForegroundColor Yellow
        return
    }

    $CurrentDir = Join-Path $SecurityResultsDir "current"

    if (-not (Test-Path $CurrentDir -PathType Container)) {
        Write-Warning "Diretório security/results/current não encontrado no host."
        Write-Warning "Observe o mecanismo de atualização."
        return
    }

    $NodeContainer = "$ClusterName-control-plane"

    docker exec $NodeContainer sh -c `
        "test -d /mnt/mexe-security-results/current"

    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Kind não está vendo security/results/current."
        Write-Warning "Observe o mecanismo de atualização."
        return
    }

    Write-Host "Kind atualizado: security/results está visível no mount." -ForegroundColor Green
}


