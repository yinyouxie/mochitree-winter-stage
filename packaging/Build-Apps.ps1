param(
    [ValidateSet('All', 'Android', 'Windows')][string]$Platform = 'All',
    [Parameter(Mandatory)][string]$ToolDirectory,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [string]$AndroidKeystore,
    [string]$AndroidKeyAlias = 'mochitree',
    [string]$JavaHome = $env:JAVA_HOME
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$tools = (Resolve-Path -LiteralPath $ToolDirectory).Path
$output = (New-Item -Force -ItemType Directory -Path $OutputDirectory).FullName
$scratch = (New-Item -ItemType Directory -Path (Join-Path $output ('build-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)))).FullName
$stage = (New-Item -ItemType Directory -Path (Join-Path $scratch 'stage')).FullName
$icons = (New-Item -ItemType Directory -Path (Join-Path $scratch 'icons')).FullName

function Invoke-BuildTool([string]$File, [string[]]$Arguments) {
    $messages = & $File @Arguments
    $messages | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) { throw "$(Split-Path -Leaf $File) exited with $LASTEXITCODE" }
}

function Replace-StageText([string]$Source, [string]$Find, [string]$Replace) {
    if ([regex]::Matches($Source, [regex]::Escape($Find)).Count -ne 1) {
        throw "Expected one occurrence of $Find in the web stage"
    }
    $Source.Replace($Find, $Replace)
}

$utf8 = [Text.UTF8Encoding]::new($false)
$html = [IO.File]::ReadAllText((Join-Path $repo 'index.html')).Replace("`r`n", "`n")
$html = Replace-StageText $html '</head>' ("  <script src=`"./native.js`"></script>`n</head>")
$handsCdn = 'https://cdn.jsdelivr.net/npm/@mediapipe/hands@0.4.1675469240/'
if ([regex]::Matches($html, [regex]::Escape($handsCdn)).Count -ne 2) { throw 'MediaPipe URLs have changed' }
$html = $html.Replace($handsCdn, './hands/')
$html = Replace-StageText $html "window.location.href.split('#')[0]" "'https://yinyouxie.github.io/mochitree-winter-stage/'"
$html = Replace-StageText $html "        if (!latestPosterDataUrl) return;" "        if (!latestPosterDataUrl) return;`n        if (window.saveMochiPostcard?.(latestPosterDataUrl)) return;"
[IO.File]::WriteAllText((Join-Path $stage 'index.html'), $html, $utf8)
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'native.js'), (Join-Path $repo 'scenery') -Destination $stage -Recurse

$hands = (New-Item -ItemType Directory -Path (Join-Path $stage 'hands')).FullName
$handsFiles = @('hands.js', 'hands.binarypb', 'hands_solution_packed_assets.data', 'hands_solution_packed_assets_loader.js',
    'hands_solution_simd_wasm_bin.data', 'hands_solution_simd_wasm_bin.js', 'hands_solution_simd_wasm_bin.wasm',
    'hands_solution_wasm_bin.js', 'hands_solution_wasm_bin.wasm', 'hand_landmark_full.tflite', 'hand_landmark_lite.tflite')
foreach ($asset in $handsFiles) {
    Copy-Item -LiteralPath (Join-Path $tools ('mediapipe-hands/package/' + $asset)) -Destination $hands
}
$licenses = (New-Item -ItemType Directory -Path (Join-Path $stage 'licenses')).FullName
Copy-Item -LiteralPath (Join-Path $tools 'mediapipe-LICENSE.txt') -Destination $licenses
& (Join-Path $PSScriptRoot 'New-AppIcon.ps1') -OutputDirectory $icons

if ($Platform -ne 'Windows') {
    if (!$AndroidKeystore -or !$env:MOCHITREE_ANDROID_SIGN_PASSWORD) {
        throw 'Android builds need an existing keystore and MOCHITREE_ANDROID_SIGN_PASSWORD'
    }
    $key = (Resolve-Path -LiteralPath $AndroidKeystore).Path
    $android = Join-Path $PSScriptRoot 'android'
    $buildTools = Join-Path $tools 'build-tools-36.0.0/android-16'
    $androidJar = Join-Path $tools 'platforms-android-36/android-36-ext19/android.jar'
    $java = Join-Path $JavaHome 'bin/java.exe'
    $javac = Join-Path $JavaHome 'bin/javac.exe'
    $res = (New-Item -ItemType Directory -Path (Join-Path $scratch 'res/drawable-nodpi')).FullName
    Copy-Item -LiteralPath (Join-Path $icons 'mochi_icon.png') -Destination $res
    $resources = Join-Path $scratch 'resources.zip'
    $classes = (New-Item -ItemType Directory -Path (Join-Path $scratch 'classes')).FullName
    $dex = (New-Item -ItemType Directory -Path (Join-Path $scratch 'dex')).FullName
    $unsigned = Join-Path $scratch 'unsigned.apk'
    $aligned = Join-Path $scratch 'aligned.apk'
    $apk = Join-Path $output 'MochiTree-Android.apk'

    Invoke-BuildTool (Join-Path $buildTools 'aapt2.exe') @('compile', '--dir', (Split-Path -Parent $res), '-o', $resources)
    Invoke-BuildTool (Join-Path $buildTools 'aapt2.exe') @('link', '-I', $androidJar, '--manifest', (Join-Path $android 'AndroidManifest.xml'),
        '-o', $unsigned, $resources)
    Invoke-BuildTool $javac @('--release', '8', '-encoding', 'UTF-8', '-classpath', $androidJar, '-d', $classes, (Join-Path $android 'MainActivity.java'))
    $classFiles = @(Get-ChildItem -LiteralPath $classes -Recurse -File -Filter '*.class' | Select-Object -ExpandProperty FullName)
    Invoke-BuildTool $java (@('-cp', (Join-Path $buildTools 'lib/d8.jar'), 'com.android.tools.r8.D8', '--release',
        '--min-api', '26', '--lib', $androidJar, '--output', $dex) + $classFiles)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::Open($unsigned, [IO.Compression.ZipArchiveMode]::Update)
    try {
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, (Join-Path $dex 'classes.dex'), 'classes.dex') | Out-Null
        # Android's AssetManager looks up nested ZIP entries using forward slashes.
        foreach ($asset in Get-ChildItem -LiteralPath $stage -File -Recurse) {
            $relativePath = $asset.FullName.Substring($stage.Length + 1).Replace('\', '/')
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $asset.FullName, "assets/$relativePath") | Out-Null
        }
    } finally { $archive.Dispose() }
    Invoke-BuildTool (Join-Path $buildTools 'zipalign.exe') @('-f', '-P', '16', '4', $unsigned, $aligned)
    $signer = Join-Path $buildTools 'lib/apksigner.jar'
    Invoke-BuildTool $java @('-jar', $signer, 'sign', '--ks', $key, '--ks-key-alias', $AndroidKeyAlias,
        '--ks-pass', 'env:MOCHITREE_ANDROID_SIGN_PASSWORD', '--key-pass', 'env:MOCHITREE_ANDROID_SIGN_PASSWORD', '--out', $apk, $aligned)
    Invoke-BuildTool $java @('-jar', $signer, 'verify', '--verbose', '--print-certs', $apk)
    Invoke-BuildTool (Join-Path $buildTools 'zipalign.exe') @('-c', '-P', '16', '4', $apk)
    Write-Output $apk
}

if ($Platform -ne 'Android') {
    $windows = Join-Path $PSScriptRoot 'windows'
    $payload = (New-Item -ItemType Directory -Path (Join-Path $scratch 'windows')).FullName
    $sdk = Join-Path $tools 'webview2'
    $framework = Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319'
    $core = Join-Path $sdk 'lib/net462/Microsoft.Web.WebView2.Core.dll'
    $forms = Join-Path $sdk 'lib/net462/Microsoft.Web.WebView2.WinForms.dll'
    $loader = Join-Path $sdk 'runtimes/win-x64/native/WebView2Loader.dll'
    $exe = Join-Path $payload 'MochiTree.exe'
    $icon = Join-Path $icons 'MochiTree.ico'
    Invoke-BuildTool (Join-Path $framework 'csc.exe') @('/nologo', '/target:winexe', '/platform:x64', '/optimize+', '/codepage:65001',
        "/reference:$core", "/reference:$forms", '/reference:System.Windows.Forms.dll', '/reference:System.Drawing.dll',
        "/out:$exe", "/win32icon:$icon", ('/win32manifest:' + (Join-Path $windows 'MochiTree.manifest')), (Join-Path $windows 'MochiTree.cs'))
    Copy-Item -LiteralPath $stage -Destination $payload -Recurse
    Copy-Item -LiteralPath $core, $forms, $loader, (Join-Path $windows 'MochiTree.exe.config') -Destination $payload
    $legal = (New-Item -ItemType Directory -Path (Join-Path $payload 'licenses')).FullName
    Copy-Item -LiteralPath (Join-Path $sdk 'LICENSE.txt'), (Join-Path $sdk 'NOTICE.txt') -Destination $legal
    $setup = Join-Path $output 'MochiTree-Windows-x64-Setup.exe'
    $script = Join-Path $windows 'setup.nsi'
    Invoke-BuildTool (Join-Path $tools 'nsis-3.13/makensis.exe') @('/V2', '/INPUTCHARSET', 'UTF8', "/DAPP_DIR=$payload",
        "/DAPP_ICON=$icon", "/DOUTPUT_FILE=$setup", $script)
    Write-Output $setup
}
