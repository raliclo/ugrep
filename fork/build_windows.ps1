# =====================================================================
#  fork/build_windows.ps1 -Arch x64|arm64 -Platform PLAT -Version X.Y.Z -OutDir DIR [-Name N]
#
#  Build and package ugrep with MSVC, inside a developer environment for
#  -Arch (the workflow sets one up). -Version is upstream's X.Y.Z, as src/
#  says it; -Name (default -Version), e.g. 7.8.5-fork.1, names the archive and
#  is what --version prints. Writes
#  DIR/ugrep-NAME-PLAT.zip and its .sha256.
#  在 -Arch 的 MSVC 開發環境中（workflow 會先準備好）建置並打包 ugrep。
#  -Version 是上游的 X.Y.Z（src/ 中所寫）；-Name（預設同 -Version），例如 7.8.5-fork.1，
#  用來命名封存，也是 --version 印出的版本。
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
#  PCRE2, as upstream's own Windows release has it: -P, and back-references
#  in grep mode, which no DFA can match. The release tarball is pinned by
#  sha256 and built here with CMake as a static library with JIT and the
#  static runtime (/MT, as below). No compressed-file search: that needs
#  more libraries, as with upstream's Base configuration.
#  SIMD 依上游 configure 的選法：x64 全面 SSE2，並以 HAVE_AVX512BW 讓 AVX2 與 AVX-512 單元
#  各自以該指令集編譯、執行時挑選；arm64 用 HAVE_NEON。
#  PCRE2，與上游自己的 Windows release 相同：-P，以及 grep 模式的回溯參照（DFA 無法比對）。
#  release tarball 以 sha256 釘住，在此以 CMake 建成帶 JIT、靜態執行階段（/MT，同下）的靜態
#  函式庫。不搜尋壓縮檔：那需要更多函式庫，與上游的 Base 組態相同。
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

