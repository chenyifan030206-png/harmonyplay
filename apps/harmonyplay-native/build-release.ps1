param([string]$Studio='D:\HarmonyPlayTools\DevEco-26.0.1.450')
$ErrorActionPreference='Stop'
$env:RUSTUP_TOOLCHAIN='1.90.0-x86_64-pc-windows-gnu'
$env:JAVA_HOME="$Studio\jbr"
$env:DEVECO_SDK_HOME="$Studio\sdk"
$env:NODE_HOME="$Studio\tools\node"
$env:Path="$env:NODE_HOME;$env:JAVA_HOME\bin;$Studio\tools\ohpm\bin;$Studio\tools\hvigor\bin;$env:Path"
Push-Location $PSScriptRoot
try {
    cargo build --manifest-path ..\..\native\hypercar-core\Cargo.toml --target aarch64-unknown-linux-ohos --locked --release
    if($LASTEXITCODE){throw 'Rust core build failed'}
    & "$Studio\tools\ohpm\bin\ohpm.bat" install
    if($LASTEXITCODE){throw 'OHPM install failed'}
    & "$env:NODE_HOME\node.exe" "$Studio\tools\hvigor\bin\hvigorw.js" assembleApp --mode project -p product=default -p buildMode=release --no-daemon
    if($LASTEXITCODE){throw 'DevEco assembleApp failed'}
    Get-ChildItem build\outputs\default\*.app | Get-FileHash -Algorithm SHA256
} finally { Pop-Location }
