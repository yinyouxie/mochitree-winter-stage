param(
    [Parameter(Mandatory)][string]$Source,
    [Parameter(Mandatory)][string]$OutputDirectory
)

Add-Type -AssemblyName System.Drawing
$sourceImage = [Drawing.Image]::FromFile((Resolve-Path -LiteralPath $Source).Path)
$sizes = @(16, 32, 48, 64, 128, 256)
$images = [Collections.Generic.List[byte[]]]::new()
try {
    foreach ($size in $sizes) {
        $image = [Drawing.Bitmap]::new($size, $size, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $graphics = [Drawing.Graphics]::FromImage($image)
        $png = [IO.MemoryStream]::new()
        try {
            $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $graphics.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
            $graphics.DrawImage($sourceImage, [Drawing.Rectangle]::new(0, 0, $size, $size))
            $image.Save($png, [Drawing.Imaging.ImageFormat]::Png)
            $images.Add($png.ToArray())
        } finally { $png.Dispose(); $graphics.Dispose(); $image.Dispose() }
    }
} finally { $sourceImage.Dispose() }

[IO.File]::WriteAllBytes((Join-Path $OutputDirectory 'mochi_icon.png'), $images[$images.Count - 1])
$ico = [IO.BinaryWriter]::new([IO.File]::Create((Join-Path $OutputDirectory 'MochiTree.ico')))
try {
    $ico.Write([uint16]0)
    $ico.Write([uint16]1)
    $ico.Write([uint16]$sizes.Count)
    $offset = 6 + 16 * $sizes.Count
    for ($i = 0; $i -lt $sizes.Count; $i++) {
        $sizeByte = [byte]($sizes[$i] % 256)
        $ico.Write($sizeByte)
        $ico.Write($sizeByte)
        $ico.Write([uint16]0)
        $ico.Write([uint16]1)
        $ico.Write([uint16]32)
        $ico.Write([uint32]$images[$i].Length)
        $ico.Write([uint32]$offset)
        $offset += $images[$i].Length
    }
    foreach ($image in $images) { $ico.Write([byte[]]$image) }
} finally { $ico.Dispose() }