# PCRE2: download, check, build, install into fork-obj\pcre2.
# Windows' own tar (bsdtar) reads .tar.bz2; Git's GNU tar, which may come
# first on PATH, does not take C:\ paths.
# PCRE2：下載、核對、建置，安裝到 fork-obj\pcre2。Windows 自帶的 tar（bsdtar）能讀
# .tar.bz2；PATH 上可能排在前面的 Git 版 GNU tar 不接受 C:\ 路徑。
# The release and its sha256 are fork/pcre2.sha256's, shared with build_unix.sh.
# release 與其 sha256 取自 fork/pcre2.sha256，與 build_unix.sh 共用。
$pin = (Get-Content (Join-Path $root 'fork\pcre2.sha256') -TotalCount 1) -split '\s+'
$pcre2Sha256 = $pin[0]
if ($pin[1] -notmatch '^pcre2-(.+)\.tar\.bz2$') { throw "fork/pcre2.sha256: unexpected name $($pin[1])" }
$pcre2Version = $Matches[1]
$pcre2Tar = Join-Path $obj "pcre2-$pcre2Version.tar.bz2"
Invoke-WebRequest -UseBasicParsing -OutFile $pcre2Tar `
    -Uri "https://github.com/PCRE2Project/pcre2/releases/download/pcre2-$pcre2Version/pcre2-$pcre2Version.tar.bz2"
$got = (Get-FileHash -Algorithm SHA256 $pcre2Tar).Hash.ToLower()
if ($got -ne $pcre2Sha256) { throw "pcre2-$pcre2Version.tar.bz2: sha256 $got, expected $pcre2Sha256" }
Invoke-Checked "$env:SystemRoot\System32\tar.exe" @('-xjf', $pcre2Tar, '-C', $obj)
$pcre2 = Join-Path $obj 'pcre2'
Invoke-Checked 'cmake' @('-S', (Join-Path $obj "pcre2-$pcre2Version"), '-B', (Join-Path $obj 'pcre2-build'),
                         '-G', 'NMake Makefiles', '-DCMAKE_BUILD_TYPE=Release',
                         '-DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded',
                         '-DBUILD_SHARED_LIBS=OFF', '-DBUILD_STATIC_LIBS=ON',
                         '-DPCRE2_SUPPORT_JIT=ON', '-DPCRE2_SUPPORT_UNICODE=ON',
                         '-DPCRE2_BUILD_PCRE2GREP=OFF', '-DPCRE2_BUILD_TESTS=OFF',
                         "-DCMAKE_INSTALL_PREFIX=$pcre2")
Invoke-Checked 'cmake' @('--build', (Join-Path $obj 'pcre2-build'))
Invoke-Checked 'cmake' @('--install', (Join-Path $obj 'pcre2-build'))
$pcre2Lib = Join-Path $pcre2 'lib\pcre2-8-static.lib'
if (-not (Test-Path $pcre2Lib)) { throw "PCRE2 built no $pcre2Lib" }

$lib = 'convert debug error input matcher matcher_avx2 matcher_avx512bw pattern posix simd simd_avx2 simd_avx512bw unicode utf8 block_scripts language_scripts letter_scripts letter_case composer'.Split(' ')
$src = 'ugrep cnf glob output query screen stats vkey'.Split(' ')

$common = @('/nologo', '/c', '/O2', '/EHsc', '/std:c++17', '/MT', '/W1', '/utf-8',
            '/DNDEBUG', '/D_CONSOLE', '/DWITH_NO_INDENT', '/DWITH_COLOR',
            '/D_CRT_SECURE_NO_WARNINGS', '/D_CRT_NONSTDC_NO_WARNINGS',
            '/DHAVE_PCRE2', '/DPCRE2_STATIC', "/I$pcre2\include",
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
# --version says NAME (7.8.5-fork.7), as in build_unix.sh: this build's copy
# of ugrep.hpp gets it, and the original goes back once src/ is compiled.
# --version 印出 NAME（7.8.5-fork.7），與 build_unix.sh 相同：本次建置的 ugrep.hpp 寫入它，
# src/ 編譯完就放回原檔。
$hpp = "$root\src\ugrep.hpp"
$hppOrig = Join-Path $obj 'ugrep.hpp.orig'
$define = "#define UGREP_VERSION `"$Version`""
if ($Name -ne $Version) {
    $text = [IO.File]::ReadAllText($hpp)
    if (([regex]::Matches($text, [regex]::Escape($define))).Count -ne 1) { throw "$hpp has no single $define" }
    Copy-Item $hpp $hppOrig
    [IO.File]::WriteAllText($hpp, $text.Replace($define, "#define UGREP_VERSION `"$Name`""), (New-Object Text.UTF8Encoding($false)))
}
try {
    foreach ($f in $src) { Compile "$root\src\$f.cpp" @() }
} finally {
    if (Test-Path $hppOrig) { Copy-Item -Force $hppOrig $hpp }
}
# zopen.c is C, not C++.
# zopen.c 是 C，不是 C++。
Invoke-Checked 'cl' (@('/nologo', '/c', '/O2', '/MT', '/TC', '/DNDEBUG', '/D_CRT_SECURE_NO_WARNINGS',
                       "/Fo$obj\zopen.obj", "$root\src\zopen.c"))

$exe = Join-Path $obj 'ugrep.exe'
$objs = Get-ChildItem $obj -Filter *.obj | ForEach-Object { $_.FullName }
Invoke-Checked 'link' (@('/nologo', "/OUT:$exe", '/SUBSYSTEM:CONSOLE', '/OPT:REF', '/OPT:ICF',
                         '/MANIFEST:EMBED', "/MANIFESTINPUT:$root\msvc\include_ugrep\manifest.xml",
                         'shell32.lib', 'advapi32.lib', 'user32.lib', $pcre2Lib) + $objs)

$line = (& $exe --version | Select-Object -First 1)
Write-Output $line
if (-not $line.StartsWith("ugrep $Name ")) { throw "the binary says '$line', expected ugrep $Name" }
# PCRE2 must be in, and must answer: -P, and a grep-mode back-reference.
# PCRE2 必須在裡面，而且要能回答：-P，以及 grep 模式的回溯參照。
if ($line -notmatch '-P:pcre2') { throw "the binary says '$line', expected -P:pcre2" }
$probe = Join-Path $obj 'probe.txt'
[IO.File]::WriteAllText($probe, "abab`nabba`nx1y`n")
function Expect-Count([string]$want, [string[]]$argv) {
    $got = (& $exe @argv $probe | Select-Object -First 1)
    if ("$got" -ne $want) { throw "ugrep $($argv -join ' '): $got, expected $want" }
}
Expect-Count '1' @('-P', '-c', '\d')
Expect-Count '1' @('--grep', '-G', '-c', '\(ab\)\1')
Expect-Count '1' @('--grep', '-E', '-c', '(b)\1')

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
