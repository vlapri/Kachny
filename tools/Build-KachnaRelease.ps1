<#
.SYNOPSIS
    Sestaví soubory pro release kachny: powershell_kachna_v2.ps1, powershell_kachna_v2.cmd a Kachna.exe.
.DESCRIPTION
    Kachna.exe vzniká modulem ps2exe (zabalí skript do malého .NET programu, který ho spustí ve Windows PowerShellu 5.1
    bez okna konzole a v STA vlákně). Ikona exe je stejná kachna jako vedle hodin (funkce New-DuckIcon ze skriptu).
    Běží jen na Windows ve Windows PowerShellu 5.1 (ps2exe kompiluje proti .NET Framework). Spouští ho GitHub Actions
    (.github/workflows/release.yml), jde ale spustit i ručně.
.PARAMETER OutDir
    Složka pro výsledné soubory (vytvoří se, předchozí obsah se smaže).
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tools\Build-KachnaRelease.ps1
#>
param(
    [string]$OutDir = (Join-Path (Split-Path -Parent $PSScriptRoot) 'dist')
)
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$scriptPath = Join-Path $root 'powershell_kachna_v2.ps1'
$cmdPath = Join-Path $root 'powershell_kachna_v2.cmd'

# Verze z $config.Version (formát číslo.číslo.číslo hlídají testy)
$text = [System.IO.File]::ReadAllText($scriptPath)
$match = [regex]::Match($text, "(?m)^\s*Version\s*=\s*'(\d+\.\d+\.\d+)'")
if (-not $match.Success) { throw 'Verze ($config.Version) ve skriptu nenalezena.' }
$version = $match.Groups[1].Value
Write-Output "Kachna verze $version"

if (Test-Path -LiteralPath $OutDir) { Remove-Item -LiteralPath $OutDir -Recurse -Force }
[void](New-Item -ItemType Directory -Path $OutDir)
Copy-Item -LiteralPath $scriptPath, $cmdPath -Destination $OutDir

# Ikona: funkce New-DuckIcon přímo ze skriptu kachny (stejná kresba jako v oznamovací oblasti)
Add-Type -AssemblyName System.Drawing
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$parseErrors)
$iconFunction = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'New-DuckIcon'
    }, $true)
if (-not $iconFunction) { throw 'Funkce New-DuckIcon ve skriptu nenalezena.' }
. ([scriptblock]::Create($iconFunction.Extent.Text))
$iconPath = Join-Path ([System.IO.Path]::GetTempPath()) 'kachna-release.ico'
$icon = New-DuckIcon
$stream = [System.IO.File]::Create($iconPath)
try { $icon.Save($stream) } finally { $stream.Dispose() }

# ps2exe (z PowerShell Gallery, když chybí)
if (-not (Get-Module -ListAvailable -Name ps2exe)) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    if (-not (Get-PackageProvider -ListAvailable -Name NuGet -ErrorAction SilentlyContinue)) {
        [void](Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Scope CurrentUser)
    }
    Install-Module -Name ps2exe -Scope CurrentUser -Force
}
Import-Module ps2exe

# -noConsole: bez okna konzole, -STA: WPF, -noOutput: případný výstup skriptu nevyskakuje v okně se zprávou
$exePath = Join-Path $OutDir 'Kachna.exe'
Invoke-ps2exe -inputFile $scriptPath -outputFile $exePath -noConsole -STA -noOutput -iconFile $iconPath `
    -title 'Kachna' -description 'Kachna, která se prochází po obrazovce' -product 'Kachna' -company 'vlapri' `
    -copyright 'vlapri' -version "$version.0"
Remove-Item -LiteralPath $iconPath -ErrorAction SilentlyContinue
if (-not (Test-Path -LiteralPath $exePath)) { throw 'Kachna.exe nevznikla.' }

Get-ChildItem -LiteralPath $OutDir | ForEach-Object { Write-Output ("  {0,-28} {1,10:N0} B" -f $_.Name, $_.Length) }
if ($env:GITHUB_OUTPUT) { Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "version=$version" }
