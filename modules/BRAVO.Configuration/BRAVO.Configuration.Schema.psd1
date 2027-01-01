@{
    RootModule = 'BRAVO.Configuration.Schema.psm1'
    ModuleVersion = '5.3.0'
    GUID = 'b4f2d7e1-6c93-4a08-9f5d-2e81c07a6b34'
    PowerShellVersion = '3.0'
    FunctionsToExport = @(
        'Get-BRAVOConfigurationSchema',
        'Test-BRAVOConfigurationOverrideSchema',
        'Remove-BRAVOBHubInvalidOverride',
        'Get-BRAVOConfigurationSchemaVersionContract',
        'Resolve-BRAVOConfigurationSchemaVersion',
        'Get-BRAVOConfigurationSchemaVersionDeclarationLine',
        'Test-BRAVOConfigurationOverrideAuthorization',
        'Test-BRAVOExclusionPattern',
        'Test-BRAVOSyncExclusionPattern',
        'Get-BRAVOConfigurationSchemaAuthorizationClass',
        'Test-BRAVOConfigurationAuthorizationValidatorValue',
        'Test-BRAVOConfigurationWeakeningEscapeHatchAllowed',
        'Test-BRAVOSshHostKeyFingerprint',
        'ConvertTo-BRAVOSshHostKeyFingerprint'
    )
    VariablesToExport = @()
    CmdletsToExport = @()
    AliasesToExport = @()
}
