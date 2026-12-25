BeforeAll {
    Import-Module "$PSScriptRoot/../LabForge.psd1" -Force
}

Describe 'ConvertTo-LFErrorMessage' {
    It 'maakt van een fout met meerdere regels één regel' {
        $err = [System.Management.Automation.ErrorRecord]::new(
            [System.Exception]::new("Eerste regel`r`nTweede regel"), 'X', 'NotSpecified', $null)
        ConvertTo-LFErrorMessage -InputObject $err | Should -Be 'Eerste regel Tweede regel'
    }

    It 'geeft uitleg bij een onbereikbare host' {
        $msg = 'Connecting to remote server LF-HV01 failed with the following error message : WinRM cannot complete the operation.'
        ConvertTo-LFErrorMessage -InputObject $msg | Should -BeLike '*LF-HV01 niet bereikbaar*'
    }

    It 'geeft uitleg bij geweigerde toegang op de host' {
        $msg = 'Connecting to remote server LF-HV01 failed with the following error message : Access is denied.'
        ConvertTo-LFErrorMessage -InputObject $msg | Should -BeLike '*Geen toegang tot host LF-HV01*'
    }

    It 'laat de melding van de pre-checks volledig staan' {
        $msg = "Pre-checks op LF-HV01 mislukt:`n - Images: ontbreekt`n - Geheugen: te weinig"
        ConvertTo-LFErrorMessage -InputObject $msg | Should -Be 'Pre-checks op LF-HV01 mislukt: - Images: ontbreekt - Geheugen: te weinig'
    }

    It 'kort lange tekst in' {
        $result = ConvertTo-LFErrorMessage -InputObject ('x' * 500) -MaxLength 100
        $result.Length | Should -Be 100
        $result | Should -BeLike '*...'
    }

    It 'geeft een standaardtekst bij een lege fout' {
        ConvertTo-LFErrorMessage -InputObject $null | Should -Be 'Onbekende fout.'
    }
}

Describe 'Voortgang (-ProgressState)' {
    It 'Start-LFLabSession heeft een optionele parameter ProgressState' {
        $p = (Get-Command Start-LFLabSession).Parameters['ProgressState']
        $p | Should -Not -BeNullOrEmpty
        $p.ParameterType | Should -Be ([hashtable])
    }

    It 'Invoke-LFParallelDeployment heeft een parameter ProgressState' {
        InModuleScope LabForge {
            (Get-Command Invoke-LFParallelDeployment).Parameters.ContainsKey('ProgressState') | Should -BeTrue
        }
    }
}