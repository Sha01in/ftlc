# Exercise the native Windows driver. Run from PowerShell with the path to ftlc.exe.
param([Parameter(Mandatory)][string]$Compiler)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$Compiler = (Resolve-Path -LiteralPath $Compiler).Path
$root = Join-Path ([IO.Path]::GetTempPath()) ("ftlc test " + [guid]::NewGuid())
$oldTemp, $oldTmp, $oldTmpDir, $oldCache = $env:TEMP, $env:TMP, $env:TMPDIR, $env:FTLC_CACHE_DIR
New-Item -ItemType Directory -Path $root | Out-Null
Push-Location -LiteralPath $root
try {
    $env:TEMP = $env:TMP = $root
    $env:TMPDIR = $root.Replace('\','/')
    $env:FTLC_CACHE_DIR = "$env:TMPDIR/cache"
    foreach ($opt in '-O0', '-O3') {
        & $Compiler run $opt "$PSScriptRoot\member-initializer-access.cpp"
        if ($LASTEXITCODE -ne 0) { throw "Member initializer access failed at $opt" }
    }
    $usage = & $Compiler --help
    if ($LASTEXITCODE -ne 0 -or "$usage" -notmatch 'ftlc run ' -or "$usage" -match 'upgrade |&&') {
        throw 'Inaccurate native usage'
    }
    $helpText = & $Compiler help output
    if ("$helpText" -notmatch 'default: a\.exe' -or "$helpText" -cmatch '\s-S\s') { throw 'Inaccurate Windows help' }
    $envHelp = & $Compiler help env
    if ($LASTEXITCODE -ne 0 -or "$envHelp" -match 'FTLC_UNIT_JOBS' -or
        "$envHelp" -notmatch 'FTLC_RUN_CACHE_MAX' -or "$envHelp" -notmatch 'FTLC_DIFF_TIMEOUT') {
        throw 'Inaccurate Windows environment help'
    }
    @'
#include <stdio.h>
#include <string.h>
int main(int argc, char **argv) {
    if (argc == 3) {
        if (strcmp(argv[2], "--")) return 8;
        printf("%s\n", argv[1]);
        return 0;
    }
    if (argc == 4)
        return strcmp(argv[1], "x\\y") || strcmp(argv[2], "*.c")
            || (strcmp(argv[3], "@literal") && strcmp(argv[3], "--"));
    if (argc != 2) return 7;
    printf("hello %s\n", argv[1]);
#ifdef CHANGE
#ifdef __OPTIMIZE__
    puts("optimized");
#endif
#endif
    return 0;
}
'@ | Set-Content -LiteralPath hello.c -Encoding ascii
    $output = & $Compiler run hello.c -- "two words"
    if ($LASTEXITCODE -ne 0 -or $output -ne 'hello two words') { throw 'ftlc run failed' }

    # These arguments belong to the program even when a matching file exists.
    'expanded' | Set-Content -LiteralPath literal -Encoding ascii
    'run -I . hello.c -- x\y *.c @literal' | Set-Content -LiteralPath run.rsp -Encoding ascii
    & $Compiler '@run.rsp'
    if ($LASTEXITCODE -ne 0) { throw 'Response file changed program arguments' }
    & $Compiler run hello.c 'x\y' '*.c' '--'
    if ($LASTEXITCODE -ne 0) { throw 'A literal -- changed preceding program arguments' }
    New-Item -ItemType Directory -Path folder | Out-Null
    '@loop' | Set-Content -LiteralPath loop -Encoding ascii
    foreach ($arg in '@literal', '@folder', '@loop', '@missing\path') {
        $output = & $Compiler run hello.c $arg '--'
        if ($LASTEXITCODE -ne 0 -or $output -cne $arg) { throw "Program argument changed. $arg" }
    }

    # Additional translation units before -- can come from nested response files.
    'int next(void); int main(void) { return next(); }' | Set-Content -LiteralPath one.c -Encoding ascii
    'int next(void) { return 0; }' | Set-Content -LiteralPath two.c -Encoding ascii
    'two.c' | Set-Content -LiteralPath units.rsp -Encoding ascii
    'run one.c @units.rsp --' | Set-Content -LiteralPath all.rsp -Encoding ascii
    & $Compiler '@all.rsp'
    if ($LASTEXITCODE -ne 0) { throw 'Nested translation unit missing' }
    'two.c --' | Set-Content -LiteralPath units.rsp -Encoding ascii
    'run one.c @units.rsp' | Set-Content -LiteralPath all.rsp -Encoding ascii
    & $Compiler '@all.rsp'
    if ($LASTEXITCODE -ne 0) { throw 'Nested separator missing' }

    'int main(void) { return 0; }' | Set-Content -LiteralPath ok.c -Encoding ascii
    'matched' | Set-Content -LiteralPath obj123 -Encoding ascii
    '-M -MT "obj*" ok.c' | Set-Content -LiteralPath target.rsp -Encoding ascii
    $rule = & $Compiler '@target.rsp'
    if ($LASTEXITCODE -ne 0 -or "$rule" -notmatch '^obj\*:') { throw "Dependency target changed. $rule" }

    # Windows PowerShell 5.1 treats even successful stderr as error records.
    $ErrorActionPreference = 'Continue'
    @'
class Outer { static constexpr unsigned none = ~0u; };
struct Unrelated { unsigned slot = Outer::none; };
int main() { Unrelated item; return int(item.slot); }
'@ | Set-Content -LiteralPath private.cpp -Encoding ascii
    $result = & $Compiler -fsyntax-only private.cpp 2>&1
    if ($LASTEXITCODE -ne 1 -or "$result" -notmatch 'private member') { throw "Expected private access error. $result" }

    # Supply finite input. --diff-opt reads stdin to EOF before comparing.
    'two.c' | Set-Content -LiteralPath units.rsp -Encoding ascii
    '--diff-opt one.c @units.rsp' | Set-Content -LiteralPath all.rsp -Encoding ascii
    $result = '' | & $Compiler '@all.rsp' 2>&1
    if ($LASTEXITCODE -ne 0 -or "$result" -notmatch 'agree .*exit 0') { throw "Missing comparison unit. $result" }
    $result = & $Compiler '@loop' 2>&1
    if ($LASTEXITCODE -eq 0 -or "$result" -notmatch 'too many nested') { throw 'Response loop accepted' }
    $result = '' | & $Compiler --diff-opt hello.c -- "two words" 2>&1
    if ($LASTEXITCODE -ne 0 -or "$result" -notmatch 'agree .*exit 0') { throw "Agreement failed. $result" }
    $result = '' | & $Compiler --diff-opt hello.c -- 'x\y' '*.c' '@literal' 2>&1
    if ($LASTEXITCODE -ne 0 -or "$result" -notmatch 'agree .*exit 0') { throw "Program arguments changed. $result" }
    $result = '' | & $Compiler --diff-opt -DCHANGE hello.c -- "two words" 2>&1
    $ErrorActionPreference = 'Stop'
    if ($LASTEXITCODE -ne 1 -or "$result" -notmatch 'standard output differs') { throw "Difference missed. $result" }

    # A program can exit with 127. A failed CreateProcess is not a program exit.
    'int main(void) { return 127; }' | Set-Content -LiteralPath exit127.c -Encoding ascii
    ('--diff-opt ok.c -- ' + ('x' * 33000)) | Set-Content -LiteralPath big.rsp -Encoding ascii
    $ErrorActionPreference = 'Continue'
    $result = '' | & $Compiler --diff-opt exit127.c 2>&1
    if ($LASTEXITCODE -ne 0 -or "$result" -notmatch 'agree .*exit 127') { throw "Exit 127 rejected. $result" }
    $result = '' | & $Compiler '@big.rsp' 2>&1
    if ($LASTEXITCODE -ne 2 -or "$result" -notmatch 'not compared') { throw "Launch failure missed. $result" }
    $result = '' | & $Compiler --diff-opt -MD ok.c 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Implicit dependencies failed. $result" }
    $result = '' | & $Compiler --diff-opt -MMD -MF requested.d ok.c 2>&1
    $ErrorActionPreference = 'Stop'
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath requested.d)) { throw "Missing dependency output. $result" }
    if (Get-ChildItem -Filter 'ftlc-diff-opt-*') { throw 'Temporary comparison files leaked' }

    # Nested response files, spaces, a non-ASCII component, CRLF, both
    # path separator styles, and literal quote characters in a definition.
    $src = "project $([char]0x6821)"
    New-Item -ItemType Directory -Path $src, 'SDK headers', 'bin.v1' | Out-Null
    '#define CODE 42' | Set-Content -LiteralPath 'SDK headers\value.h' -Encoding ascii
    @'
