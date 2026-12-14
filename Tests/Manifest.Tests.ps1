BeforeAll {
    . "$PSScriptRoot/../Private/Invoke-LFHostCommand.ps1"
    . "$PSScriptRoot/../Private/Set-LFStudentManifest.ps1"
    . "$PSScriptRoot/../Private/Set-LFSessionManifest.ps1"
    . "$PSScriptRoot/../Private/Get-LFSessionManifest.ps1"
}

Describe 'Manifest (echte bestanden in TestDrive)' {
    BeforeAll {
        $hostConfig = [pscustomobject]@{ Name = 'Local'; ComputerName = 'localhost'; SessionRoot = "$TestDrive" }
        $readStudent = { param($session, $student)
            Get-Content (Join-Path $TestDrive "$session/_manifest/$student.json") -Raw | ConvertFrom-Json
        }
    }

    It 'maakt een nieuw studentmanifest met geplande resources' {
        Set-LFStudentManifest -HostConfig $hostConfig -SessionId M1 -StudentId student01 -Status Deploying -RequireNew `
            -Resources @([pscustomobject]@{ Type = 'VM'; Name = 'LF-M1-student01-a'; Status = 'Planned' })
        $m = & $readStudent 'M1' 'student01'
        $m.Status | Should -Be 'Deploying'
        @($m.Resources).Count | Should -Be 1
        $m.Resources[0].Status | Should -Be 'Planned'
    }

    It 'werkt een resource bij en behoudt de andere' {
        Set-LFStudentManifest -HostConfig $hostConfig -SessionId M2 -StudentId student01 -Status Deploying -RequireNew -Resources @(
            [pscustomobject]@{ Type = 'VM'; Name = 'vm-a'; Status = 'Planned' }
            [pscustomobject]@{ Type = 'VM'; Name = 'vm-b'; Status = 'Planned' }
        )
        Set-LFStudentManifest -HostConfig $hostConfig -SessionId M2 -StudentId student01 `
            -Resources @([pscustomobject]@{ Type = 'VM'; Name = 'vm-a'; Status = 'Created'; Id = 'abc' })
        $m = & $readStudent 'M2' 'student01'
        ($m.Resources | Where-Object Name -eq 'vm-a').Status | Should -Be 'Created'
        ($m.Resources | Where-Object Name -eq 'vm-a').Id | Should -Be 'abc'
        ($m.Resources | Where-Object Name -eq 'vm-b').Status | Should -Be 'Planned'
        $m.Status | Should -Be 'Deploying'
    }

    It 'weigert -RequireNew als de student al een actief labo heeft' {
        Set-LFStudentManifest -HostConfig $hostConfig -SessionId M3 -StudentId student01 -Status Deploying -RequireNew
        { Set-LFStudentManifest -HostConfig $hostConfig -SessionId M3 -StudentId student01 -Status Deploying -RequireNew } |
            Should -Throw '*heeft al een labo*'
    }

    It 'laat -RequireNew toe na RolledBack en begint een nieuw manifest' {
        Set-LFStudentManifest -HostConfig $hostConfig -SessionId M4 -StudentId student01 -Status Deploying -RequireNew `
            -Resources @([pscustomobject]@{ Type = 'VM'; Name = 'oud'; Status = 'Planned' })
        Set-LFStudentManifest -HostConfig $hostConfig -SessionId M4 -StudentId student01 -Status RolledBack
        Set-LFStudentManifest -HostConfig $hostConfig -SessionId M4 -StudentId student01 -Status Deploying -RequireNew `
            -Resources @([pscustomobject]@{ Type = 'VM'; Name = 'nieuw'; Status = 'Planned' })
        $m = & $readStudent 'M4' 'student01'
        @($m.Resources).Count | Should -Be 1
        $m.Resources[0].Name | Should -Be 'nieuw'
    }

    It 'weigert een ongeldige resourcestatus' {
        { Set-LFStudentManifest -HostConfig $hostConfig -SessionId M5 -StudentId student01 `
                -Resources @([pscustomobject]@{ Type = 'VM'; Name = 'x'; Status = 'Bezig' }) } |
            Should -Throw '*Ongeldige resourcestatus*'
    }

    It 'Set-LFSessionManifest behoudt CreatedAt, template en studenten bij een update' {
        Set-LFSessionManifest -HostConfig $hostConfig -SessionId M6 -Status Deploying -Template 'alpine-test' -Provider 'HyperV' -Students 'student01', 'student02'
        $first = Get-Content (Join-Path $TestDrive 'M6/session.json') -Raw | ConvertFrom-Json
        Set-LFSessionManifest -HostConfig $hostConfig -SessionId M6 -Status Deployed
        $s = Get-Content (Join-Path $TestDrive 'M6/session.json') -Raw | ConvertFrom-Json
        $s.Status | Should -Be 'Deployed'
        $s.Template | Should -Be 'alpine-test'
        @($s.Students).Count | Should -Be 2
        $s.CreatedAt | Should -Be $first.CreatedAt
    }

    It 'Get-LFSessionManifest leest sessie en studenten' {
        Set-LFSessionManifest -HostConfig $hostConfig -SessionId M7 -Status Deploying -Template 't' -Provider 'HyperV' -Students 'student01'
        Set-LFStudentManifest -HostConfig $hostConfig -SessionId M7 -StudentId student01 -Status Deployed -RequireNew
        $r = Get-LFSessionManifest -HostConfig $hostConfig -SessionId M7
        $r.Session.SessionId | Should -Be 'M7'
        @($r.Students).Count | Should -Be 1
        $r.Students[0].Status | Should -Be 'Deployed'
    }

    It 'Get-LFSessionManifest geeft $null voor een onbekende sessie' {
        Get-LFSessionManifest -HostConfig $hostConfig -SessionId BESTAATNIET | Should -BeNullOrEmpty
    }
}