# Windows (x64)

Experimental.

- Output: a PE executable (unsigned, at a fixed address).
- `dlopen` and `dlsym` open DLLs ([shared-libraries.md](../shared-libraries.md)).
- Programs see POSIX, not `<windows.h>`; `long` is 8 bytes and `fork` fails.
- `long double` is the 80-bit type of x86-64 Linux, in 16 bytes (Microsoft's is 8 bytes).
- `__unix__` is defined and `_WIN32` is not.
- The native compiler supports `ftlc run` and `--diff-opt`. A cross compiler can only build the executable.
- No `-S`.

## Start with the Windows release

FTLC has shipped an experimental Windows compiler since 0.4.27. To build this
branch in a fresh Windows checkout, download `ftlc-x64-windows` from the
[0.6.3 release](https://github.com/rysana-os/ftlc/releases/tag/0.6.3) and save it
as `build/x64-windows/ftlc.exe`. Verify it from the root of the checkout.

```powershell
$file = '.\build\x64-windows\ftlc.exe'
$line = Select-String -LiteralPath checksums.txt -Pattern '  ftlc-x64-windows$'
if (!$line -or (Get-FileHash -LiteralPath $file).Hash -ne $line.Line.Split(' ')[0]) {
    throw 'Windows release checksum mismatch'
}
```

Continue with [Rebuild on Windows](#rebuild-on-windows). The checksums in
`checksums.txt` describe upstream release binaries. The rebuilt compiler
includes this branch's fixes and reports the same version as the release.

## Bootstrap from Linux

Start from a clean checkout with LF line endings and a working x86-64 Linux `ftlc`
of the same release. Run this in Bash (WSL also works) at the repository root.
The first compiler runs on Linux and emits Windows executables. The second runs
on Windows.

```bash
set -e
gen=build/gen/x64-windows
mkdir -p "$gen" build/x64-windows
flags=(-std=c++23 -O3 -DFTL_ARCH_X64 -DFTL_OS_WINDOWS -Isrc -I"$gen")
ftlc -std=c++23 -O3 src/tools/mkembed.cpp -o build/mkembed
build/mkembed src "$gen" x64-windows
ftlc "${flags[@]}" src/tools/mkimage.cpp -o build/mkimage-x64-windows
build/mkimage-x64-windows "$gen/libimage.bin" "$gen/libimage_embed.cpp"
ftlc "${flags[@]}" src/unity.cpp -static -o build/cross-x64-windows
build/cross-x64-windows "${flags[@]}" src/unity.cpp -o build/x64-windows/ftlc.exe
```

## Rebuild on Windows

Start with the verified release above or the cross-built compiler at
`build/x64-windows/ftlc.exe`. WSL and Windows can share the same checkout.
Keep the sources under `src/` in LF format. The repository's `.gitattributes`
sets this for fresh Git checkouts. CRLF conversion changes the bytes used by
`mkembed` and can cause a `lib_source_hash` mismatch when building the library.
In PowerShell at the repository root, build a second copy and test it.

```powershell
$cc = '.\build\x64-windows\ftlc.exe'
$gen = 'build/gen/native'
New-Item -ItemType Directory -Force $gen | Out-Null
$flags = @('-std=c++23', '-O3', '-DFTL_ARCH_X64', '-DFTL_OS_WINDOWS', '-Isrc', "-I$gen")
& $cc -std=c++23 -O3 src/tools/mkembed.cpp -o build/mkembed.exe
if ($LASTEXITCODE) { throw "Failed to compile mkembed" }
& .\build\mkembed.exe src $gen x64-windows
if ($LASTEXITCODE) { throw "Failed to embed runtime" }
& $cc @flags src/tools/mkimage.cpp -o build/mkimage.exe
if ($LASTEXITCODE) { throw "Failed to compile mkimage" }
& .\build\mkimage.exe "$gen/libimage.bin" "$gen/libimage_embed.cpp"
if ($LASTEXITCODE) { throw "Failed to build library image" }
& $cc @flags src/unity.cpp -o build/next.exe
if ($LASTEXITCODE) { throw "Failed to build compiler" }
& .\build\next.exe --version
if ($LASTEXITCODE) { throw "Failed to run compiler" }
& .\tests\windows.ps1 .\build\next.exe
```

To verify reproducibility, repeat the build using `build/next.exe` as the
compiler and `build/again.exe` as the output. Compare the builds with
`Get-FileHash .\build\next.exe, .\build\again.exe`. The in-place `upgrade`
command is unavailable on Windows.
