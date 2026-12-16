# Add Bastion Users

`Add-BastionUsers.ps1` is an Azure Automation PowerShell 7.6 runbook that grants an Entra user, group, or service principal the Azure **Reader** role on one or more virtual machines, all their attached network interfaces, and the configured Azure Bastion resource.

## What it does

1. Signs in with the Automation account's system-assigned managed identity.
2. Finds each VM by name using Azure Resource Graph across subscriptions visible to that identity.
3. Checks that each requested VM name resolves to exactly one VM and that each VM has valid NIC resource IDs. Discovery validation completes before any role assignments are created.
4. Assigns Reader at the VM, each NIC, and the Bastion resource scopes. Existing direct Reader assignments at those scopes are skipped.
5. Outputs one result per scope with status `Assigned` or `AlreadyAssigned`.

VM names are matched case-insensitively and must be unique across the subscriptions visible to the managed identity. Resource Graph is eventually consistent, so recently created or changed resources might not yet be returned. A failure while creating assignments stops the runbook but does not roll back assignments already created.

Reader provides read access to the Azure resources; it does not grant VM sign-in permissions, operating-system credentials, or network connectivity.

## Configure the runbook

1. In `Add-BastionUsers.ps1`, set `$BastionResourceId` to the full resource ID of the Bastion that should receive Reader assignments.
2. Create or import the script as a **PowerShell** runbook in Azure Automation and select a **PowerShell 7.6** runtime environment.
3. Ensure the runtime environment has these modules available:
   - `Az.Accounts`
   - `Az.Resources`
   - `Az.ResourceGraph`
4. Enable the Automation account's **system-assigned managed identity**.
5. Grant the identity:
   - Resource read access needed to query the VMs and validate the Bastion resource.
   - `Microsoft.Authorization/roleAssignments/read` and `Microsoft.Authorization/roleAssignments/write` permissions at every target scope (the VM, NIC, and Bastion resources).

Use an appropriately scoped role or custom role and any applicable role-assignment conditions to limit where the Automation identity can grant access. `Get-AzRoleAssignment` may also require directory read permissions to resolve the target principal. Confirm permissions in your tenant before running the job.

## Run the job

The runbook has two required input parameters:

| Parameter | Value |
| --- | --- |
| `EntraObjectID` | The directory object ID of the user, group, or service principal. This is not an application's client ID. |
| `VMs` | A single comma-separated string of VM resource names. Do not enter resource IDs or computer host names. |

In the Azure portal, start the runbook and enter values such as:

```text
EntraObjectID: 11111111-1111-1111-1111-111111111111
VMs:           vm01,vm02,vm03
```

Spaces around names are ignored. Empty entries (for example, `vm01,,vm02`) are rejected.

To start a published runbook with PowerShell:

```powershell
$parameters = @{
    EntraObjectID = '11111111-1111-1111-1111-111111111111'
    VMs           = 'vm01,vm02'
}

Start-AzAutomationRunbook `
    -ResourceGroupName 'rg-automation' `
    -AutomationAccountName 'aa-operations' `
    -Name 'Add-BastionUsers' `
    -Parameters $parameters
```

The `Start-AzAutomationRunbook` command starts an asynchronous job. Check the job output and errors in the Automation account after it completes.

For a managed-identity-enabled PowerShell host, the script can also be invoked directly:

```powershell
.\Add-BastionUsers.ps1 `
    -EntraObjectID '11111111-1111-1111-1111-111111111111' `
    -VMs 'vm01,vm02'
```

## Test

The offline regression tests do not connect to Azure or create real role assignments:

```powershell
pwsh -NoProfile -File .\tests\Test-Add-BastionUsers.ps1
```
