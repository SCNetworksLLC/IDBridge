<#
.SYNOPSIS
Unit tests for the Google paid-license removal selection (Get-GoogleUsersToRemoveLicense).

.DESCRIPTION
Licenses are removed on a run after the deactivation, once the account is archived and
settled in the trash OU: Google refuses a removal while the account is still in an org unit
that auto-assigns the license, and refused one sent right after the archive. So only an
account that is already archived, whose source record is inactive or no longer
Google-provisioned, and that still holds a paid license is selected.
#>

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' '..' 'TestHelper.psm1') -Force
    Import-IDBridgeForTest

    $script:licenses = @(
        [PSCustomObject]@{ productId = '101031'; skuName = 'Education Plus'; skuId = '1010310008' }
        [PSCustomObject]@{ productId = '101037'; skuId = '1010370001' }   # no name known - the id is logged instead
    )
}

Describe 'Get-GoogleUsersToRemoveLicense' {
    It 'selects an archived <Case> user that still holds paid licenses, logging them by name' -ForEach @(
        @{ Case = 'inactive'; Fields = @{ IDBActive = $false } }
        @{ Case = 'no longer Google-provisioned'; Fields = @{ ProvisionGoogle = $false } }
    ) {
        $records = @(New-TestSourceRecord @Fields -GoogleCurrentUserSuspendedStatus $true -GoogleObject (New-TestGoogleUser -archived $true) -GoogleCurrentLicenses $licenses)

        InModuleScope IDBridge -Parameters @{ records = $records } {
            Mock Write-Log {}
            $result = @(Get-GoogleUsersToRemoveLicense -UserList $records)

            $result.Count | Should -Be 1
            $result[0].PersonID | Should -Be '10001'
            Should -Invoke Write-Log -Times 1 -Exactly -ParameterFilter { $Message -like '*Proposed: Remove licenses from deactivated user 10001: Education Plus, 1010370001*' }
        }
    }

    It 'skips <Case>' -ForEach @(
        @{ Case = 'an account not archived yet (its deactivate run)'; Fields = @{ IDBActive = $false; GoogleCurrentUserSuspendedStatus = $false }; Archived = $false; Suspended = $false }
        @{ Case = 'an active user suspended by ForceDisable'; Fields = @{ IDBActive = $true; GoogleCurrentUserSuspendedStatus = $true }; Archived = $false; Suspended = $true }
        @{ Case = 'an account suspended before archiving existed (grandfathered)'; Fields = @{ IDBActive = $false; GoogleCurrentUserSuspendedStatus = $true }; Archived = $false; Suspended = $true }
    ) {
        $records = @(New-TestSourceRecord @Fields -GoogleObject (New-TestGoogleUser -archived $Archived -suspended $Suspended) -GoogleCurrentLicenses $licenses)

        InModuleScope IDBridge -Parameters @{ records = $records } {
            Mock Write-Log {}
            @(Get-GoogleUsersToRemoveLicense -UserList $records).Count | Should -Be 0
            Should -Invoke Write-Log -Times 0
        }
    }

    It 'skips an archived inactive user with no paid license left' {
        $records = @(New-TestSourceRecord -IDBActive $false -GoogleCurrentUserSuspendedStatus $true -GoogleObject (New-TestGoogleUser -archived $true) -GoogleCurrentLicenses @())

        InModuleScope IDBridge -Parameters @{ records = $records } {
            Mock Write-Log {}
            @(Get-GoogleUsersToRemoveLicense -UserList $records).Count | Should -Be 0
        }
    }
}
