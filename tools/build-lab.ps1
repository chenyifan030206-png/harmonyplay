param([ValidateSet('Check','Prepare','Baseline','Unsigned','Debug')][string]$Mode='Unsigned',
      [string]$Root,[string]$Baseline,[switch]$Install,[switch]$NativeProbe)
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot
Set-Location $repo
if($Mode -eq 'Check'){& "$PSScriptRoot/doctor.ps1" -Root $Root;return}
$sha=git rev-parse --verify HEAD
if($LASTEXITCODE -or $sha -notmatch '^[a-f0-9]{40}$'){throw 'Git checkout required'}
if($NativeProbe -and $Mode -notin 'Unsigned','Debug'){throw 'Use Unsigned or Debug for the native variant'}
if($Install -and $Mode -ne 'Debug'){throw 'Only verified debug builds can be installed'}
if($Mode -ne 'Baseline' -and (git status --porcelain --untracked-files=normal)){throw 'Build from a clean Git checkout'}
$stamp="export const COMMIT_SHA = '$sha'"
if($Mode -ne 'Baseline'){$stamp|Set-Content entry/src/main/ets/Build.ts -Encoding utf8NoBOM}
if($Mode -eq 'Prepare'){return}
$run=Join-Path $repo ("dist/"+$Mode+"-"+(Get-Date -Format yyyyMMdd-HHmmssfff))
New-Item -ItemType Directory -Path $run|Out-Null
$log=Join-Path $run 'build.log'
"0.1.1 | $Mode | $sha" | Set-Content $log
Write-Output $log
$tools=& "$PSScriptRoot/discover-sdk.ps1" -Root $Root
$missing=@('ohpm','hvigor','java','sdk','node')|Where-Object {!$tools.$_}
if($missing){
  "BUILD_BLOCKED: missing $($missing -join ', '); compiler not started" | Tee-Object -FilePath $log -Append
  exit 2
}
if($Mode -eq 'Debug' -and !$tools.sign){throw 'Official signing verifier unavailable'}
$oldPath=$env:PATH
$oldSpec=$env:ComSpec
$oldNodeHome=$env:NODE_HOME
$hvigorJs=Join-Path (Split-Path $tools.hvigor) 'hvigorw.js'
$oldSdk=$env:DEVECO_SDK_HOME
$oldJava=$env:JAVA_HOME
function Invoke-BuildStep([string]$Command,[string[]]$Arguments) {
  if($Command -eq $tools.hvigor -and (Test-Path $hvigorJs)){
    $output=& $tools.node $hvigorJs @Arguments 2>&1
  } else {
    $output=& $Command @Arguments 2>&1
  }
  $code=$LASTEXITCODE
  $output|Out-File -FilePath $log -Append
  if($code){throw "Build step failed ($code). See private log"}
}
try {
  $env:JAVA_HOME=Split-Path (Split-Path $tools.java)
  $env:DEVECO_SDK_HOME=$tools.sdk
  # Node worker environments are case sensitive. Use the OS shell's full path for es2abc.
  $env:NODE_HOME=Split-Path $tools.node
  Remove-Item Env:Path,Env:ComSpec -ErrorAction SilentlyContinue
  $env:comspec="$env:SystemRoot\System32\cmd.exe"
  $env:PATH="$(Split-Path $tools.node);$(Split-Path $tools.java);$(Split-Path $tools.ohpm);$(Split-Path $tools.hvigor);$oldPath"
  $work=Join-Path $env:TEMP ('HarmonyPlay-'+[guid]::NewGuid().ToString('N').Substring(0,12))
  $src=Join-Path $work 'src'
  if($Mode -eq 'Baseline'){
    if(!$Baseline){throw 'Provide -Baseline with a fresh official Empty Ability project directory'}
    $src=(Resolve-Path -LiteralPath $Baseline).Path
    if($src -eq $repo -or !(Test-Path "$src/entry/src/main/module.json5")){throw 'Invalid official sample path'}
    if((Get-Content "$src/build-profile.json5" -Raw) -notmatch '26\.0\.0'){throw 'Expected target 26.0.0'}
  } else {
    git archive --format=zip "--output=$run/source.zip" $sha
    if($LASTEXITCODE){throw 'git archive failed'}
    New-Item -ItemType Directory -Path $work|Out-Null
    Expand-Archive -LiteralPath "$run/source.zip" -DestinationPath $src
    $src | Set-Content "$run/workspace.txt"
    $stamp|Set-Content "$src/entry/src/main/ets/Build.ts" -Encoding utf8NoBOM
    if($NativeProbe){
      if(!$tools.ndk){throw 'HarmonyOS NDK unavailable'}
      & "$PSScriptRoot/enable-native-probe.ps1" -Source $src
    }
    if($Mode -eq 'Debug'){
      # Only import local signing settings, never unrelated product changes.
      $localProfile=Get-Content -Raw "$repo/.private/debug-signing.json"|ConvertFrom-Json
      $cfg=Get-Content "$src/build-profile.json5" -Raw|ConvertFrom-Json
      if(!$localProfile.name -or !$localProfile.material.profile){throw 'Missing DevEco debug signing configuration'}
      $cfg.app.signingConfigs=@($localProfile)
      $cfg.app.products[0]|Add-Member -NotePropertyName signingConfig -NotePropertyValue $localProfile.name
      $cfg|ConvertTo-Json -Depth 16|Set-Content "$src/build-profile.json5"
    }
  }
  Set-Location -LiteralPath $src
  Invoke-BuildStep $tools.ohpm @('install')
  Invoke-BuildStep $tools.hvigor @('clean','--no-daemon')
  if(Get-ChildItem entry/build -Filter *.hap -Recurse -File -ErrorAction SilentlyContinue){throw 'Stale outputs survived clean'}
  Invoke-BuildStep $tools.hvigor @('assembleHap','--mode','module','-p','product=default','-p','module=entry@default','-p','buildMode=debug','--no-daemon')
  $suffix=if($Mode -eq 'Debug'){'-signed.hap'}else{'-unsigned.hap'}
  $files=@(Get-ChildItem entry/build -Recurse -File -Filter "*$suffix"|Where-Object FullName -Match '[\\/]outputs[\\/]')
  if($files.Count -ne 1){throw 'Missing or ambiguous HAP output'}
  $hap=$files[0]
  & "$PSScriptRoot/scan.ps1" -Hap $hap.FullName
  if($Mode -ne 'Baseline'){
    & "$PSScriptRoot/verify-lab.ps1" -Hap $hap.FullName -Commit $sha -NativeProbe:$NativeProbe |
      Tee-Object -FilePath "$run/package.json" | Tee-Object -FilePath $log -Append
  }
  $kind=if($Mode -eq 'Baseline'){'BASELINE'}else{'UNSIGNED'}
  if($Mode -eq 'Debug'){
    $verify=& $tools.java -jar $tools.sign verify-app -inFile $hap.FullName -outCertChain "$run/local-chain.cer" -outProfile "$run/local-profile.p7b" 2>&1
    if($LASTEXITCODE -or !(Test-Path "$run/local-chain.cer") -or !(Test-Path "$run/local-profile.p7b")){throw 'Signature not verified'}
    $kind='DEBUG_VERIFIED'
  }
  Copy-Item -LiteralPath $hap.FullName -Destination $run
  $report=Join-Path $run 'report.json'
  [ordered]@{kind=$kind;nativeProbe=[bool]$NativeProbe;commit=if($Mode -ne 'Baseline'){$sha}else{$null};file=$hap.Name;sha256=(Get-FileHash $hap.FullName).Hash} |
    ConvertTo-Json | Tee-Object -FilePath $report | Tee-Object -FilePath $log -Append
  if($Install){& "$PSScriptRoot/install-lab.ps1" -Report $report}
} finally {
  Set-Location $repo
  if($Mode -eq 'Debug' -and $src -and (Test-Path "$src/build-profile.json5")){
    Copy-Item -LiteralPath "$repo/build-profile.json5" -Destination "$src/build-profile.json5" -Force
  }
  Remove-Item Env:PATH,Env:comspec -ErrorAction SilentlyContinue
  $env:Path=$oldPath
  $env:ComSpec=$oldSpec
  $env:NODE_HOME=$oldNodeHome
  $env:JAVA_HOME=$oldJava
  $env:DEVECO_SDK_HOME=$oldSdk
}
