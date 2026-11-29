function Resolve-LFProviderName {
    <#
    .SYNOPSIS
        Bepaalt welke provider gebruikt wordt voor een template op een host.
    .DESCRIPTION
        De host (config) bepaalt de provider. Vraagt de template een specifieke provider
        (veld "provider") en verschilt die van de host, dan volgt een fout.
    .EXAMPLE
        Resolve-LFProviderName -Template $template -HostConfig $config.Hosts[0]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Template,

        [Parameter(Mandatory)]
        [pscustomobject]$HostConfig
    )

    # provider is optioneel in de template: onder StrictMode eerst checken of de property bestaat
    $wanted = if ($Template.PSObject.Properties['provider']) { $Template.provider } else { $null }

    if ($wanted -and $wanted -ne $HostConfig.Provider) {
        throw "Template '$($Template.name)' vraagt provider '$wanted', maar host '$($HostConfig.Name)' gebruikt '$($HostConfig.Provider)'."
    }

    $HostConfig.Provider
}