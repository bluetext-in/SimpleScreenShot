#!/usr/bin/env bash
# Compile-checks the WinUI app's C# code on a Mac (or Linux), where the real Windows App SDK and Win2D
# packages can't be used. It builds the core and interop libraries, then compiles every app source file
# against WinUiStandIns.cs: simplified copies of the WinUI 3 / Win2D / WinRT APIs the app uses.
#
# It catches typos, wrong argument types, nullability and C# mistakes in the app's own code, in both the
# normal and the Microsoft Store (STORE) variant. It can't prove the real Windows APIs look like the
# stand-ins: the Windows build (GitHub Actions or Visual Studio) is the real check. When the app starts
# using a new WinUI member, add it to WinUiStandIns.cs the way the real API declares it.
#
#   bash windows/tools/MacCompileCheck/check.sh
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
windows="$(cd "$here/../.." && pwd)"
work="${TMPDIR:-/tmp}/sss-compile-check"
mkdir -p "$work"
export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1

echo "Building the core and interop libraries…"
dotnet build "$windows/src/SimpleScreenShot.Platform/SimpleScreenShot.Platform.csproj" -c Debug -o "$work/libs" -nologo -v quiet

# The newest .NET 10 SDK: "10.0.403 [/path/to/sdk]"
sdk_line="$(dotnet --list-sdks | grep '^10\.' | tail -1)"
sdk_version="${sdk_line%% *}"
sdk_root="${sdk_line#*[}"; sdk_root="${sdk_root%]}"
csc="$sdk_root/$sdk_version/Roslyn/bincore/csc.dll"
ref_dir="$(ls -d "$sdk_root"/../packs/Microsoft.NETCore.App.Ref/10.*/ref/net10.0 | tail -1)"
[[ -f "$csc" && -d "$ref_dir" ]] || { echo "Could not find the C# compiler or the .NET 10 reference assemblies." >&2; exit 1; }

cat > "$work/usings.cs" <<'EOF'
global using System;
global using System.Collections.Generic;
global using System.IO;
global using System.Linq;
global using System.Net.Http;
global using System.Threading;
global using System.Threading.Tasks;
EOF

status=0
for variant in default STORE; do
  rsp="$work/app-$variant.rsp"
  {
    echo "-nologo"; echo "-t:library"; echo "-langversion:latest"; echo "-nullable:enable"; echo "-nostdlib"
    echo "-nowarn:CS8625"   # the real WinRT projections aren't nullable-annotated
    echo "-out:$work/app-$variant.dll"
    [[ "$variant" == STORE ]] && echo "-define:STORE"
    for f in "$ref_dir"/*.dll; do echo "-r:\"$f\""; done
    echo "-r:\"$work/libs/SimpleScreenShot.Core.dll\""
    echo "-r:\"$work/libs/SimpleScreenShot.Platform.dll\""
    echo "\"$work/usings.cs\""
    echo "\"$here/WinUiStandIns.cs\""
    find "$windows/src/SimpleScreenShot.App" -name '*.cs' -not -path '*/obj/*' -not -path '*/bin/*' | while read -r f; do echo "\"$f\""; done
  } > "$rsp"
  if dotnet exec "$csc" @"$rsp" > "$work/app-$variant.log" 2>&1; then
    echo "OK    $variant build compiles ($(grep -c 'warning CS' "$work/app-$variant.log" || true) warnings)."
  else
    echo "FAIL  $variant build:"
    grep -E 'error CS' "$work/app-$variant.log" | sed -E "s#^.*/SimpleScreenShot.App/##" | sort -u
    status=1
  fi
done
exit $status
