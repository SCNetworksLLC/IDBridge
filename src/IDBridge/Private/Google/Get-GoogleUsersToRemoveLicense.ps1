<#
.SYNOPSIS
Select archived Google users that still hold paid licenses.

.DESCRIPTION
Returns each source record that is inactive or no longer Google-provisioned (IDBActive = $false OR
ProvisionGoogle = $false) whose Google account is already archived and still holds paid license
assignments (GoogleCurrentLicenses, from the Google.licenseProductIds products). Each is logged
with the licenses the apply phase will remove, so ReadOnly runs show them.

Licenses are removed on a run after the deactivation, not in the deactivate run itself: Google
refuses (412) a removal while the account is still in an org unit that auto-assigns the license,
and at a site a removal sent right after the archive + move to trash came back 412, while the same
removal on the settled account succeeded. An account whose removal fails is selected again on the
next run, so it is retried until it succeeds. Accounts suspended before archiving existed stay
grandfathered - only archived accounts are selected.

.PARAMETER UserList
The enriched source records.

.OUTPUTS
[object[]] the source records whose paid Google licenses should be removed.

.EXAMPLE
$toRemoveLicense = Get-GoogleUsersToRemoveLicense -UserList $sourceData

.NOTES
   Created by: Sam Cattanach
   Modified: 2026-12-07
#>
function Get-GoogleUsersToRemoveLicense {
    param (
        [Parameter(Mandatory = $true)]
        $UserList
    )

    $itemList = @()

    foreach ($item in $UserList | Where-Object {(($_.IDBActive -eq $false) -or ($_.ProvisionGoogle -eq $false)) -and $_.GoogleObject.archived -eq $true -and $_.GoogleCurrentLicenses}) {
        $skuNames = ($item.GoogleCurrentLicenses | ForEach-Object { if ($_.skuName) { $_.skuName } else { $_.skuId } }) -join ', '
        Write-Log -Message "Google: Proposed: Remove licenses from deactivated user $($item.PersonID): $skuNames"

        $itemList += $item
    }

    return $itemList
}
