# Windows (x64)

Experimental.

- Output: a PE executable (unsigned, at a fixed address).
- Programs see POSIX, not `<windows.h>`; `long` is 8 bytes and `fork` fails.
- `long double` is the 80-bit type of x86-64 Linux, in 16 bytes (Microsoft's is 8 bytes).
- `__unix__` is defined and `_WIN32` is not.
- The native compiler supports `ftlc run` and `--diff-opt`. A cross compiler can only build the executable.
- No `-S`.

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

Only the first bootstrap needs Linux. Copy `build/x64-windows/ftlc.exe` to the
same path in a Windows checkout, or use the same checkout through WSL.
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

With identical sources and compiler versions, compare the two executables with
`Get-FileHash $cc, .\build\next.exe`. Use a fresh output name when rebuilding a
running compiler. The in-place `upgrade` command is unavailable on Windows.
