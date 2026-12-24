@{
    RootModule           = 'LabForge.psm1'
    ModuleVersion        = '0.1.0'
    GUID                 = 'c59b76df-9d9c-450d-b2cd-7c00e34f6b49'
    Author               = 'Bram Navez'
    Description          = 'LabForge - identieke labomgevingen per student deployen, controleren en opruimen (Hyper-V).'
    PowerShellVersion    = '7.2'
    CompatiblePSEditions = @('Core')

    # Wordt automatisch aangevuld door LabForge.psm1 (Export-ModuleMember),
    # maar hier expliciet houden voor snelle discovery.
    FunctionsToExport    = @('Get-LFVersion', 'Get-LFTemplate', 'Test-LFTemplate', 'Import-LFClassList', 'Set-LFHostCredential', 'Test-LFHost', 'Start-LFLabSession', 'Export-LFAccessList','Get-LFLabSession','Remove-LFLabSession', 'Start-LFGui')
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()

    PrivateData          = @{
        PSData = @{
            Tags       = @('HyperV', 'Lab', 'Education', 'Automation')
            ProjectUri = ''
        }
    }
}
