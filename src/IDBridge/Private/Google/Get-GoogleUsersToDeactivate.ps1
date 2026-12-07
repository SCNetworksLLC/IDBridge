<#
.SYNOPSIS
Select linked Google users that should be deactivated.

.DESCRIPTION
Returns each source record that is inactive or no longer Google-provisioned (IDBActive = $false OR
ProvisionGoogle = $false) while its current Google account is not yet deactivated (neither archived
nor suspended — pre-archive suspends stay grandfathered). Each is logged for the subsequent
archive + move-to-trash step (the base Education Fundamentals license self-releases on archive;
paid licenses are removed on a later run, once the account is archived and settled in the trash
OU — see Get-GoogleUsersToRemoveLicense). Accounts that were matched by UPN+name (no personID
externalId on the Google account yet) are also flagged: the deactivate step will set the externalId
so the link persists — the update list only covers active users, so without this the same account
would be re-matched every run.

.PARAMETER UserList
The enriched source records.

.OUTPUTS
[object[]] the source records whose Google accounts should be archived.

.EXAMPLE
$toDeactivate = Get-GoogleUsersToDeactivate -UserList $sourceData

.NOTES
   Created by: Sam Cattanach
   Modified: 2026-12-07
#>
function Get-GoogleUsersToDeactivate {
    param (
        [Parameter(Mandatory = $true)]
        $UserList
    )

    $itemList = @()

    foreach ($item in $UserList | Where-Object {(($_.IDBActive -eq $false) -or ($_.ProvisionGoogle -eq $false)) -and $_.GoogleCurrentUserSuspendedStatus -eq $false}) {
        Write-Log -Message "Google: Proposed: Deactivate User: $($item.PersonID)"

        if ($item.personID -notin $item.GoogleObject.externalIds.value) {
            Write-Log -Message "Google: Proposed: Deactivation will also set EmployeeID $($item.PersonID) on the Google account (matched by name, externalId not set yet)"
        }

        $itemList += $item
    }

    return $itemList
}