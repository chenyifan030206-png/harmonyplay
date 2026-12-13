param([Parameter(Mandatory)][string]$Hap,
      [Parameter(Mandatory)][ValidatePattern('^[a-f0-9]{40}$')][string]$Commit,
      [switch]$NativeProbe)
$ErrorActionPreference='Stop'
$zip=[IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $Hap).Path)
function Read-PackageEntry([string]$Name){
  $entries=@($zip.Entries | Where-Object FullName -CEQ $Name)
  if($entries.Count -ne 1){throw "Missing or ambiguous entry: $Name"}
  $reader=[IO.BinaryReader]::new($entries[0].Open())
  try {return ,$reader.ReadBytes($entries[0].Length)} finally {$reader.Dispose()}
}
try {
  $manifest=[Text.Encoding]::UTF8.GetString((Read-PackageEntry 'module.json')) | ConvertFrom-Json
  $app=$manifest.app
  if($app.bundleName -cne 'com.chenyifan.harmonyplay' -or $app.versionName -cne '0.1.1' -or
     $app.versionCode -ne 101 -or $app.compileSdkType -cne 'HarmonyOS' -or
     $app.minAPIVersion -ne 60101024 -or $app.targetAPIVersion -ne 260000026 -or
     $manifest.module.name -cne 'entry' -or $manifest.module.mainElement -cne 'EntryAbility'){
    throw 'Unexpected HarmonyPlay manifest or API range'
  }
  $abc=[Text.Encoding]::ASCII.GetString((Read-PackageEntry 'ets/modules.abc'))
  if(!$abc.Contains($Commit)){throw 'Expected commit missing from compiled ArkTS'}
  $libs=@($zip.Entries.FullName | Where-Object {$_ -like '*.so'} | Sort-Object)
  if($NativeProbe){
    $name='libs/arm64-v8a/libhpprobe.so'
    $elf=Read-PackageEntry $name
    # Little endian ELF64, ET_DYN, EM_AARCH64.
    if($elf.Length -lt 64 -or [BitConverter]::ToString($elf,0,6) -ne '7F-45-4C-46-02-01' -or
       [BitConverter]::ToString($elf,16,4) -ne '03-00-B7-00' -or !$abc.Contains('hpprobe') -or
       $libs -cnotcontains 'libs/arm64-v8a/libc++_shared.so'){throw 'Native probe ABI or packaging mismatch'}
  } elseif($libs.Count){throw 'Unexpected native library in standard HAP'}
  [ordered]@{bundle=$app.bundleName;version=$app.versionName;module=$manifest.module.name;
    sdk=$app.compileSdkVersion;target=$app.targetAPIVersion;minimum=$app.minAPIVersion;
    compiledCommit=$Commit;libraries=$libs} | ConvertTo-Json
} finally {$zip.Dispose()}
