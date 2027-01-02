[CmdletBinding(SupportsShouldProcess = $true, DefaultParameterSetName = 'Register')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Register')]
    [Parameter(Mandatory, ParameterSetName = 'Unregister')]
    [string] $AppId,

    [Parameter(ParameterSetName = 'Register')]
    [string] $AppDir,

    [Parameter(ParameterSetName = 'Register')]
    [string] $PersistDir,

    [Parameter(ParameterSetName = 'Register')]
    [string] $ManifestPath,

    [Parameter(ParameterSetName = 'Register')]
    [psobject] $Manifest,

    [Parameter(ParameterSetName = 'Register')]
    [string] $DisplayName,

    [Parameter(ParameterSetName = 'Register')]
    [string] $Description,

    [Parameter(ParameterSetName = 'Register')]
    [string] $ExeRelativePath,

    [Parameter(ParameterSetName = 'Register')]
    [string] $Arguments,

    [Parameter(ParameterSetName = 'Register')]
    [ValidateSet('auto', 'chromium', 'opera', 'gecko')]
    [string] $Engine = 'auto',

    [Parameter(Mandatory, ParameterSetName = 'All')]
    [switch] $All,

    [Parameter(Mandatory, ParameterSetName = 'Unregister')]
    [Parameter(ParameterSetName = 'All')]
    [switch] $Unregister,

    [Parameter(ParameterSetName = 'Unregister')]
    [string] $SkipIfAppDirExists,

    [Parameter(Mandatory, ParameterSetName = 'List')]
    [switch] $List,

    [Parameter(ParameterSetName = 'Register')]
    [Parameter(ParameterSetName = 'All')]
    [Parameter(ParameterSetName = 'List')]
    [switch] $Global
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$KnownBrowsers = [ordered]@{
    'brave'       = 'Brave (Scoop)'
    'chrome'      = 'Chrome (Scoop)'
    'chromium'    = 'Chromium (Scoop)'
    'firefox'     = 'Firefox (Scoop)'
    'opera'       = 'Opera (Scoop)'
    'opera-gx'    = 'Opera GX (Scoop)'
    'thorium'     = 'Thorium (Scoop)'
    'thorium-avx' = 'Thorium AVX (Scoop)'
    'vivaldi'     = 'Vivaldi (Scoop)'
    'waterfox'    = 'Waterfox (Scoop)'
    'zen-browser' = 'Zen Browser (Scoop)'
}

$UrlProtocols = @('http', 'https')
$HtmlExtensions = @('.htm', '.html', '.shtml', '.xht', '.xhtml', '.svg', '.webp', '.avif')
$PdfExtensions = @('.pdf')

$RegisteredAppsKeyPath = 'Software\RegisteredApplications'
$StartMenuRootKeyPath = 'Software\Clients\StartMenuInternet'
$ClassesRootKeyPath = 'Software\Classes'

function Assert-ValidAppId {
    param([Parameter(Mandatory)] [string] $Id)
    if ($Id -notmatch '^[a-zA-Z0-9._-]+$') {
        throw "Invalid AppId '$Id'. Expected letters, digits, dots, underscores, or hyphens."
    }
}

function Trim-TrailingSlash {
    param([Parameter(Mandatory)] [string] $Path)
    if ($Path.Length -gt 3) {
        return $Path.TrimEnd('\', '/')
    }
    return $Path
}

function Get-ScoopConfig {
    $configPath = Join-Path $HOME '.config\scoop\config.json'
    if (Test-Path -LiteralPath $configPath -PathType Leaf) {
        try {
            return (Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json)
        } catch {
            return $null
        }
    }
    return $null
}

function Get-ScoopRootPath {
    param([switch] $UseGlobal)
    $config = Get-ScoopConfig
    if ($UseGlobal) {
        if ($env:SCOOP_GLOBAL) { return (Trim-TrailingSlash $env:SCOOP_GLOBAL) }
        if ($config -and ($config.PSObject.Properties.Name -contains 'global_path') -and $config.global_path) {
            return (Trim-TrailingSlash ([string]$config.global_path))
        }
        return (Join-Path $env:ProgramData 'scoop')
    }
    if ($env:SCOOP) { return (Trim-TrailingSlash $env:SCOOP) }
    if ($config -and ($config.PSObject.Properties.Name -contains 'root_path') -and $config.root_path) {
        return (Trim-TrailingSlash ([string]$config.root_path))
    }
    return (Join-Path $HOME 'scoop')
}

function Resolve-StableAppDir {
    param([Parameter(Mandatory)] [string] $Path)
    $trimmed = Trim-TrailingSlash $Path
    $parent = Split-Path -Parent $trimmed
    if ($parent) {
        $current = Join-Path $parent 'current'
        if (Test-Path -LiteralPath $current -PathType Container) {
            return $current
        }
    }
    return $trimmed
}

function Get-ManifestBinEntry {
    param([Parameter(Mandatory)] [psobject] $ManifestObject)
    if (-not ($ManifestObject.PSObject.Properties.Name -contains 'bin') -or $null -eq $ManifestObject.bin) {
        return $null
    }
    $bin = $ManifestObject.bin
    if ($bin -is [string]) {
        return [pscustomobject]@{ Exe = $bin; Args = '' }
    }
    $first = @($bin)[0]
    if ($first -is [string]) {
        return [pscustomobject]@{ Exe = $first; Args = '' }
    }
    $parts = @($first)
    return [pscustomobject]@{
        Exe  = if ($parts.Count -ge 1) { [string]$parts[0] } else { '' }
        Args = if ($parts.Count -ge 3) { [string]$parts[2] } else { '' }
    }
}

function Expand-ScoopTokens {
    param(
        [string] $Text,
        [string] $DirValue,
        [string] $OriginalDirValue,
        [string] $PersistDirValue
    )
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $result = $Text
    if ($DirValue) { $result = $result.Replace('$dir', $DirValue) }
    if ($OriginalDirValue) { $result = $result.Replace('$original_dir', $OriginalDirValue) }
    if ($PersistDirValue) { $result = $result.Replace('$persist_dir', $PersistDirValue) }
    return $result
}

function Resolve-BrowserEngine {
    param(
        [string] $RequestedEngine,
        [string] $ResolvedExePath,
        [string] $ResolvedArgs
    )
    if ($RequestedEngine -and $RequestedEngine -ne 'auto') {
        return $RequestedEngine
    }
    $exeName = [IO.Path]::GetFileName($ResolvedExePath)
    if ($exeName -ieq 'opera.exe') {
        return 'opera'
    }
    if ($ResolvedArgs -match '(?<!\S)-profile(\s|$)') {
        return 'gecko'
    }
    return 'chromium'
}

function Get-OpenCommand {
    param(
        [Parameter(Mandatory)] [string] $ExePath,
        [string] $BaseArgs,
        [Parameter(Mandatory)] [string] $ResolvedEngine
    )
    $prefix = "`"$ExePath`""
    if (-not [string]::IsNullOrWhiteSpace($BaseArgs)) {
        $prefix = "$prefix $BaseArgs"
    }
    switch ($ResolvedEngine) {
        'gecko' { return "$prefix -url `"%1`"" }
        'opera' { return "$prefix -- `"%1`"" }
        default { return "$prefix --single-argument %1" }
    }
}

function Notify-ShellAssocChanged {
    if (-not ('Scoop.ShellAssoc' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace Scoop {
    public static class ShellAssoc {
        [DllImport("shell32.dll")]
        public static extern void SHChangeNotify(uint wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);
    }
}
'@
    }
    [Scoop.ShellAssoc]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
}

function Set-HkcuValue {
    param(
        [Parameter(Mandatory)] [string] $SubKey,
        [string] $Name = '',
        [Parameter(Mandatory)] $Value,
        [Microsoft.Win32.RegistryValueKind] $Kind = [Microsoft.Win32.RegistryValueKind]::String
    )
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($SubKey)
    try {
        $key.SetValue($Name, $Value, $Kind)
    } finally {
        $key.Dispose()
    }
}

function Set-ProgIdEntry {
    param(
        [Parameter(Mandatory)] [string] $ProgId,
        [Parameter(Mandatory)] [string] $TypeName,
        [Parameter(Mandatory)] [string] $DisplayName,
        [Parameter(Mandatory)] [string] $Description,
        [Parameter(Mandatory)] [string] $ExePath,
        [Parameter(Mandatory)] [string] $OpenCommand,
        [switch] $IsUrlProtocol
    )
    $baseKey = "$ClassesRootKeyPath\$ProgId"
    Set-HkcuValue -SubKey $baseKey -Value $TypeName
    Set-HkcuValue -SubKey $baseKey -Name 'FriendlyTypeName' -Value $TypeName
    Set-HkcuValue -SubKey $baseKey -Name 'EditFlags' -Value 2 -Kind ([Microsoft.Win32.RegistryValueKind]::DWord)
    if ($IsUrlProtocol) {
        Set-HkcuValue -SubKey $baseKey -Name 'URL Protocol' -Value ''
    }
    Set-HkcuValue -SubKey "$baseKey\DefaultIcon" -Value "$ExePath,0"
    Set-HkcuValue -SubKey "$baseKey\Application" -Name 'ApplicationName' -Value $DisplayName
    Set-HkcuValue -SubKey "$baseKey\Application" -Name 'ApplicationDescription' -Value $Description
    Set-HkcuValue -SubKey "$baseKey\Application" -Name 'ApplicationIcon' -Value "$ExePath,0"
    Set-HkcuValue -SubKey "$baseKey\shell" -Value 'open'
    Set-HkcuValue -SubKey "$baseKey\shell\open\command" -Value $OpenCommand
}

function Resolve-BrowserSpec {
    param(
        [Parameter(Mandatory)] [string] $Id,
        [string] $InputAppDir,
        [string] $InputPersistDir,
        [string] $InputManifestPath,
        [psobject] $InputManifest,
        [string] $InputDisplayName,
        [string] $InputDescription,
        [string] $InputExeRel,
        [string] $InputArgs,
        [string] $RequestedEngine,
        [switch] $UseGlobal
    )
    Assert-ValidAppId -Id $Id
    $scoopRoot = Get-ScoopRootPath -UseGlobal:$UseGlobal

    $rawAppDir = if ($InputAppDir) { $InputAppDir } else { Join-Path $scoopRoot "apps\$Id\current" }
    $stableAppDir = Resolve-StableAppDir -Path $rawAppDir
    $resolvedPersistDir = if ($InputPersistDir) { Trim-TrailingSlash $InputPersistDir } else { Join-Path $scoopRoot "persist\$Id" }

    $manifestObj = $InputManifest
    if ($null -eq $manifestObj) {
        $candidatePaths = @()
        if ($InputManifestPath) { $candidatePaths += $InputManifestPath }
        $candidatePaths += (Join-Path $stableAppDir 'scoop-manifest.json')
        $candidatePaths += (Join-Path $rawAppDir 'scoop-manifest.json')
        foreach ($cand in $candidatePaths) {
            if ($cand -and (Test-Path -LiteralPath $cand -PathType Leaf)) {
                $manifestObj = Get-Content -LiteralPath $cand -Raw -Encoding UTF8 | ConvertFrom-Json
                break
            }
        }
    }

    $binEntry = if ($manifestObj) { Get-ManifestBinEntry -ManifestObject $manifestObj } else { $null }

    $resolvedExeRel = if ($InputExeRel) { $InputExeRel } elseif ($binEntry) { $binEntry.Exe } else { '' }
    if ([string]::IsNullOrWhiteSpace($resolvedExeRel)) {
        throw "Could not determine executable relative path for '$Id'. Supply -ManifestPath, -Manifest, or -ExeRelativePath."
    }

    $exePath = if ([IO.Path]::IsPathRooted($resolvedExeRel)) { $resolvedExeRel } else { Join-Path $stableAppDir $resolvedExeRel }
    if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
        throw "Browser executable not found for '$Id': $exePath"
    }

    $rawArgs = if ($PSBoundParameters.ContainsKey('InputArgs') -and -not [string]::IsNullOrEmpty($InputArgs)) {
        $InputArgs
    } elseif ($binEntry) {
        $binEntry.Args
    } else {
        ''
    }
    $resolvedArgs = (Expand-ScoopTokens -Text $rawArgs -DirValue $stableAppDir -OriginalDirValue (Trim-TrailingSlash $rawAppDir) -PersistDirValue $resolvedPersistDir).Trim()

    $resolvedDisplayName = if ($InputDisplayName) {
        $InputDisplayName
    } elseif ($KnownBrowsers.Contains($Id)) {
        $KnownBrowsers[$Id]
    } else {
        "$Id (Scoop)"
    }

    $resolvedDescription = if ($InputDescription) {
        $InputDescription
    } elseif ($manifestObj -and ($manifestObj.PSObject.Properties.Name -contains 'description') -and $manifestObj.description) {
        [string]$manifestObj.description
    } else {
        "$resolvedDisplayName web browser"
    }

    $resolvedEngine = Resolve-BrowserEngine -RequestedEngine $RequestedEngine -ResolvedExePath $exePath -ResolvedArgs $resolvedArgs
    $launchCommand = if ($resolvedArgs) { "`"$exePath`" $resolvedArgs" } else { "`"$exePath`"" }
    $openCommand = Get-OpenCommand -ExePath $exePath -BaseArgs $resolvedArgs -ResolvedEngine $resolvedEngine

    return [pscustomobject]@{
        AppId         = $Id
        DisplayName   = $resolvedDisplayName
        Description   = $resolvedDescription
        ExePath       = $exePath
        PersistDir    = $resolvedPersistDir
        Engine        = $resolvedEngine
        BaseArgs      = $resolvedArgs
        LaunchCommand = $launchCommand
        OpenCommand   = $openCommand
        RegKeyName    = "Scoop.$Id"
        ProgIdPrefix  = "ScoopBrowser.$Id"
    }
}

function Register-BrowserSpec {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param([Parameter(Mandatory)] [psobject] $Spec)

    $startMenuKey = "$StartMenuRootKeyPath\$($Spec.RegKeyName)"
    $capabilitiesKey = "$startMenuKey\Capabilities"
    $urlProgId = "$($Spec.ProgIdPrefix).URL"
    $htmlProgId = "$($Spec.ProgIdPrefix).HTML"
    $pdfProgId = "$($Spec.ProgIdPrefix).PDF"

    if (-not $PSCmdlet.ShouldProcess("HKCU:\$startMenuKey", "Register $($Spec.DisplayName) -> $($Spec.OpenCommand)")) {
        return $false
    }

    Set-HkcuValue -SubKey $startMenuKey -Value $Spec.DisplayName
    Set-HkcuValue -SubKey "$startMenuKey\DefaultIcon" -Value "$($Spec.ExePath),0"
    Set-HkcuValue -SubKey "$startMenuKey\InstallInfo" -Name 'IconsVisible' -Value 1 -Kind ([Microsoft.Win32.RegistryValueKind]::DWord)
    Set-HkcuValue -SubKey "$startMenuKey\shell\open\command" -Value $Spec.LaunchCommand

    Set-HkcuValue -SubKey $capabilitiesKey -Name 'ApplicationName' -Value $Spec.DisplayName
    Set-HkcuValue -SubKey $capabilitiesKey -Name 'ApplicationDescription' -Value $Spec.Description
    Set-HkcuValue -SubKey $capabilitiesKey -Name 'ApplicationIcon' -Value "$($Spec.ExePath),0"
    Set-HkcuValue -SubKey "$capabilitiesKey\StartMenu" -Name 'StartMenuInternet' -Value $Spec.RegKeyName

    foreach ($proto in $UrlProtocols) {
        Set-HkcuValue -SubKey "$capabilitiesKey\URLAssociations" -Name $proto -Value $urlProgId
    }
    foreach ($ext in $HtmlExtensions) {
        Set-HkcuValue -SubKey "$capabilitiesKey\FileAssociations" -Name $ext -Value $htmlProgId
    }
    foreach ($ext in $PdfExtensions) {
        Set-HkcuValue -SubKey "$capabilitiesKey\FileAssociations" -Name $ext -Value $pdfProgId
    }

    Set-ProgIdEntry -ProgId $urlProgId -TypeName "$($Spec.DisplayName) URL" -DisplayName $Spec.DisplayName -Description $Spec.Description -ExePath $Spec.ExePath -OpenCommand $Spec.OpenCommand -IsUrlProtocol
    Set-ProgIdEntry -ProgId $htmlProgId -TypeName "$($Spec.DisplayName) HTML Document" -DisplayName $Spec.DisplayName -Description $Spec.Description -ExePath $Spec.ExePath -OpenCommand $Spec.OpenCommand
    Set-ProgIdEntry -ProgId $pdfProgId -TypeName "$($Spec.DisplayName) PDF Document" -DisplayName $Spec.DisplayName -Description $Spec.Description -ExePath $Spec.ExePath -OpenCommand $Spec.OpenCommand

    Set-HkcuValue -SubKey $RegisteredAppsKeyPath -Name $Spec.RegKeyName -Value $capabilitiesKey
    Write-Verbose "Registered '$($Spec.DisplayName)' ($($Spec.RegKeyName)) using profile dir '$($Spec.PersistDir)\profile'."
    return $true
}

function Unregister-BrowserById {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)] [string] $Id,
        [string] $GuardDir
    )
    Assert-ValidAppId -Id $Id
    if ($GuardDir -and (Test-Path -LiteralPath $GuardDir -PathType Container)) {
        Write-Verbose "Skipping unregistration for '$Id' because '$GuardDir' still exists (update in progress)."
        return $false
    }

    $regKeyName = "Scoop.$Id"
    $progIdPrefix = "ScoopBrowser.$Id"
    $startMenuKey = "$StartMenuRootKeyPath\$regKeyName"
    $progIdKeys = @(
        "$ClassesRootKeyPath\$progIdPrefix.URL",
        "$ClassesRootKeyPath\$progIdPrefix.HTML",
        "$ClassesRootKeyPath\$progIdPrefix.PDF"
    )

    $changed = $false
    $hkcu = [Microsoft.Win32.Registry]::CurrentUser

    $regAppsKey = $hkcu.OpenSubKey($RegisteredAppsKeyPath, $true)
    if ($regAppsKey) {
        try {
            if ($null -ne $regAppsKey.GetValue($regKeyName, $null)) {
                if ($PSCmdlet.ShouldProcess("HKCU:\$RegisteredAppsKeyPath\$regKeyName", 'Remove RegisteredApplications value')) {
                    $regAppsKey.DeleteValue($regKeyName, $false)
                    $changed = $true
                }
            }
        } finally {
            $regAppsKey.Dispose()
        }
    }

    foreach ($subKeyPath in (@($startMenuKey) + $progIdKeys)) {
        $probe = $hkcu.OpenSubKey($subKeyPath, $false)
        if ($probe) {
            $probe.Dispose()
            if ($PSCmdlet.ShouldProcess("HKCU:\$subKeyPath", 'Remove registry key tree')) {
                $hkcu.DeleteSubKeyTree($subKeyPath, $false)
                $changed = $true
            }
        }
    }

    return $changed
}

