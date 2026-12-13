param([switch]$PrepareOnly)
$ErrorActionPreference='Stop'
if($PrepareOnly){ & "$PSScriptRoot/build-lab.ps1" -Mode Prepare }
else { & "$PSScriptRoot/build-lab.ps1" -Mode Unsigned }
