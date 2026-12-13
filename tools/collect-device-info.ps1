$ErrorActionPreference='Stop'
$tools=& "$PSScriptRoot/discover-sdk.ps1"
if(!$tools.hdc){throw 'HDC unavailable'}
$hdc=$tools.hdc
$items=@(& $hdc list targets|Where-Object {$_ -and $_ -notmatch '^\['})
if($LASTEXITCODE -or $items.Count -ne 1){throw 'Connect exactly one authorized test device'}
$api=& $hdc -t $items[0] shell param get const.ohos.apiversion
if($LASTEXITCODE -or "$api".Trim() -notmatch '^[0-9.]{1,14}$'){throw 'Unable to verify API'}
[pscustomobject]@{authorizedTargets=1;api="$api".Trim()}|ConvertTo-Json
