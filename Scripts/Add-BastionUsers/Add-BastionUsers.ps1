#Requires -Version 7.6
#Requires -Modules Az.Accounts, Az.Resources, Az.ResourceGraph

<#
.SYNOPSIS
    Grants an Entra principal Reader access to VMs, their NICs, and a fixed Bastion.

.DESCRIPTION
    Azure Automation PowerShell 7.6 runbook using the Automation account's
    system-assigned managed identity. The two mandatory parameters are collected
    when starting the runbook; there are no interactive prompts inside the job.

    Resolves VM names case-insensitively through Azure Resource Graph across all
    subscriptions visible to the identity in its tenant. Missing or ambiguous
    names stop the job before any assignments are created. Every attached NIC is
    included, and existing direct Reader assignments at each scope are skipped.

    Replace $BastionResourceId below before publishing. Configure a PowerShell 7.6
    runtime environment with Az.Accounts, Az.Resources, and Az.ResourceGraph.
    Enable the Automation account's system-assigned managed identity and grant it
    resource read access for discovery plus roleAssignments/read and
    roleAssignments/write at every target scope (for example, Reader and Role
    Based Access Control Administrator, subject to any assignment conditions).
    Az.Resources may also require directory read permissions to resolve principals.

    This grants only Reader, not VM login roles, OS credentials, or network
    connectivity. Resource Graph is eventually consistent. Names must be unique
    among visible VMs. Assignment failures terminate the job; assignments already
    created are not rolled back. Rerunning skips existing direct assignments.

.PARAMETER EntraObjectID
    Object ID of the Entra user, group, or service principal receiving Reader.
    Supply the directory object ID, not an application's client ID.

.PARAMETER VMs
    Comma-separated VM resource names, not resource IDs or computer host names.
    For example, enter vm01,vm02 in the Azure portal. Spaces around names are ignored.

.EXAMPLE
    .\Add-BastionUsers.ps1 -EntraObjectID '11111111-1111-1111-1111-111111111111' -VMs 'vm01,vm02'

    Runs on a managed-identity-enabled host.

.EXAMPLE
    $parameters = @{
        EntraObjectID = '11111111-1111-1111-1111-111111111111'
        VMs = 'vm01,vm02'
    }
    Start-AzAutomationRunbook -ResourceGroupName 'rg-automation' -AutomationAccountName 'aa-operations' -Name 'Add-BastionUsers' -Parameters $parameters
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateScript({
        if ([guid]::Parse($_) -eq [guid]::Empty) {
            throw 'EntraObjectID must not be the empty GUID.'
        }
        $true
    })]
    [string]$EntraObjectID,

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$VMs
)

$ErrorActionPreference = 'Stop'

$vmNames = $VMs.Split(',').Trim()
if ($vmNames -contains '') {
    throw 'VMs must be a comma-separated list of VM names with no blank entries.'
}

$BastionResourceId = '/subscriptions/28e6bdc6-4bf1-4baa-b675-1c7f2d181c37/resourceGroups/TBIHubRG/providers/Microsoft.Network/bastionHosts/hub-eastus-bastion'
$readerRoleDefinitionId = 'acdd72a7-3385-48ef-bd42-f606fba81ae7'

if ($BastionResourceId -notmatch '^/subscriptions/([0-9a-fA-F-]{36})/resourceGroups/[^/<>]+/providers/Microsoft\.Network/bastionHosts/[^/<>]+$') {
    throw 'Set $BastionResourceId to the full resource ID of your Azure Bastion before running this runbook.'
}
$bastionSubscriptionId = $Matches[1]

Disable-AzContextAutosave -Scope Process | Out-Null
$azureContext = (Connect-AzAccount -Identity -Subscription $bastionSubscriptionId -Scope Process).Context
if (-not $azureContext) {
    throw 'Managed identity sign-in did not return an Azure context.'
}

Get-AzResource -ResourceId $BastionResourceId -DefaultProfile $azureContext | Out-Null
$scopes = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
[void]$scopes.Add($BastionResourceId)

foreach ($vmName in ($vmNames | Sort-Object -Unique)) {
    $escapedName = $vmName.Replace('\', '\\').Replace("'", "\'")
    $query = @"
Resources
| where type =~ 'microsoft.compute/virtualmachines'
| where name =~ '$escapedName'
| project id, name, networkInterfaces = properties.networkProfile.networkInterfaces
"@
    $matchingVMs = @(Search-AzGraph -Query $query -UseTenantScope -First 2 -DefaultProfile $azureContext)
    if ($matchingVMs.Count -eq 0) {
        throw "VM '$vmName' was not found in Resource Graph. Check the name, managed identity read access, and indexing delay."
    }
    if ($matchingVMs.Count -gt 1) {
        throw "VM name '$vmName' is ambiguous. Use names unique across visible subscriptions. Matches: $($matchingVMs.id -join ', ')"
    }

    $vm = $matchingVMs[0]
    if ($vm.id -notmatch '^/subscriptions/[0-9a-fA-F-]{36}/resourceGroups/[^/]+/providers/Microsoft\.Compute/virtualMachines/[^/]+$') {
        throw "Resource Graph returned an invalid resource ID for VM '$vmName'."
    }
    [void]$scopes.Add($vm.id)

    if (-not $vm.networkInterfaces -or @($vm.networkInterfaces).Count -eq 0) {
        throw "Resource Graph returned no NICs for VM '$vmName'. No assignments have been created."
    }
    foreach ($nic in $vm.networkInterfaces) {
        if ($nic.id -notmatch '^/subscriptions/[0-9a-fA-F-]{36}/resourceGroups/[^/]+/providers/Microsoft\.Network/networkInterfaces/[^/]+$') {
            throw "Resource Graph returned an invalid NIC resource ID for VM '$vmName'."
        }
        [void]$scopes.Add($nic.id)
    }
}

foreach ($subscriptionScopes in ($scopes | Group-Object { ($_ -split '/')[2] })) {
    $context = Set-AzContext -SubscriptionId $subscriptionScopes.Name -TenantId $azureContext.Tenant.Id -Scope Process -DefaultProfile $azureContext

    foreach ($scope in $subscriptionScopes.Group) {
        $assignmentParameters = @{
            ObjectId         = $EntraObjectID
            RoleDefinitionId = $readerRoleDefinitionId
            Scope            = $scope
            DefaultProfile   = $context
        }
        $existing = @(
            Get-AzRoleAssignment @assignmentParameters |
                Where-Object { $_.Scope -eq $scope }
        )
        if ($existing.Count -gt 0) {
            $status = 'AlreadyAssigned'
        }
        else {
            New-AzRoleAssignment @assignmentParameters | Out-Null
            $status = 'Assigned'
        }

        [pscustomobject]@{
            EntraObjectID = $EntraObjectID
            Role         = 'Reader'
            Scope        = $scope
            Status       = $status
        }
    }
}