<#
.SYNOPSIS
Unit tests for the Google license removal write (Remove-IDBridgeGoogleUserLicense).

.DESCRIPTION
Google gives the reason a removal was refused (which precondition a 412 failed) in the
response body, not in the exception message - the error line carries it. An error on one
assignment doesn't stop the rest. The Licensing API call and the headers are mocked.
#>

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' '..' 'TestHelper.psm1') -Force
    Import-IDBridgeForTest
}

Describe 'Remove-IDBridgeGoogleUserLicense' {
    It 'logs Google''s reason for a refused removal and goes on to the next license' {
        $assignments = @(
            [PSCustomObject]@{ productId = '101031'; skuId = '1010310008'; skuName = 'Google Workspace for Education Plus' }
            [PSCustomObject]@{ productId = '101037'; skuId = '1010370001'; skuName = 'Teaching and Learning Upgrade' }
        )

        InModuleScope IDBridge -Parameters @{ assignments = $assignments } {
            Mock Write-Log {}
            Mock Get-GoogleHeaders { @{ Authorization = 'Bearer x' } }
            Mock Invoke-RestMethod -ParameterFilter { $Uri -like '*/sku/1010310008/*' } {
                $record = [System.Management.Automation.ErrorRecord]::new(
                    [System.Exception]::new('Response status code does not indicate success: 412 (Precondition Failed).'),
                    'HttpResponseException', 'InvalidOperation', $null)
                $record.ErrorDetails = [System.Management.Automation.ErrorDetails]::new('{"error":{"code":412,"message":"Auto License un-assignment is not allowed.","errors":[{"message":"Auto License un-assignment is not allowed.","domain":"global","reason":"conditionNotMet"}]}}')
                throw $record
            }
            Mock Invoke-RestMethod { }

            Remove-IDBridgeGoogleUserLicense -UserEmail '10100723@example.org' -Assignments $assignments

            Should -Invoke Write-Log -Times 1 -Exactly -ParameterFilter { $Level -eq 'Error' -and $Message -like '*Error removing license Google Workspace for Education Plus (1010310008) from 10100723@example.org: *412 (Precondition Failed). Auto License un-assignment is not allowed.' }
            Should -Invoke Write-Log -Times 1 -Exactly -ParameterFilter { $Message -eq 'Google: Removed license Teaching and Learning Upgrade (1010370001) from 10100723@example.org' }
        }
    }
}
