param([Parameter(Mandatory)][string]$Declarations,[Parameter(Mandatory)][string]$Tsc)
$ErrorActionPreference='Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$src=(Resolve-Path entry/src/main/ets).Path
$check=Join-Path $PWD 'dist/declarations'
$decl=(Resolve-Path $Declarations).Path.Replace('\','/')
$compiler=(Resolve-Path $Tsc).Path
if(!(Test-Path $src/Build.ts)){throw 'Run tools/build.ps1 -PrepareOnly first'}
Get-ChildItem $src -Recurse -File|Where-Object DirectoryName -NotMatch 'pages$'|ForEach-Object {
  $path=$_.FullName.Replace($src,$check) -replace '\.ets$','.ts'
  [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))|Out-Null
  Copy-Item -LiteralPath $_.FullName -Destination $path -Force
}
'type int=number;type long=number;type double=number;type float=number;type byte=number;'|Set-Content "$check/types.d.ts"
@{
  compilerOptions=@{
    strict=$true
    target='ES2021'
    module='commonjs'
    noEmit=$true
    skipLibCheck=$true
    baseUrl=$decl
    paths=@{'*'=@('api/*','kits/*')}
  }
  include=@('**/*.ts')
} | ConvertTo-Json -Depth 6 | Set-Content "$check/tsconfig.json"
node $compiler -p "$check/tsconfig.json"
if($LASTEXITCODE){exit $LASTEXITCODE}
Write-Output 'Host TypeScript declaration check OK (excludes ArkUI DSL and Hvigor).'
