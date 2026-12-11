$vaultName = "<YourVaultName>"
$vaultResourceGroupName = "<YourVaultResourceGroupName>"
$fabricName = "<YourFabricName>"
$protectionContainerName = "<YourProtectionContainerName>"
$recoveryPlanName = "<YourRecoveryPlanName>"
$groupName = "<YourGroupName>"
$protectedItemNames = @(
    'VM1'
)

$ErrorActionPreference = 'Stop'

$vault = Get-AzRecoveryServicesVault -Name $vaultName -ResourceGroupName $vaultResourceGroupName

Set-AzRecoveryServicesAsrVaultContext -Vault $vault

$fabric = Get-AzRecoveryServicesAsrFabric -Name $fabricName
$protectionContainer = Get-AzRecoveryServicesAsrProtectionContainer -Name $protectionContainerName -Fabric $fabric
$protectedItems = Get-AzRecoveryServicesAsrReplicationProtectedItem -ProtectionContainer $protectionContainer  

$recoveryPlan = Get-AzRecoveryServicesAsrRecoveryPlan -Name $recoveryPlanName
$group = $recoveryPlan.Groups | Where-Object Name -eq $groupName | Select-Object -First 1
if (-not $group) {
    throw "Recovery plan '$recoveryPlanName' has no group named '$groupName'."
}

foreach ($protectedItemName in $protectedItemNames) {
    $protectedItem = @($protectedItems | Where-Object { $_.Name -eq $protectedItemName -or $_.FriendlyName -eq $protectedItemName })
    if ($protectedItem.Count -ne 1) {
        throw "Expected one protected item named '$protectedItemName' in '$protectionContainerName'; found $($protectedItem.Count)."
    }

    $recoveryPlan = Edit-AzRecoveryServicesAsrRecoveryPlan -InputObject $recoveryPlan -Group $group -AddProtectedItem $protectedItem
}

Update-AzRecoveryServicesAsrRecoveryPlan -InputObject $recoveryPlan
