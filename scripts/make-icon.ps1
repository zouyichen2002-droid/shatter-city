# Draws the app icon (exe\icon.ico): the character 碎 on the game's orange, with a few chips flying off one corner.
# Each size is drawn on its own so the small ones stay sharp. The result is committed, so this only needs to run again
# when the design changes. Needs a font with 碎 (Microsoft YaHei, standard on Windows).
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$out = Join-Path $PSScriptRoot '..\exe\icon.ico'
$sizes = 16, 24, 32, 48, 64, 128, 256
$pngs = @()
foreach ($n in $sizes) {
  $bmp = New-Object System.Drawing.Bitmap($n, $n, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'; $g.InterpolationMode = 'HighQualityBicubic'
  $g.Clear([System.Drawing.Color]::Transparent)
  # rounded square, orange-red gradient
  $r = [Math]::Max(2, $n * 0.2); $m = [Math]::Max(0.5, $n * 0.02); $w = $n - 2 * $m
  $path = New-Object System.Drawing.Drawing2D.GraphicsPath
  $path.AddArc($m, $m, 2 * $r, 2 * $r, 180, 90); $path.AddArc($m + $w - 2 * $r, $m, 2 * $r, 2 * $r, 270, 90)
  $path.AddArc($m + $w - 2 * $r, $m + $w - 2 * $r, 2 * $r, 2 * $r, 0, 90); $path.AddArc($m, $m + $w - 2 * $r, 2 * $r, 2 * $r, 90, 90)
  $path.CloseFigure()
  $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush((New-Object System.Drawing.PointF(0, 0)), (New-Object System.Drawing.PointF(0, $n)), [System.Drawing.Color]::FromArgb(255, 255, 112, 64), [System.Drawing.Color]::FromArgb(255, 176, 38, 20))
  $g.FillPath($grad, $path)
  # chips flying off the top-right corner (only where there is room for them)
  if ($n -ge 32) {
    $chip = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(235, 255, 236, 214))
    foreach ($c in @(@(0.80, 0.13, 0.075), @(0.69, 0.07, 0.05), @(0.88, 0.27, 0.045))) {
      $s = $n * $c[2]; $g.FillRectangle($chip, [single]($n * $c[0]), [single]($n * $c[1]), [single]$s, [single]$s)
    }
  }
  # the glyph, with a soft dark offset behind it
  $fs = $n * 0.66
  $font = New-Object System.Drawing.Font('Microsoft YaHei', [single]$fs, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
  $sf = New-Object System.Drawing.StringFormat; $sf.Alignment = 'Center'; $sf.LineAlignment = 'Center'
  $box = New-Object System.Drawing.RectangleF(0, [single]($n * 0.03), $n, $n)
  if ($n -ge 24) {
    $sh = New-Object System.Drawing.RectangleF([single]($n * 0.025), [single]($n * 0.055), $n, $n)
    $g.DrawString('碎', $font, (New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(90, 60, 8, 0))), $sh, $sf)
  }
  $g.DrawString('碎', $font, [System.Drawing.Brushes]::White, $box, $sf)
  $g.Dispose()
  $ms = New-Object System.IO.MemoryStream
  if ($n -ge 256) { $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png) }
  else {
    # smaller sizes as classic 32-bit DIBs (header, bottom-up BGRA rows, AND mask), which every icon reader accepts
    $rect = New-Object System.Drawing.Rectangle(0, 0, $n, $n)
    $bd = $bmp.LockBits($rect, 'ReadOnly', [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $px = New-Object byte[] ($n * $n * 4)
    [System.Runtime.InteropServices.Marshal]::Copy($bd.Scan0, $px, 0, $px.Length); $bmp.UnlockBits($bd)
    $maskRow = [int]([Math]::Ceiling($n / 32) * 4)
    $w2 = New-Object System.IO.BinaryWriter($ms)
    $w2.Write([uint32]40); $w2.Write([int32]$n); $w2.Write([int32](2 * $n)); $w2.Write([uint16]1); $w2.Write([uint16]32)
    $w2.Write([uint32]0); $w2.Write([uint32]($n * $n * 4 + $maskRow * $n)); $w2.Write([int32]0); $w2.Write([int32]0); $w2.Write([uint32]0); $w2.Write([uint32]0)
    for ($y = $n - 1; $y -ge 0; $y--) { $w2.Write($px, $y * $n * 4, $n * 4) }
    for ($y = $n - 1; $y -ge 0; $y--) {
      $row = New-Object byte[] $maskRow
      for ($x = 0; $x -lt $n; $x++) { if ($px[($y * $n + $x) * 4 + 3] -eq 0) { $row[$x -shr 3] = $row[$x -shr 3] -bor (0x80 -shr ($x -band 7)) } }
      $w2.Write($row)
    }
    $w2.Flush()
  }
  $bmp.Dispose()
  $pngs += , $ms.ToArray()
}
# .ico container: header, one directory entry per size, then the images (PNG for 256, DIB below)
$fsOut = [System.IO.File]::Create($out); $bw = New-Object System.IO.BinaryWriter($fsOut)
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
  $d = [byte]($sizes[$i] % 256)
  $bw.Write($d); $bw.Write($d); $bw.Write([byte]0); $bw.Write([byte]0)
  $bw.Write([uint16]1); $bw.Write([uint16]32); $bw.Write([uint32]$pngs[$i].Length); $bw.Write([uint32]$offset)
  $offset += $pngs[$i].Length
}
foreach ($p in $pngs) { $bw.Write($p) }
$bw.Close()
"wrote $out ($((Get-Item $out).Length) bytes)"
