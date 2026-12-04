function Invoke-LFStudentDeployment {
    <#
    .SYNOPSIS
        Rolt het labo van één student uit via de provider en geeft altijd een resultaat terug.
    .DESCRIPTION
        Vangt elke fout op, zodat een fout bij één student de uitrol van de anderen niet stopt.
        Resultaat: StudentId, Status (OK / Warning / Error), Reason, Lab, DurationSeconds.
    .PARAMETER Provider
        Provider-object (uit Get-LFProvider).
    .PARAMETER Parameters
        Parameters voor de New-operatie van de provider (HostConfig, SessionId, Student, ...).
    .EXAMPLE
        Invoke-LFStudentDeployment -Provider $provider -Parameters $params
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Provider,
        [Parameter(Mandatory)][hashtable]$Parameters
    )

    $studentId = $Parameters.Student.StudentId
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    try {
        $lab = Invoke-LFProvider -Provider $Provider -Operation New -Parameters $Parameters
        $reason = if ($lab.PSObject.Properties['Reason']) { $lab.Reason } else { $null }
        [pscustomobject]@{
            StudentId       = $studentId
            Status          = $lab.Status
            Reason          = $reason
            Lab             = $lab
            DurationSeconds = [math]::Round($stopwatch.Elapsed.TotalSeconds, 1)
        }
    }
    catch {
        [pscustomobject]@{
            StudentId       = $studentId
            Status          = 'Error'
            Reason          = $_.Exception.Message
            Lab             = $null
            DurationSeconds = [math]::Round($stopwatch.Elapsed.TotalSeconds, 1)
        }
    }
}