# Tests a built rootfs in real WSL 2 on Windows.
# Usage: test/windows.ps1 rootfs.amd64.tar.gz
param([Parameter(Mandatory)][string]$Archive)

$ErrorActionPreference = 'Stop'
$env:WSL_UTF8 = 1
$name = 'rootfs-test'
$script:failed = $false

# WSL can hang instead of failing, so every call gets a time limit. Returns
# whether it finished in time with exit code 0.
function Invoke-Wsl([int]$Seconds, [string[]]$Arguments) {
    Write-Host "$(Get-Date -Format HH:mm:ss) wsl $Arguments"
    $process = Start-Process wsl.exe -ArgumentList $Arguments -NoNewWindow -PassThru
    $null = $process.Handle # without this, ExitCode stays empty
    if (-not $process.WaitForExit($Seconds * 1000)) {
        $process.Kill($true)
        Write-Host "FAIL  no answer after $Seconds seconds"
        return $false
    }
    return $process.ExitCode -eq 0
}

function Test-Phase([string]$Phase, [string]$User = 'root') {
    Write-Host "== $Phase"
    if (-not (Invoke-Wsl 420 "-d $name -u $User -- bash test/in-wsl.sh $Phase")) { $script:failed = $true }
}

function Restart-Wsl {
    if (-not (Invoke-Wsl 60 '--shutdown')) { throw 'WSL did not shut down' }
}

wsl --version
$folder = Join-Path ([IO.Path]::GetTempPath()) $name
if (-not (Invoke-Wsl 300 "--import $name `"$folder`" `"$Archive`" --version 2")) { throw 'WSL could not import the rootfs' }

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
    $null = Invoke-Wsl 60 "--unregister $name"
}
if ($script:failed) { throw 'Some checks failed' }
Write-Host 'All checks passed'
