BeforeAll {
    . "$PSScriptRoot/../Private/Invoke-LFProvider.ps1"
    . "$PSScriptRoot/../Private/New-LFPassword.ps1"
    . "$PSScriptRoot/../Private/Invoke-LFStudentDeployment.ps1"
    . "$PSScriptRoot/../Private/Invoke-LFParallelDeployment.ps1"

    $provider = [pscustomobject]@{ name = 'Fake'; commands = [pscustomobject]@{ New = 'New-FakeLab' } }
    $params = @{
        HostConfig = [pscustomobject]@{ Name = 'H'; ComputerName = 'H' }
        SessionId  = 'S1'
        Student    = [pscustomobject]@{ StudentId = 'student01' }
        Template   = [pscustomobject]@{ name = 't' }
        Ports      = [int[]]@(40000)
        Password   = [securestring]::new()
    }
}

Describe 'Invoke-LFStudentDeployment' {
    It 'geeft OK terug als de provider slaagt' {
        Mock Invoke-LFProvider { [pscustomobject]@{ Status = 'OK'; Reason = '' } }
        $r = Invoke-LFStudentDeployment -Provider $provider -Parameters $params
        $r.StudentId | Should -Be 'student01'
        $r.Status | Should -Be 'OK'
        $r.Lab | Should -Not -BeNullOrEmpty
    }

    It 'geeft Warning met reden door' {
        Mock Invoke-LFProvider { [pscustomobject]@{ Status = 'Warning'; Reason = 'alpine: SSH niet bereikbaar' } }
        $r = Invoke-LFStudentDeployment -Provider $provider -Parameters $params
        $r.Status | Should -Be 'Warning'
        $r.Reason | Should -Be 'alpine: SSH niet bereikbaar'
    }

    It 'vangt een fout op en geeft Error met reden (geen exception)' {
        Mock Invoke-LFProvider { throw "Switch 'LF-S1-student01-net' bestaat al." }
        $r = Invoke-LFStudentDeployment -Provider $provider -Parameters $params
        $r.Status | Should -Be 'Error'
        $r.Reason | Should -BeLike '*bestaat al*'
        $r.Lab | Should -BeNullOrEmpty
    }

    It 'roept de New-operatie van de provider aan' {
        Mock Invoke-LFProvider { [pscustomobject]@{ Status = 'OK' } }
        $null = Invoke-LFStudentDeployment -Provider $provider -Parameters $params
        Should -Invoke Invoke-LFProvider -Times 1 -Exactly -ParameterFilter { $Operation -eq 'New' }
    }
}

Describe 'Invoke-LFParallelDeployment' {
    BeforeAll {
        $students = @(
            [pscustomobject]@{ StudentId = 'student01' }
            [pscustomobject]@{ StudentId = 'student02' }
        )
    }

    It 'gooit een fout als een student geen poorten heeft' {
        $ports = @([pscustomobject]@{ StudentId = 'student01'; Ports = [int[]]@(40000) })
        { Invoke-LFParallelDeployment -HostConfig $params.HostConfig -Provider $provider -SessionId 'S1' -Template $params.Template -Students $students -PortAssignments $ports -WhatIf } |
            Should -Throw '*student02*'
    }

    It 'doet niets met -WhatIf' {
        $ports = @(
            [pscustomobject]@{ StudentId = 'student01'; Ports = [int[]]@(40000) }
            [pscustomobject]@{ StudentId = 'student02'; Ports = [int[]]@(40001) }
        )
        $r = Invoke-LFParallelDeployment -HostConfig $params.HostConfig -Provider $provider -SessionId 'S1' -Template $params.Template -Students $students -PortAssignments $ports -WhatIf
        $r | Should -BeNullOrEmpty
    }
}