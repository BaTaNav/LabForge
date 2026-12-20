function Get-LFHyperVLab {
    <#
    .SYNOPSIS
        Provider-operatie Get: scant de host naar LabForge-resources (Notes-markering).
    .DESCRIPTION
        Geeft elke VM en vSwitch terug waarvan de Notes exact het formaat
        'LabForge;session=<id>;student=<id>' hebben, met sessie, student, status en IP.
        Resources zonder of met een andere markering worden genegeerd.
    .PARAMETER HostConfig
        Hostobject uit de config.
    .PARAMETER SessionId
        Id van de sessie, of '*' voor alle sessies.
    .PARAMETER Credential
        Credential voor de host.
    .EXAMPLE
        Get-LFHyperVLab -HostConfig $h -SessionId DEMO1 -Credential $cred
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][ValidatePattern('^([A-Za-z0-9-]+|\*)$')][string]$SessionId,
        [pscredential]$Credential
    )

    $plan = @{ SessionId = $SessionId }

    $resources = Invoke-LFHostCommand -HostConfig $HostConfig -Credential $Credential -ArgumentList $plan -ScriptBlock {
        param($Plan)
        $pattern = '^LabForge;session=([A-Za-z0-9-]+);student=([A-Za-z0-9-]+)$'

        foreach ($vm in Get-VM) {
            $m = [regex]::Match("$($vm.Notes)", $pattern)
            if (-not $m.Success) { continue }
            if ($Plan.SessionId -ne '*' -and $m.Groups[1].Value -ne $Plan.SessionId) { continue }

            $ip = @((Get-VMNetworkAdapter -VM $vm).IPAddresses | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' }) | Select-Object -First 1
            [pscustomobject]@{
                Type      = 'VM'
                Name      = $vm.Name
                Id        = $vm.VMId.ToString()
                SessionId = $m.Groups[1].Value
                StudentId = $m.Groups[2].Value
                State     = $vm.State.ToString()
                IPAddress = $ip
            }
        }

        foreach ($sw in Get-VMSwitch) {
            $m = [regex]::Match("$($sw.Notes)", $pattern)
            if (-not $m.Success) { continue }
            if ($Plan.SessionId -ne '*' -and $m.Groups[1].Value -ne $Plan.SessionId) { continue }

            [pscustomobject]@{
                Type      = 'VMSwitch'
                Name      = $sw.Name
                Id        = $sw.Id.ToString()
                SessionId = $m.Groups[1].Value
                StudentId = $m.Groups[2].Value
                State     = $null
                IPAddress = $null
            }
        }
    }

    @($resources | Select-Object Type, Name, Id, SessionId, StudentId, State, IPAddress)
}