$ErrorActionPreference='Stop'
$core=Join-Path $PSScriptRoot '../../../native/hypercar-core'
$work=Join-Path ([IO.Path]::GetTempPath()) ('hp-host-'+[guid]::NewGuid())
New-Item -ItemType Directory -Path "$work/src" | Out-Null
Copy-Item "$core/Cargo.toml","$core/Cargo.lock" -Destination $work
$modules='crypto','srp6a','tlv8','session','h264'
foreach($module in $modules){
    Copy-Item "$core/src/$module.rs" "$work/src/"
    Add-Content -Path "$work/src/lib.rs" -Value "pub mod $module;" -Encoding ascii
}
Copy-Item "$PSScriptRoot/pairing_tests.rs" "$work/src/"
Add-Content -Path "$work/src/session.rs" -Value 'include!("pairing_tests.rs");' -Encoding ascii
cargo test --manifest-path "$work/Cargo.toml" --lib --locked --offline
if($LASTEXITCODE){throw 'Host module tests failed'}
