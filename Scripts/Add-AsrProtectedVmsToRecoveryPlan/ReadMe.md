# Add protected VMs to an ASR recovery plan

[Add-AsrProtectedVmsToRecoveryPlan.ps1](./Add-AsrProtectedVmsToRecoveryPlan.ps1) adds already-protected Azure Site Recovery (ASR) VMs to a group in an existing recovery plan. It edits the plan in memory and submits one update after adding all requested VMs.

## Requirements

Tested and working with **`Az.RecoveryServices` 7.17.0**. If you're using an older version, you may need to update your Azure PowerShell modules. Install the current `Az.RecoveryServices` module and start a new PowerShell session so it doesn't reuse the old version:

```powershell
Install-Module -Name Az.RecoveryServices -Scope CurrentUser -Force
```

## Usage

1. Sign in with `Connect-AzAccount` and select the subscription that contains the Recovery Services vault with `Set-AzContext -Subscription '<subscription ID>'`. Your account needs permission to update the recovery plan.
2. Set `$vaultName`, `$vaultResourceGroupName`, `$fabricName`, `$protectionContainerName`, `$recoveryPlanName`, and `$groupName` at the top of the script. Use the **source** protection container for the VMs you want to add; the target container may return no protected items.
3. Set `$protectedItemNames` to the VM display names or ASR protected item names.
4. From this folder, run `.\Add-AsrProtectedVmsToRecoveryPlan.ps1`. The command returns an ASR job you can use to check the update status.
