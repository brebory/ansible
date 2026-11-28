$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

$bashCmd = Get-Command bash -ErrorAction SilentlyContinue
if ($bashCmd) {
    $bashPath = $bashCmd.Source
} elseif (Test-Path "$env:ProgramFiles\Git\bin\bash.exe") {
    $bashPath = "$env:ProgramFiles\Git\bin\bash.exe"
} elseif (Test-Path "$env:ProgramFiles\Git\usr\bin\bash.exe") {
    $bashPath = "$env:ProgramFiles\Git\usr\bin\bash.exe"
} else {
    Write-Error "Git Bash (bash.exe) not found. Install Git for Windows or add bash to PATH."
    exit 1
}

Push-Location $repoRoot
try {
    & $bashPath "scripts/test.sh" @args
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
