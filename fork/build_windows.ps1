# =====================================================================
#  fork/build_windows.ps1 -Arch x64|arm64 -Platform PLAT -Version X.Y.Z -OutDir DIR [-Name N]
#
#  Build and package ugrep with MSVC, inside a developer environment for
#  -Arch (the workflow sets one up). -Version is what the binary must print;
#  -Name (default -Version) names the archive, e.g. 7.8.5-fork.1. Writes
#  DIR/ugrep-NAME-PLAT.zip and its .sha256.
#  在 -Arch 的 MSVC 開發環境中（workflow 會先準備好）建置並打包 ugrep。
#  -Version 是執行檔必須印出的版本；-Name（預設同 -Version）用來命名封存，例如 7.8.5-fork.1。
#  寫出 DIR/ugrep-NAME-PLAT.zip 與其 .sha256。
#
#  Why cl directly and not msvc/ugrep.sln: the solution has no ARM64
#  platform, and its source list predates lib/composer.cpp, letter_case.cpp
#  and simd.cpp. The source lists here are lib/Makefile.am's and
#  src/Makefile.am's, so this builds what upstream's own make builds.
#  為什麼直接用 cl 而不用 msvc/ugrep.sln：那個 solution 沒有 ARM64 平台，而且它的來源清單比
#  lib/composer.cpp、letter_case.cpp、simd.cpp 還舊。這裡的來源清單取自 lib/Makefile.am 與
#  src/Makefile.am，所以建出來的就是上游自己的 make 會建的東西。
#
#  SIMD as upstream's configure chooses it: x64 gets SSE2 everywhere,
#  HAVE_AVX512BW with the AVX2 and AVX-512 units compiled for those
#  instruction sets and picked at run time; arm64 gets HAVE_NEON.
#  No PCRE2 (-P) and no compressed-file search: those need libraries this
#  build does not carry, as with upstream's Base configuration.
#  SIMD 依上游 configure 的選法：x64 全面 SSE2，並以 HAVE_AVX512BW 讓 AVX2 與 AVX-512 單元
#  各自以該指令集編譯、執行時挑選；arm64 用 HAVE_NEON。沒有 PCRE2（-P），也不搜尋壓縮檔：
#  那些需要這個建置沒有帶的函式庫，與上游的 Base 組態相同。
# =====================================================================
param(
    [Parameter(Mandatory)][ValidateSet('x64', 'arm64')][string]$Arch,
    [Parameter(Mandatory)][string]$Platform,
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$OutDir,
    [string]$Name = ''
)
if (-not $Name) { $Name = $Version }
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Invoke-Checked([string]$exe, [string[]]$argv) {
    & $exe @argv
    if ($LASTEXITCODE -ne 0) { throw "$exe exited $LASTEXITCODE" }
}

$root = (Get-Location).Path
$obj = Join-Path $root 'fork-obj'
Remove-Item -Recurse -Force $obj -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $obj | Out-Null
New-Item -ItemType Directory -Force $OutDir | Out-Null
$OutDir = (Resolve-Path $OutDir).Path

$lib = 'convert debug error input matcher matcher_avx2 matcher_avx512bw pattern posix simd simd_avx2 simd_avx512bw unicode utf8 block_scripts language_scripts letter_scripts letter_case composer'.Split(' ')
$src = 'ugrep cnf glob output query screen stats vkey'.Split(' ')

$common = @('/nologo', '/c', '/O2', '/EHsc', '/std:c++17', '/MT', '/W1', '/utf-8',
            '/DNDEBUG', '/D_CONSOLE', '/DWITH_NO_INDENT', '/DWITH_COLOR',
            '/D_CRT_SECURE_NO_WARNINGS', '/D_CRT_NONSTDC_NO_WARNINGS',
            "/I$root\include")
if ($Arch -eq 'x64') { $common += '/DHAVE_AVX512BW' } else { $common += '/DHAVE_NEON' }

function Compile([string]$file, [string[]]$extra) {
    $o = Join-Path $obj (([IO.Path]::GetFileNameWithoutExtension($file)) + '.obj')
    Invoke-Checked 'cl' ($common + $extra + @("/Fo$o", $file))
}

foreach ($f in $lib) {
    $extra = @('/DWITH_NO_CODEGEN')
    if ($Arch -eq 'x64') {
        if ($f -in 'matcher_avx2', 'simd_avx2') { $extra += '/arch:AVX2' }
        if ($f -in 'matcher_avx512bw', 'simd_avx512bw') { $extra += '/arch:AVX512' }
    }
    Compile "$root\lib\$f.cpp" $extra
}
foreach ($f in $src) { Compile "$root\src\$f.cpp" @() }
# zopen.c is C, not C++.
# zopen.c 是 C，不是 C++。
Invoke-Checked 'cl' (@('/nologo', '/c', '/O2', '/MT', '/TC', '/DNDEBUG', '/D_CRT_SECURE_NO_WARNINGS',
                       "/Fo$obj\zopen.obj", "$root\src\zopen.c"))

$exe = Join-Path $obj 'ugrep.exe'
$objs = Get-ChildItem $obj -Filter *.obj | ForEach-Object { $_.FullName }
Invoke-Checked 'link' (@('/nologo', "/OUT:$exe", '/SUBSYSTEM:CONSOLE', '/OPT:REF', '/OPT:ICF',
                         '/MANIFEST:EMBED', "/MANIFESTINPUT:$root\msvc\include_ugrep\manifest.xml",
                         'shell32.lib', 'advapi32.lib', 'user32.lib') + $objs)

$line = (& $exe --version | Select-Object -First 1)
Write-Output $line
if (-not $line.StartsWith("ugrep $Version ")) { throw "the binary says '$line', expected ugrep $Version" }

$name = "ugrep-$Name-$Platform"
$stage = Join-Path $obj $name
New-Item -ItemType Directory -Force $stage | Out-Null
Copy-Item $exe (Join-Path $stage 'ugrep.exe')
Copy-Item $exe (Join-Path $stage 'ug.exe')
Copy-Item "$root\LICENSE.txt", "$root\README.md", "$root\man\ugrep.1" $stage
$zip = Join-Path $OutDir "$name.zip"
Remove-Item $zip -ErrorAction SilentlyContinue
Compress-Archive -Path $stage -DestinationPath $zip
$sum = (Get-FileHash -Algorithm SHA256 $zip).Hash.ToLower()
# LF, no BOM: the same .sha256 shape as the tar.zst archives
# LF、無 BOM：與 tar.zst 封存的 .sha256 格式相同
[IO.File]::WriteAllText("$zip.sha256", "$sum  $name.zip`n")
Get-Content "$zip.sha256"
