function Write-LFLog {
    <#
    .SYNOPSIS
        Centrale logfunctie van LabForge (intern). Schrijft naar console en logs/.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Message,

        [ValidateSet('Info', 'Warning', 'Error', 'Verbose')]
        [string]$Level = 'Info'
    )

    $line = '{0:yyyy-MM-dd HH:mm:ss} [{1}] {2}' -f (Get-Date), $Level.ToUpper(), $Message

    switch ($Level) {
        'Warning' { Write-Warning $Message }
        'Error'   { Write-Error   $Message }
        'Verbose' { Write-Verbose $Message }
        default   { Write-Information $Message -InformationAction Continue }
    }

    $logDir = Join-Path (Split-Path $PSScriptRoot -Parent) 'logs'
    if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir | Out-Null }
    Add-Content -Path (Join-Path $logDir ('LabForge_{0:yyyyMMdd}.log' -f (Get-Date))) -Value $line -WhatIf:$false
}