#include "local.h"
#include <value.h>
#include <stdio.h>
int main(void) { printf("%s %d\n", LABEL, CODE + LOCAL); }
'@ | Set-Content -LiteralPath "$src\main.c" -Encoding ascii
    '#define LOCAL 1' | Set-Content -LiteralPath "$src\local.h" -Encoding ascii
    $utf8 = [Text.UTF8Encoding]::new($true)
    [IO.File]::WriteAllText("$root\$src\opts.rsp", '-I"SDK headers\\" -D "LABEL=\"Palo Alto\\Test\""', $utf8)
    $argsText = '"@' + $src + '\opts.rsp"' + [Environment]::NewLine + '"' + $root + '\' + $src + '\main.c" -o bin.v1\result'
    [IO.File]::WriteAllText("$root\build.rsp", $argsText, $utf8)
    & $Compiler '@build.rsp'
    if ($LASTEXITCODE -ne 0) { throw 'Compilation using @build.rsp failed' }
    $result = & .\bin.v1\result.exe
    if ($LASTEXITCODE -ne 0 -or $result -ne 'Palo Alto\Test 43') { throw "Unexpected @-file output. $result" }
} finally {
    $ErrorActionPreference = 'Stop'
    Pop-Location
    $env:TEMP, $env:TMP, $env:TMPDIR, $env:FTLC_CACHE_DIR = $oldTemp, $oldTmp, $oldTmpDir, $oldCache
    $resolved = (Resolve-Path -LiteralPath $root).Path
    if ($resolved -eq [IO.Path]::GetFullPath($root)) { Remove-Item -LiteralPath $resolved -Recurse -Force }
}
