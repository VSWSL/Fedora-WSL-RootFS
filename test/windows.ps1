# Tests a built rootfs in real WSL 2 on Windows.
# Usage: test/windows.ps1 rootfs.amd64.tar.gz
param([Parameter(Mandatory)][string]$Archive)

$ErrorActionPreference = 'Stop'
$env:WSL_UTF8 = 1
$name = 'rootfs-test'
$script:failed = $false

function Test-Phase([string]$Phase) {
    Write-Output "== $Phase"
    wsl -d $name -u root -- bash test/in-wsl.sh $Phase
    if ($LASTEXITCODE -ne 0) { $script:failed = $true }
}

# Opening a shell as the user is what starts the systemd user session.
function Test-UserSession {
    Write-Output '== user session'
    wsl -d $name -u tester -- bash -lc 'for _ in $(seq 30); do systemctl --user is-system-running | grep -q starting || break; sleep 1; done
        id -un; ls -l $XDG_RUNTIME_DIR; systemctl --user is-system-running; systemctl --user list-units --failed --plain --no-legend
        systemctl --user is-system-running | grep -qx running'
    if ($LASTEXITCODE -eq 0) { 'ok    the user session starts without failed units' }
    else { 'FAIL  the user session starts without failed units'; $script:failed = $true }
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
    Test-UserSession
} finally {
    wsl --unregister $name
}
if ($script:failed) { throw 'Some checks failed' }
Write-Output 'All checks passed'
