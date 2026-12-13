param([Parameter(Mandatory)][string]$Report)
$ErrorActionPreference='Stop'
$metadata=Get-Content -LiteralPath $Report -Raw|ConvertFrom-Json
$hap=Join-Path (Split-Path (Resolve-Path $Report)) $metadata.file
if($metadata.kind -ne 'DEBUG_VERIFIED' -or $metadata.commit -ne (git -C "$PSScriptRoot/.." rev-parse HEAD) -or
   (Get-FileHash -LiteralPath $hap).Hash -ne $metadata.sha256){throw 'Expected verified debug build of current HEAD'}
$tools=& "$PSScriptRoot/discover-sdk.ps1"
if(!$tools.hdc){throw 'HDC unavailable'}
$hdc=$tools.hdc
$items=@(& $hdc list targets|Where-Object {$_ -and $_ -notmatch '^\['})
if($LASTEXITCODE -or $items.Count -ne 1){throw 'Connect exactly one authorized device'}
$output=& $hdc -t $items[0] install $hap
if($LASTEXITCODE -or "$output" -notmatch 'success' -or "$output" -match 'fail|error'){throw 'Install not confirmed'}
Write-Output 'Install confirmed'
$output=& $hdc -t $items[0] shell 'aa start -a EntryAbility -b com.chenyifan.harmonyplay'
if($LASTEXITCODE -or "$output" -notmatch 'success' -or "$output" -match 'fail|error'){throw 'Launch request not confirmed'}
Write-Output 'Launch command acknowledged. Check the foreground Lab screen.'
