param([string]$Hap)
$ErrorActionPreference='Stop'
Set-Location (Join-Path $PSScriptRoot '..')
function Test-Secret([string]$Name,[byte[]]$Data) {
  if($Name -match '(?i)\.(p12|jks|pem|key|p7b|env)$|(^|/)local\.properties$'){throw "Credential file: $Name"}
  $pattern='github_pat_[a-zA-Z0-9_]{40,}|gh[pousr]_[A-Za-z0-9]{30,}|-----BEGIN [A-Z ]*PRIVATE KEY-----|(?i:Bearer\s+[A-Za-z0-9._-]{30,}|"(?:keyPassword|storePassword|password)"\s*:\s*"[^"]+")'
  $text=[Text.Encoding]::ASCII.GetString($Data).Replace([string][char]0,'')
  if($text -cmatch $pattern){throw "Possible secret: $Name"}
}
if($Hap) {
  $archive=[IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $Hap).Path)
  try {
    foreach($entry in $archive.Entries){
      $stream=$entry.Open()
      $buf=[IO.MemoryStream]::new()
      try {$stream.CopyTo($buf); Test-Secret $entry.FullName $buf.ToArray()}
      finally {$stream.Dispose();$buf.Dispose()}
    }
  } finally {$archive.Dispose()}
} else {
  foreach($path in git -c core.quotePath=false ls-files){
    Test-Secret $path ([IO.File]::ReadAllBytes((Join-Path $PWD $path)))
  }
}
Write-Output 'Secret pattern check passed'
