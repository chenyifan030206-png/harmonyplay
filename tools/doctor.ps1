param([string]$Root,[switch]$FullScan)
$ErrorActionPreference='Stop'
$tools=& "$PSScriptRoot/discover-sdk.ps1" -Root $Root -FullScan:$FullScan
function Get-ToolVersion($Path,$Flag) {
  if(!$Path){return 'MISSING'}
  try { $lines=& $Path $Flag 2>&1
    if($LASTEXITCODE){return "ERROR $LASTEXITCODE"}
    return ($lines|Select-Object -First 2|Out-String).Trim()
  } catch {return 'ERROR'}
}
$original=$env:PATH
$oldJava=$env:JAVA_HOME
$oldSdk=$env:DEVECO_SDK_HOME
try {
  if($tools.java){$env:JAVA_HOME=Split-Path (Split-Path $tools.java)}
  if($tools.node){$env:PATH="$(Split-Path $tools.node);$env:PATH"}
  if($tools.sdk){$env:DEVECO_SDK_HOME=$tools.sdk}
  $manifest=@()
  if($tools.sdk){
    foreach($file in Get-ChildItem "$($tools.sdk)\default" -Recurse -Filter '*.json' -File |Where-Object Name -Match '^oh-uni-package.json$|^sdk-pkg.json$'){
      $v=Get-Content $file.FullName -Raw|ConvertFrom-Json
      $manifest+=[pscustomobject]@{part=$v.name;version=$v.version;api=$v.apiVersion;release=$v.releaseType}
    }
    $meta=Join-Path $tools.sdk 'default\sdk-pkg.json'
    if(Test-Path $meta){$manifest+=Get-Content $meta -Raw|ConvertFrom-Json}
  }
  $targets='UNAVAILABLE'
  if($tools.hdc){
    $devices=& $tools.hdc list targets 2>$null
    if(!$LASTEXITCODE){$targets=@($devices|Where-Object {$_ -and $_ -notmatch '^\[Empty\]|^\['}).Count}
  }
  $report=[ordered]@{
    paths=$tools
    studio=if($tools.studio){(Get-Content (Join-Path $tools.root 'product-info.json') -Raw | ConvertFrom-Json).version}else{'MISSING'}
    sdkComponents=$manifest
    apiSupport=if($manifest.Count){@($manifest|Where-Object api|ForEach-Object api|Sort-Object -Unique)}else{'UNKNOWN'}
    expectedVendorRange=if($tools.sdk -and $meta -and (Test-Path $meta)){'4.0.0(10)..'+(Get-Content $meta -Raw|ConvertFrom-Json).data.platformVersion}else{'UNKNOWN'}
    hostNode=Get-ToolVersion $tools.hostNode '-v'
    buildNode=Get-ToolVersion $tools.node '-v'
    jdk=Get-ToolVersion $tools.java '-version'
    ohpm=if($tools.node){Get-ToolVersion $tools.ohpm '-v'}else{'UNAVAILABLE'}
    hvigor=if($tools.node -and $tools.hvigor){(& $tools.node (Join-Path (Split-Path $tools.hvigor) 'hvigorw.js') -v |Out-String).Trim()}else{'UNAVAILABLE'}
    hdc=Get-ToolVersion $tools.hdc '-v'
    hdcTargets=$targets
    signingTool=[bool]$tools.sign
  }
  $report|ConvertTo-Json -Depth 8|Tee-Object -FilePath "$PSScriptRoot/../.private/doctor.json"
} finally {
  $env:PATH=$original
  $env:JAVA_HOME=$oldJava
  $env:DEVECO_SDK_HOME=$oldSdk
}