function Get-RegisteredBrowserCommand {
    param([Parameter(Mandatory)] [string] $Id)
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey("$ClassesRootKeyPath\ScoopBrowser.$Id.URL\shell\open\command", $false)
    if (-not $key) { return $null }
    try {
        return [string]$key.GetValue('', $null)
    } finally {
        $key.Dispose()
    }
}

$anyChanged = $false

switch ($PSCmdlet.ParameterSetName) {
    'List' {
        $scoopRoot = Get-ScoopRootPath -UseGlobal:$Global
        $rows = foreach ($id in $KnownBrowsers.Keys) {
            $currentDir = Join-Path $scoopRoot "apps\$id\current"
            $installed = Test-Path -LiteralPath $currentDir -PathType Container
            $cmd = Get-RegisteredBrowserCommand -Id $id
            [pscustomobject]@{
                AppId       = $id
                DisplayName = $KnownBrowsers[$id]
                Installed   = $installed
                Registered  = [bool]$cmd
                OpenCommand = $cmd
            }
        }
        $rows
    }

    'Unregister' {
        if (Unregister-BrowserById -Id $AppId -GuardDir $SkipIfAppDirExists) {
            $anyChanged = $true
        }
    }

    'All' {
        if ($Unregister) {
            $targetIds = New-Object System.Collections.Generic.HashSet[string]([StringComparer]::OrdinalIgnoreCase)
            foreach ($id in $KnownBrowsers.Keys) { [void]$targetIds.Add($id) }

            $startRoot = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($StartMenuRootKeyPath, $false)
            if ($startRoot) {
                try {
                    foreach ($name in $startRoot.GetSubKeyNames()) {
                        if ($name -like 'Scoop.*') {
                            [void]$targetIds.Add($name.Substring(6))
                        }
                    }
                } finally {
                    $startRoot.Dispose()
                }
            }

            foreach ($id in $targetIds) {
                if (Unregister-BrowserById -Id $id) {
                    $anyChanged = $true
                }
            }
        } else {
            $scoopRoot = Get-ScoopRootPath -UseGlobal:$Global
            foreach ($id in $KnownBrowsers.Keys) {
                $currentDir = Join-Path $scoopRoot "apps\$id\current"
                if (-not (Test-Path -LiteralPath $currentDir -PathType Container)) { continue }
                $spec = Resolve-BrowserSpec -Id $id -UseGlobal:$Global
                if (Register-BrowserSpec -Spec $spec) {
                    $anyChanged = $true
                }
            }
        }
    }

    'Register' {
        $spec = Resolve-BrowserSpec `
            -Id $AppId `
            -InputAppDir $AppDir `
            -InputPersistDir $PersistDir `
            -InputManifestPath $ManifestPath `
            -InputManifest $Manifest `
            -InputDisplayName $DisplayName `
            -InputDescription $Description `
            -InputExeRel $ExeRelativePath `
            -InputArgs $Arguments `
            -RequestedEngine $Engine `
            -UseGlobal:$Global
        if (Register-BrowserSpec -Spec $spec) {
            $anyChanged = $true
        }
    }
}

if ($anyChanged) {
    Notify-ShellAssocChanged
}
