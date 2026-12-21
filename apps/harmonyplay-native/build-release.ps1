param([string]$Studio='D:\HarmonyPlayTools\DevEco-26.0.1.450')
$ErrorActionPreference='Stop'
$env:RUSTUP_TOOLCHAIN='1.90.0-x86_64-pc-windows-gnu'
$env:JAVA_HOME="$Studio\jbr"
$env:DEVECO_SDK_HOME="$Studio\sdk"
$env:NODE_HOME="$Studio\tools\node"
$env:Path="$env:NODE_HOME;$env:JAVA_HOME\bin;$Studio\tools\ohpm\bin;$Studio\tools\hvigor\bin;$env:Path"
Push-Location $PSScriptRoot
try {
    # Public issuer certificates only. Never obtain controller keys, PINs or pairing files.
    $trust=Join-Path $PSScriptRoot '../../native/hypercar-core/target/hp-trust'
    New-Item -ItemType Directory -Force $trust | Out-Null
    $expected=@{
        'mfi2-accessory-ca.pem'='9ae05b0913c5fa450f53be07417c965b57c276531cbad442c3fee7a0be5a6e5f'
        'mfi3-accessory-ca.pem'='0af9ee0351e9af3e2b281758f099ed7bfdb383cdbde9c9329cd59763a214d6f2'
    }
    foreach($name in $expected.Keys){
        $file=Join-Path $trust $name
        if(!(Test-Path -LiteralPath $file)){
            Invoke-WebRequest "https://raw.githubusercontent.com/fw867/hypercar/7cedbc82472d970ce42202c85f46a423f4e27489/app/src/main/resources/io/github/hypercar/iap2/$name" -OutFile $file
        }
        if((Get-FileHash -LiteralPath $file).Hash -ne $expected[$name]){throw 'Untrusted accessory CA input'}
    }
    cargo build --manifest-path ..\..\native\hypercar-core\Cargo.toml --target aarch64-unknown-linux-ohos --locked --release
    if($LASTEXITCODE){throw 'Rust core build failed'}
    & "$Studio\tools\ohpm\bin\ohpm.bat" install
    if($LASTEXITCODE){throw 'OHPM install failed'}
    & "$env:NODE_HOME\node.exe" "$Studio\tools\hvigor\bin\hvigorw.js" assembleApp --mode project -p product=default -p buildMode=release --no-daemon
    if($LASTEXITCODE){throw 'DevEco assembleApp failed'}
    Get-ChildItem build\outputs\default\*.app | Get-FileHash -Algorithm SHA256
} finally { Pop-Location }
