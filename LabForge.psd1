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
        FunctionsToExport = @(
        'ConvertTo-LFErrorMessage'
        'Export-LFAccessList'
        'Get-LFLabSession'
        'Get-LFTemplate'
        'Get-LFVersion'
        'Import-LFClassList'
        'Remove-LFLabSession'
        'Set-LFHostCredential'
        'Start-LFGui'
        'Start-LFLabSession'
        'Test-LFHost'
        'Test-LFTemplate'
    )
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
