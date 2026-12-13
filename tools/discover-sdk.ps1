param([string]$Root,[switch]$FullScan)
$ErrorActionPreference='Stop'
$base=Split-Path $PSScriptRoot
$local=Join-Path $base '.private'
New-Item -ItemType Directory -Path $local -Force | Out-Null
$config=Join-Path $local 'toolchain.json'
$previous=if(Test-Path $config){Get-Content -Raw $config|ConvertFrom-Json}
function Find-ToolPath($Paths){
  foreach($p in $Paths){if($p -and (Test-Path -LiteralPath $p -PathType Leaf)){return (Get-Item -LiteralPath $p).FullName}}
}
$roots=@($Root,$env:DEVECO_STUDIO,$env:DEVECO_HOME,$previous.root)
if($env:DEVECO_SDK_HOME){$roots+=Split-Path $env:DEVECO_SDK_HOME}
$roots+=Get-ItemProperty -Path 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*','HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue|Where-Object DisplayName -Match 'DevEco'|ForEach-Object InstallLocation
$roots+=Get-ChildItem 'D:\HarmonyPlayTools' -Directory -Filter 'DevEco-*' -ErrorAction SilentlyContinue|ForEach-Object FullName
$folders=@("$env:LOCALAPPDATA\Huawei","$env:USERPROFILE\Downloads","$env:USERPROFILE\Desktop","$env:LOCALAPPDATA\Programs")
foreach($vol in Get-PSDrive -PSProvider FileSystem|Where-Object Name -Match '^[A-Z]$'){
  $folders+=@("$($vol.Root)Program Files\Huawei","$($vol.Root)Program Files","$($vol.Root)Huawei",$vol.Root)
}
foreach($dir in $folders){
  $roots+=Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue |Where-Object Name -Match 'DevEco|command.?line.?tools'|ForEach-Object FullName
}
$candidates=@(Get-Command hvigorw.bat,hvigorw.cmd -ErrorAction SilentlyContinue|ForEach-Object Source)
if($FullScan){
  $candidates+=Get-PSDrive -PSProvider FileSystem|Where-Object Name -Match '^[A-Z]$'|ForEach-Object {
    Get-ChildItem -LiteralPath $_.Root -Filter hvigorw.bat -File -Force -Recurse -ErrorAction SilentlyContinue |
      Where-Object FullName -NotMatch '\\\$Recycle.Bin\\'|ForEach-Object FullName
  }
}
foreach($file in $candidates){
  $dir=Split-Path $file
  for($i=0;$i -lt 4 -and $dir;$i++){ $roots+=$dir; $dir=Split-Path $dir }
}
$hostNode=(Get-Command node.exe -ErrorAction SilentlyContinue).Source
$result=[ordered]@{root=$null;hostNode=$hostNode;toolset=$null;sdk=$null;node=$null;java=$null;ohpm=$null;hvigor=$null;hdc=$null;sign=$null;ndk=$null;studio=$null}
foreach($p in $roots|Where-Object {$_ -and (Test-Path -LiteralPath $_ -PathType Container)}|Select-Object -Unique){
  $p=(Get-Item -LiteralPath $p).FullName
  $hv=Find-ToolPath @("$p\tools\hvigor\bin\hvigorw.bat","$p\hvigor\bin\hvigorw.bat","$p\bin\hvigorw.bat")
  if(!$hv){continue}
  $sdk=if(Test-Path "$p\sdk"){ "$p\sdk" }else{$env:DEVECO_SDK_HOME}
  if(!$sdk -or !(Test-Path "$sdk\default")){continue}
  $result.root=$p
  $result.sdk=$sdk
  $result.hvigor=$hv
  $result.studio=Find-ToolPath @("$p\bin\devecostudio64.exe","$p\bin\studio64.exe")
  $result.toolset=if($result.studio){'DevEco Studio'}else{'Command Line Tools'}
  $result.ohpm=Find-ToolPath @("$p\tools\ohpm\bin\ohpm.bat","$p\ohpm\bin\ohpm.bat","$p\bin\ohpm.bat")
  $result.node=Find-ToolPath @("$p\tools\node\node.exe","$p\node\bin\node.exe","$p\node\node.exe",$env:HP_BUILD_NODE)
  $result.hdc=Find-ToolPath @("$sdk\default\HarmonyOS\toolchains\hdc.exe","$sdk\default\openharmony\toolchains\hdc.exe")
  $result.sign=Find-ToolPath @("$sdk\default\openharmony\toolchains\lib\hap-sign-tool.jar","$sdk\default\HarmonyOS\toolchains\lib\hap-sign-tool.jar")
  $result.ndk=Find-ToolPath @("$sdk\default\openharmony\native\build\cmake\ohos.toolchain.cmake")
  break
}
$result.java=Find-ToolPath @("$($result.root)\jbr\bin\java.exe","$($result.root)\jdk\bin\java.exe","$env:JAVA_HOME\bin\java.exe",$previous.java,(Get-Command java.exe -ErrorAction SilentlyContinue).Source)
$result|ConvertTo-Json|Set-Content $config
[pscustomobject]$result
