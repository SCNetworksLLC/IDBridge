<#
.SYNOPSIS
Unit tests for the Google Sheet staff source plugin template (Invoke-PluginGSheetStaff).

.DESCRIPTION
One staff row's bad data - a termination date that is not a date, a blank name, no
building for the group helper - skips just that person with a Warn naming them, and the
rest are built, rather than the whole run failing. When no one can be built at all the
plugin still throws. The template is dot-sourced as an edited copy (its placeholder
spreadsheet ID replaced, as a district would); Write-Log and the sheet reader are mocked.
#>

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' '..' 'TestHelper.psm1') -Force
    Import-IDBridgeForTest

    $templatePath = Join-Path $PSScriptRoot '..' '..' '..' 'src' 'IDBridge' 'Templates' 'Plugins' 'Invoke-PluginGSheetStaff.ps1'
    $editedPath = Join-Path $TestDrive 'Invoke-PluginGSheetStaff.ps1'
    (Get-Content -Path $templatePath -Raw).Replace('SheetID        = "YOUR-SPREADSHEET-ID"', 'SheetID        = "sample-spreadsheet-id"') | Set-Content -Path $editedPath -Encoding utf8
    . $editedPath

    # A staff row as Get-SourceDataGSheet returns it (see the sample in the template).
    function New-TestStaffRow {
        param ([string]$PersonID = '100001', [string]$NameFirst = 'Jane', [string]$NameLast = 'Doe', [string]$Building = 'Sample Elementary', [string]$TerminationDate = '')
        [PSCustomObject]@{
            PersonID          = $PersonID
            NameFirst         = $NameFirst
            NameLast          = $NameLast
            Username          = "user$PersonID"
            Building          = $Building
            PersonType        = 'Teacher'
            JobTitle          = 'Teacher'
            TerminationDate   = $TerminationDate
            ApplicationGroups = ''
            EmailGroups       = ''
            Word              = 'trainer'
            Process           = 'TRUE'
        }
    }
}

Describe 'Invoke-PluginGSheetStaff' {
    BeforeEach {
        Mock Write-Log {}
    }

    It 'skips only the person with <Case>, with one Warn naming them' -ForEach @(
        @{ Case = 'a termination date that is not a date'; Bad = @{ TerminationDate = '6/31/2026' } }
        @{ Case = 'a blank last name'; Bad = @{ NameLast = '' } }
        @{ Case = 'no building'; Bad = @{ Building = '' } }
    ) {
        $rows = @(
            New-TestStaffRow
            New-TestStaffRow -PersonID '100002' @Bad
        )
        Mock Get-SourceDataGSheet { $rows }

        $records = @(Invoke-PluginGSheetStaff)

        $records.Count | Should -Be 1
        $records[0].PersonID | Should -Be '100001'
        Should -Invoke Write-Log -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warn' -and $Message -like '*Skipping PersonID: 100002*' }
        Should -Invoke Write-Log -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warn' }
    }

    It 'fails the run when no one could be built' {
        $rows = @(
            New-TestStaffRow -TerminationDate '6/31/2026'
            New-TestStaffRow -PersonID '100002' -NameFirst ''
        )
        Mock Get-SourceDataGSheet { $rows }

        { Invoke-PluginGSheetStaff } | Should -Throw '*No staff source record could be built - 2 staff failed*'
    }
}
