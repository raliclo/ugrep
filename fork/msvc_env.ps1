# =====================================================================
#  fork/msvc_env.ps1 -Arch x64|arm64
#
#  Put the MSVC compiler environment for -Arch into GITHUB_ENV, so the
#  steps after this one can run cl and link. It replaces
#  ilammy/msvc-dev-cmd, which runs on Node.js 20 (deprecated on GitHub
#  runners) in every release up to v1.13.0: this is the same vswhere +
#  vcvarsall.bat call, with no third-party code in the job.
#  把 -Arch 的 MSVC 編譯環境寫進 GITHUB_ENV，讓之後的步驟可以執行 cl 與 link。它取代
#  ilammy/msvc-dev-cmd：該 action 直到 v1.13.0 每一版都跑在 Node.js 20 上（GitHub runner
#  已棄用）。這裡是同樣的 vswhere + vcvarsall.bat 呼叫，工作中不再有第三方程式碼。
# =====================================================================
param([Parameter(Mandatory)][ValidateSet('x64', 'arm64')][string]$Arch)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (-not (Test-Path $vswhere)) { throw "vswhere.exe not found at $vswhere" }
$vs = & $vswhere -latest -products * -property installationPath
if (-not $vs) { throw 'no Visual Studio installation found' }
$vcvars = Join-Path $vs 'VC\Auxiliary\Build\vcvarsall.bat'
if (-not (Test-Path $vcvars)) { throw "vcvarsall.bat not found at $vcvars" }

# host_target, e.g. x64, arm64, x64_arm64 (cross), arm64_x64 (cross)
$hostArch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
$target = if ($hostArch -eq $Arch) { $Arch } else { "${hostArch}_$Arch" }

$before = @{}
Get-ChildItem env: | ForEach-Object { $before[$_.Name] = $_.Value }
$lines = & cmd.exe /d /c "`"$vcvars`" $target >nul && set"
if ($LASTEXITCODE -ne 0) { throw "vcvarsall.bat $target exited $LASTEXITCODE" }

$n = 0
foreach ($line in $lines) {
    if ($line -match '^([^=]+)=(.*)$') {
        $name = $Matches[1]; $value = $Matches[2]
        if (-not $before.ContainsKey($name) -or $before[$name] -ne $value) {
            # a value with a newline would need the heredoc form; vcvarsall sets none
            Add-Content -Path $env:GITHUB_ENV -Value "$name=$value" -Encoding utf8
            $n++
        }
    }
}
if ($n -eq 0) { throw 'vcvarsall.bat changed no variable' }
Write-Output "MSVC $target from $vs ($n variables)"
