@{
    RootModule = 'BRAVO.Discovery.psm1'
    ModuleVersion = '5.3.0'
    GUID = 'a2f5c6e1-7b3d-4e9a-9c1f-2d6b8e4a5f70'
    PowerShellVersion = '3.0'
    FunctionsToExport = @('Get-BRAVOServiceExecutablePath', 'Get-BRAVOServiceInventory', 'Find-BRAVOServiceByCandidates', 'ConvertFrom-BRAVOIniFile', 'Get-BRAVOIniValue', 'ConvertTo-BRAVOIniPathValue', 'Test-BRAVOAbsolutePath', 'Get-BRAVOApacheDocumentRoot', 'Test-BRAVODiscoverySourceDirectory', 'Test-BRAVOBazaWwwInstallation', 'Get-BRAVOSystemDirectoryPath', 'Get-BRAVOSystemBravoIniPath', 'Get-BRAVOSystemRangeIdLogPath', 'Resolve-BRAVOInstallationDiscovery', 'Resolve-BRAVOEffectiveLimsRoot', 'Resolve-BRAVOEffectiveSystemLogRoot', 'Resolve-BRAVOEffectiveBackupRoot', 'Get-BRAVOEffectiveStorageConfiguration', 'Get-BRAVOEffectiveSynchronizationConfiguration', 'Get-BRAVOBazaComponentWithoutCopy', 'Test-BRAVODiscoveryResult', 'Test-BRAVODiscoveryComponentDrift', 'Resolve-BRAVOBackupComponentScope', 'Get-BRAVOBackupNotInstalledComponents', 'Get-BRAVOEmptySourceWarningComponents', 'Get-BRAVOLastCompleteBackupEvidence', 'Get-BRAVOLastCompleteBackupComponents', 'Select-BRAVOExpectedArchiveDefinition', 'Test-BRAVOBackupComponentInstalled', 'Test-BRAVOBackupBaselineUpdateAllowed', 'Get-BRAVODiscoveryDestinationPaths', 'Update-BRAVODiscoveryBaselineFromScope', 'Write-BRAVODiscoveryPresenceReport', 'Save-BRAVODiscoveryBaseline', 'New-BRAVODiscoveryBaselineSnapshot', 'Compare-BRAVODiscoveryBaseline', 'Get-BRAVODiscoveryBaselinePath', 'Get-BRAVODiscoveryLegacyBaselinePath', 'Import-BRAVODiscoveryBaseline')
    VariablesToExport = @()
    CmdletsToExport = @()
    AliasesToExport = @()
}
