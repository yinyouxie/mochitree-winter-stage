param([Parameter(Mandatory)][string]$OutputDirectory)

Add-Type -AssemblyName System.Drawing
$bitmap = [Drawing.Bitmap]::new(256, 256, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
$canvas = [Drawing.Graphics]::FromImage($bitmap)
$canvas.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias

function Draw-Polygon([string]$Color, [int[]]$Vertices) {
    $points = for ($i = 0; $i -lt $Vertices.Length; $i += 2) {
        [Drawing.Point]::new($Vertices[$i], $Vertices[$i + 1])
    }
    $brush = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml($Color))
    try { $canvas.FillPolygon($brush, [Drawing.Point[]]$points) } finally { $brush.Dispose() }
}

function Draw-Dot([string]$Color, [int]$X, [int]$Y, [int]$Size) {
    $brush = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml($Color))
    try { $canvas.FillEllipse($brush, $X, $Y, $Size, $Size) } finally { $brush.Dispose() }
}

try {
    $gradient = [Drawing.Drawing2D.LinearGradientBrush]::new(
        [Drawing.Rectangle]::new(0, 0, 256, 256), [Drawing.Color]::FromArgb(35, 54, 72),
        [Drawing.Color]::FromArgb(12, 18, 31), 58.0)
    try { $canvas.FillEllipse($gradient, 6, 6, 244, 244) } finally { $gradient.Dispose() }
    Draw-Polygon '#c88b55' @(116, 197, 140, 197, 140, 226, 116, 226)
    Draw-Polygon '#1e8f79' @(127, 62, 160, 116, 151, 116, 187, 161, 171, 161, 207, 204, 49, 204, 84, 161,
        68, 161, 104, 116, 95, 116)
    Draw-Polygon '#b0e8da' @(95, 116, 160, 116, 148, 108, 108, 109)
    Draw-Polygon '#e3f3f4' @(68, 161, 187, 161, 172, 151, 157, 155, 128, 151, 106, 156, 85, 153)
    Draw-Polygon '#dff5f1' @(49, 204, 207, 204, 188, 193, 167, 198, 141, 195, 111, 198, 84, 194, 59, 199)
    Draw-Polygon '#ffdc78' @(128, 26, 134, 40, 150, 41, 138, 51, 142, 67, 128, 58, 114, 67, 118, 51, 106, 41, 122, 40)
    Draw-Dot '#f5cf76' 117 121 16
    Draw-Dot '#f2a976' 94 169 16
    Draw-Dot '#f5cf76' 146 173 17
    foreach ($dot in @(@(49,77,6), @(185,93,6), @(48,142,5), @(199,152,7), @(174,59,5))) {
        Draw-Dot '#d9f0fb' $dot[0] $dot[1] $dot[2]
    }
    $png = Join-Path $OutputDirectory 'mochi_icon.png'
    $bitmap.Save($png, [Drawing.Imaging.ImageFormat]::Png)
    $pixels = [IO.File]::ReadAllBytes($png)
    $writer = [IO.BinaryWriter]::new([IO.File]::Create((Join-Path $OutputDirectory 'MochiTree.ico')))
    try {
        $writer.Write([uint16]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]1)
        $writer.Write([uint32]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]32)
        $writer.Write([uint32]$pixels.Length)
        $writer.Write([uint32]22)
        $writer.Write($pixels)
    } finally { $writer.Dispose() }
} finally {
    $canvas.Dispose()
    $bitmap.Dispose()
}
