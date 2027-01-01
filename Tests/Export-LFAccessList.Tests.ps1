BeforeAll {
    Import-Module "$PSScriptRoot/../LabForge.psd1" -Force

    $toSecure = { param($Text)
        $s = [securestring]::new()
        foreach ($c in $Text.ToCharArray()) { $s.AppendChar($c) }
        $s
    }

    $session = [pscustomobject]@{
        SessionId = 'S1'; HostName = 'LF-HV01'; Template = 'ethical-hacking'; Status = 'PartiallyDeployed'
        Students  = @(
            [pscustomobject]@{
                StudentId = 'student01'; DisplayName = 'Jan <b>Peeters</b>'; Status = 'OK'; Reason = ''
                Password  = (& $toSecure 'Ab12!xyzXYZ34')
                Lab       = [pscustomobject]@{ PortMappings = @(
                        [pscustomobject]@{ ExternalPort = 40000; Machine = 'kali'; InternalIPAddress = '172.30.1.10'; InternalPort = 22;   Protocol = 'TCP' }
                        [pscustomobject]@{ ExternalPort = 40001; Machine = 'kali'; InternalIPAddress = '172.30.1.10'; InternalPort = 3389; Protocol = 'TCP' }
                    ) }
            }
            [pscustomobject]@{
                StudentId = 'student02'; DisplayName = 'Els'; Status = 'Error'; Reason = 'Switch bestaat al'
                Password  = (& $toSecure 'geheim'); Lab = $null
            }
        )
    }
}

Describe 'Export-LFAccessList' {
    BeforeEach {
        Mock Get-LFConfig -ModuleName LabForge {
            [pscustomobject]@{ Hosts = @([pscustomobject]@{ Name = 'LF-HV01'; ComputerName = 'lf-hv01.lab' }) }
        }
        Mock Get-LFTemplate -ModuleName LabForge {
            [pscustomobject]@{ machines = @([pscustomobject]@{
                        name  = 'kali'
                        ports = @(
                            [pscustomobject]@{ name = 'ssh'; internalPort = 22 }
                            [pscustomobject]@{ name = 'rdp'; internalPort = 3389 }
                        )
                    }) }
        }
        Mock Write-LFLog -ModuleName LabForge { }
    }

    It 'maakt een CSV en een HTML' {
        $out = Join-Path $TestDrive 't1'
        $r = Export-LFAccessList -Session $session -OutputPath $out
        Test-Path $r.CsvPath | Should -BeTrue
        Test-Path $r.HtmlPath | Should -BeTrue
        $r.Students | Should -Be 1
    }

    It 'zet één rij per poort met dienst, adres, login, wachtwoord en commando' {
        $out = Join-Path $TestDrive 't2'
        $r = Export-LFAccessList -Session $session -OutputPath $out
        $rows = @(Import-Csv -Path $r.CsvPath -Delimiter ';' | Where-Object StudentId -eq 'student01')
        $rows.Count | Should -Be 2
        $rows[0].Service | Should -Be 'ssh'
        $rows[0].Address | Should -Be 'lf-hv01.lab'
        $rows[0].Port | Should -Be '40000'
        $rows[0].Password | Should -Be 'Ab12!xyzXYZ34'
        $rows[0].Command | Should -Be 'ssh -p 40000 root@lf-hv01.lab'
        $rows[1].Command | Should -Be 'mstsc /v:lf-hv01.lab:40001'
    }

        It 'gebruikt de loginUser van de machine uit de template' {
        Mock Get-LFTemplate -ModuleName LabForge {
            [pscustomobject]@{ machines = @([pscustomobject]@{
                        name      = 'kali'
                        loginUser = 'kali'
                        ports     = @([pscustomobject]@{ name = 'ssh'; internalPort = 22 })
                    }) }
        }
        $out = Join-Path $TestDrive 't-login'
        $r = Export-LFAccessList -Session $session -OutputPath $out
        $rows = @(Import-Csv -Path $r.CsvPath -Delimiter ';' | Where-Object StudentId -eq 'student01')
        $rows[0].Login | Should -Be 'kali'
        $rows[0].Command | Should -Be 'ssh -p 40000 kali@lf-hv01.lab'
        Get-Content -Path $r.HtmlPath -Raw | Should -Match '<td><code>kali</code></td>'
    }

    It 'laat -UserName de loginUser uit de template overschrijven' {
        Mock Get-LFTemplate -ModuleName LabForge {
            [pscustomobject]@{ machines = @([pscustomobject]@{
                        name      = 'kali'
                        loginUser = 'kali'
                        ports     = @([pscustomobject]@{ name = 'ssh'; internalPort = 22 })
                    }) }
        }
        $out = Join-Path $TestDrive 't-username'
        $r = Export-LFAccessList -Session $session -OutputPath $out -UserName 'student'
        $rows = @(Import-Csv -Path $r.CsvPath -Delimiter ';' | Where-Object StudentId -eq 'student01')
        $rows.Login | Should -Not -Contain 'kali'
        $rows[0].Command | Should -Be 'ssh -p 40000 student@lf-hv01.lab'
    }

    It 'zet een student met Error in de CSV zonder wachtwoord, en niet op een fiche' {
        $out = Join-Path $TestDrive 't3'
        $r = Export-LFAccessList -Session $session -OutputPath $out
        $row = Import-Csv -Path $r.CsvPath -Delimiter ';' | Where-Object StudentId -eq 'student02'
        $row.Status | Should -Be 'Error'
        $row.Password | Should -BeNullOrEmpty
        $html = Get-Content $r.HtmlPath -Raw
        $html | Should -Not -Match '<h2>Els</h2>'
        $html | Should -Match 'Niet uitgerold'
    }

    It 'escapet HTML in namen' {
        $out = Join-Path $TestDrive 't4'
        $r = Export-LFAccessList -Session $session -OutputPath $out
        $html = Get-Content $r.HtmlPath -Raw
        $html | Should -Match 'Jan &lt;b&gt;Peeters&lt;/b&gt;'
        $html | Should -Not -Match '<b>Peeters</b>'
    }

    It 'gebruikt -Address in plaats van de config' {
        $out = Join-Path $TestDrive 't5'
        $r = Export-LFAccessList -Session $session -OutputPath $out -Address 'lab.school.be'
        (Import-Csv -Path $r.CsvPath -Delimiter ';')[0].Address | Should -Be 'lab.school.be'
    }

    It 'weigert te overschrijven zonder -Force' {
        $out = Join-Path $TestDrive 't6'
        $null = Export-LFAccessList -Session $session -OutputPath $out
        { Export-LFAccessList -Session $session -OutputPath $out } | Should -Throw '*-Force*'
        { Export-LFAccessList -Session $session -OutputPath $out -Force } | Should -Not -Throw
    }

    It 'weigert een object dat geen sessie is' {
        { Export-LFAccessList -Session ([pscustomobject]@{ Naam = 'x' }) -OutputPath $TestDrive } | Should -Throw '*SessionId*'
    }
}