param([switch]$PrepareOnly)
$ErrorActionPreference='Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$sha=git rev-parse --verify HEAD
if($LASTEXITCODE -or $sha -notmatch '^[a-f0-9]{40}$'){throw 'Git checkout required'}
if((git status --porcelain --untracked-files=normal)){throw 'Build from a clean checkout. Keep signing material outside the repository.'}
New-Item -ItemType Directory -Force dist | Out-Null
$log=Join-Path $PWD 'dist/build.log'
"HarmonyPlay 0.1.0 Lab | $sha" | Set-Content $log
"export const COMMIT_SHA = '$sha'" | Set-Content entry/src/main/ets/Build.ts -Encoding utf8NoBOM
if($PrepareOnly){return}
function Write-BuildLine([string]$Message) {
  $Message | Tee-Object -FilePath $log -Append
}
foreach($tool in 'ohpm','hvigorw','hdc','java','node') {
  $found=Get-Command $tool -ErrorAction SilentlyContinue
  Write-BuildLine "$tool available=$([bool]$found)"
}
if(!(Get-Command hvigorw -ErrorAction SilentlyContinue) -or !(Get-Command ohpm -ErrorAction SilentlyContinue) -or !$env:DEVECO_SDK_HOME){
  Write-BuildLine 'BUILD_BLOCKED: require HarmonyOS SDK (target 26.0.0), DEVECO_SDK_HOME, ohpm and hvigorw on PATH.'
  exit 2
}
# The checkout contains no signingConfig. Keep raw tool output local.
ohpm install 2>&1 | Tee-Object -FilePath $log -Append
if($LASTEXITCODE){exit $LASTEXITCODE}
hvigorw clean --no-daemon 2>&1 | Tee-Object -FilePath $log -Append
if($LASTEXITCODE){exit $LASTEXITCODE}
hvigorw assembleHap --mode module -p product=default -p module=entry@default -p buildMode=debug --no-daemon 2>&1 | Tee-Object -FilePath $log -Append
if($LASTEXITCODE){exit $LASTEXITCODE}
$files=@(Get-ChildItem entry/build -Recurse -Filter '*.hap' | Where-Object FullName -Match '[\\/]outputs[\\/]')
if(!$files.Count){throw 'No HAP outputs found'}
foreach($file in $files){
  & "$PSScriptRoot/scan.ps1" -Hap $file.FullName
  Copy-Item -LiteralPath $file.FullName -Destination dist
  Write-BuildLine "$($file.Name) SHA256=$((Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash)"
}
