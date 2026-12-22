# Tests a built rootfs in real WSL 2 on Windows.
# Usage: test/windows.ps1 rootfs.amd64.tar.gz
param([Parameter(Mandatory)][string]$Archive)

$ErrorActionPreference = 'Stop'
$env:WSL_UTF8 = 1
$name = 'rootfs-test'
$script:failed = $false

function Test-Phase([string]$Phase, [string]$User = 'root') {
    Write-Output "== $Phase"
    wsl -d $name -u $User -- bash test/in-wsl.sh $Phase
    if ($LASTEXITCODE -ne 0) { $script:failed = $true }
}

function Restart-Wsl { wsl --shutdown }

wsl --version
$folder = Join-Path ([IO.Path]::GetTempPath()) $name
wsl --import $name $folder $Archive --version 2
if ($LASTEXITCODE -ne 0) { throw 'WSL could not import the rootfs' }

try {
    Test-Phase first
    Restart-Wsl
    Test-Phase restarted
    Restart-Wsl
    Test-Phase formats
    # The README describes this way of turning systemd on.
    wsl -d $name -u root -- bash -c 'printf "[boot]\nsystemd=true\n" > /etc/wsl.conf'
    Restart-Wsl
    Test-Phase systemd
    Test-Phase session tester
} finally {
    wsl --unregister $name
}
if ($script:failed) { throw 'Some checks failed' }
Write-Output 'All checks passed'
