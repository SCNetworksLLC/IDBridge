<#
.SYNOPSIS
Unit tests for the Skyward SMS students source plugin template (Invoke-PluginSkywardSMSStudents).

.DESCRIPTION
One student's bad data - no DisplayId (the PersonID), a blank name, a graduation year that
is not a year - skips just that student with a Warn naming them, and the rest are built,
rather than the whole run failing. When no student can be built at all the plugin still
throws. The template is dot-sourced as an edited copy (its placeholder API URL replaced, as
a district would); Write-Log, the vault and the Skyward reader are mocked.
#>

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' '..' 'TestHelper.psm1') -Force
    Import-IDBridgeForTest

    $templatePath = Join-Path $PSScriptRoot '..' '..' '..' 'src' 'IDBridge' 'Templates' 'Plugins' 'Invoke-PluginSkywardSMSStudents.ps1'
    $editedPath = Join-Path $TestDrive 'Invoke-PluginSkywardSMSStudents.ps1'
    (Get-Content -Path $templatePath -Raw).Replace('https://skyward.iscorp.com/APIyourdistrictSTU/v1', 'https://skyward.iscorp.com/APIsampleSTU/v1') | Set-Content -Path $editedPath -Encoding utf8
    . $editedPath

    # A student as Get-SourceDataSkywardSMS returns it (see the sample in the template).
    function New-TestSkywardStudent {
        param ([string]$DisplayId = '200001', [string]$NameId = '12345', [string]$FirstName = 'SAMPLE', [string]$LastName = 'STUDENT', [string]$GradeLevel = '10', [string]$GradYr = '2028')
        [PSCustomObject]@{
            NameId                  = $NameId
            FirstName               = $FirstName
            LastName                = $LastName
            GradYr                  = $GradYr
            GradeLevel              = $GradeLevel
            DisplayId               = $DisplayId
            FoodServiceKeyPadNumber = 1234
            Word                    = 'trainer'
            ApplicationGroups       = ''
            EmailGroups             = ''
            SchoolID                = '400'
            LastSeen                = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
        }
    }
}

Describe 'Invoke-PluginSkywardSMSStudents' {
    BeforeEach {
        Mock Write-Log {}
        Mock Get-IDBridgeSecret { ConvertTo-SecureString -String 'client-SECRET' -AsPlainText -Force }
    }

    It 'skips only the student with <Case>, with one Warn naming them' -ForEach @(
        @{ Case = 'a blank DisplayId'; Bad = @{ DisplayId = '' } }
        @{ Case = 'a blank first name'; Bad = @{ FirstName = '' } }
        @{ Case = 'a graduation year that is not a year'; Bad = @{ GradeLevel = 'GD'; GradYr = 'abcd' } }
    ) {
        $badStudent = @{ DisplayId = '200002'; NameId = '12346' }
        foreach ($key in $Bad.Keys) { $badStudent[$key] = $Bad[$key] }
        $students = @(
            New-TestSkywardStudent
            New-TestSkywardStudent @badStudent
        )
        Mock Get-SourceDataSkywardSMS { $students }

        $records = @(Invoke-PluginSkywardSMSStudents)

        $records.Count | Should -Be 1
        $records[0].PersonID | Should -Be '200001'
        Should -Invoke Write-Log -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warn' -and $Message -like '*Skipping*Skyward name ID: 12346*' }
        Should -Invoke Write-Log -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warn' }
    }

    It 'fails the run when no student could be built' {
        $students = @(
            New-TestSkywardStudent -DisplayId ''
            New-TestSkywardStudent -DisplayId '200002' -FirstName ''
        )
        Mock Get-SourceDataSkywardSMS { $students }

        { Invoke-PluginSkywardSMSStudents } | Should -Throw '*No student source record could be built - 2 students failed*'
    }
}
