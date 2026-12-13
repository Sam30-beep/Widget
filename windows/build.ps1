param([ValidateSet('win-x64','win-arm64')][string]$Runtime='win-x64')
$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) { throw 'Install .NET 10 SDK before building.' }
dotnet publish .\Widget.Windows\Widget.Windows.csproj -c Release -r $Runtime --self-contained true -o "publish/$Runtime"
if ($LASTEXITCODE -ne 0) { throw 'Build failed; no installation performed.' }
Write-Host "Run publish/$Runtime/Widget.exe. Keep all published files together."
