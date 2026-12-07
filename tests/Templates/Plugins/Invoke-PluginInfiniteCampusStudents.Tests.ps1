<#
.SYNOPSIS
Unit tests for the Infinite Campus students source plugin template (Invoke-PluginInfiniteCampusStudents).

.DESCRIPTION
One student's bad data - no student number (LocalID, the PersonID), a blank name, an end
date that is not a date - skips just that student with a Warn naming them, and the rest are
built, rather than the whole run failing. When no student can be built at all the plugin
still throws. The template is dot-sourced as an edited copy (its placeholder API URL
replaced, as a district would); Write-Log, the vault and the Infinite Campus reader are
mocked.
#>

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' '..' 'TestHelper.psm1') -Force
    Import-IDBridgeForTest

    $templatePath = Join-Path $PSScriptRoot '..' '..' '..' 'src' 'IDBridge' 'Templates' 'Plugins' 'Invoke-PluginInfiniteCampusStudents.ps1'
    $editedPath = Join-Path $TestDrive 'Invoke-PluginInfiniteCampusStudents.ps1'
    (Get-Content -Path $templatePath -Raw).Replace('https://yourdistrictwi.infinitecampus.org/campus/api/oneroster/v1p2/yourdistrict/ims/oneroster/rostering/v1p2', 'https://sampleschoolwi.infinitecampus.org/campus/api/oneroster/v1p2/sample/ims/oneroster/rostering/v1p2') | Set-Content -Path $editedPath -Encoding utf8
    . $editedPath

    # A student as Get-SourceDataInfiniteCampus returns it (see the sample in the template).
    function New-TestICStudent {
        param ($LocalID = '200001', [string]$InternalID = '10856', [string]$NameFirst = 'SAMPLE', [string]$NameLast = 'STUDENT', [string]$Grade = '06', [string]$RoleEndDate = '')
        [PSCustomObject]@{
            SourcedId         = [guid]::NewGuid().ToString().ToUpper()
            Status            = 'active'
            LocalID           = $LocalID
            InternalID        = $InternalID
            ActiveUserAccount = 'true'
            NameFirst         = $NameFirst
            NameLast          = $NameLast
            RoleEndDate       = $RoleEndDate
            Grade             = $Grade
            SchoolIdentifier  = '0110'
            LastSeen          = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
        }
    }
}

Describe 'Invoke-PluginInfiniteCampusStudents' {
    BeforeEach {
        Mock Write-Log {}
        Mock Get-IDBridgeSecret { ConvertTo-SecureString -String 'client-SECRET' -AsPlainText -Force }
    }

    It 'skips only the student with <Case>, with one Warn naming them' -ForEach @(
        @{ Case = 'a blank student number'; Bad = @{ LocalID = '' } }
        @{ Case = 'no student number'; Bad = @{ LocalID = $null } }
        @{ Case = 'a blank first name'; Bad = @{ NameFirst = '' } }
        @{ Case = 'a blank last name'; Bad = @{ NameLast = '' } }
        @{ Case = 'an end date that is not a date'; Bad = @{ RoleEndDate = 'not-a-date' } }
    ) {
        $badStudent = @{ LocalID = '200002'; InternalID = '10857' }
        foreach ($key in $Bad.Keys) { $badStudent[$key] = $Bad[$key] }
        $students = @(
            New-TestICStudent
            New-TestICStudent @badStudent
        )
        Mock Get-SourceDataInfiniteCampus { $students }

        $records = @(Invoke-PluginInfiniteCampusStudents)

        $records.Count | Should -Be 1
        $records[0].PersonID | Should -Be '200001'
        Should -Invoke Write-Log -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warn' -and $Message -like '*Skipping*Infinite Campus person ID: 10857*' }
        Should -Invoke Write-Log -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warn' }
    }

    It 'still skips a grade it has no settings for, without a Warn' {
        $students = @(
            New-TestICStudent
            New-TestICStudent -LocalID '200002' -InternalID '10857' -Grade 'XX'
        )
        Mock Get-SourceDataInfiniteCampus { $students }

        $records = @(Invoke-PluginInfiniteCampusStudents)

        $records.Count | Should -Be 1
        $records[0].PersonID | Should -Be '200001'
        Should -Invoke Write-Log -Times 0 -Exactly -ParameterFilter { $Level -eq 'Warn' }
    }

    It 'fails the run when no student could be built' {
        $students = @(
            New-TestICStudent -LocalID ''
            New-TestICStudent -LocalID '200002' -NameFirst ''
        )
        Mock Get-SourceDataInfiniteCampus { $students }

        { Invoke-PluginInfiniteCampusStudents } | Should -Throw '*No student source record could be built - 2 students failed*'
    }
}
