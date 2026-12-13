param([Parameter(Mandatory)][string]$Source)
$ErrorActionPreference='Stop'
$root=(Resolve-Path $env:TEMP).Path.TrimEnd('\')+[IO.Path]::DirectorySeparatorChar
$Source=(Resolve-Path $Source).Path
if(!$Source.StartsWith($root) -or $Source.Substring($root.Length) -notmatch '^HarmonyPlay-[a-f0-9]{12}\\src$'){throw 'Only isolated build trees supported'}
$profile=Get-Content "$Source/entry/build-profile.json5" -Raw|ConvertFrom-Json
$profile|Add-Member -NotePropertyName buildOption -NotePropertyValue @{
  externalNativeOptions=@{path='./src/main/cpp/CMakeLists.txt';abiFilters=@('arm64-v8a');arguments='';cppFlags=''}
}
$profile|ConvertTo-Json -Depth 10|Set-Content "$Source/entry/build-profile.json5"
Copy-Item -Recurse -LiteralPath "$Source/native/probe" -Destination "$Source/entry/src/main/cpp"
$pkg=Get-Content "$Source/entry/oh-package.json5" -Raw|ConvertFrom-Json
$pkg.dependencies|Add-Member -NotePropertyName 'libhpprobe.so' -NotePropertyValue 'file:./src/main/cpp/types/libhpprobe'
$pkg|ConvertTo-Json -Depth 5|Set-Content "$Source/entry/oh-package.json5"
$test="$Source/entry/src/main/ets/platform/SelfTest.ets"
$nativeCheck=@'
case 'T01':
          check(hp.probe(42)===0x4850002b)
          let rejected=false
          try {hp.probe(-1)} catch {rejected=true}
          check(rejected && hp.probe(42)===0x4850002b)
'@
$body=(Get-Content $test -Raw).Replace("case 'T01':",$nativeCheck)
if(!$body.Contains('hp.probe(42)')){throw 'T01 integration missing'}
@("import hp from 'libhpprobe.so'",$body)|Set-Content $test
