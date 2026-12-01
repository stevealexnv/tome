# Renders Tome's icons from the SVGs next to this script, with Edge
# (headless) for the drawing and System.Drawing for the smaller sizes:
#   tome.svg      -> windows\runner\resources\app_icon.ico (app, taskbar, installer)
#                    and tools\icon\tome.png (1024 px, for anything else)
#   tome_tray.svg -> assets\tray\tray_icon.ico and assets\tray\tray_icon.png
# Run from the repo root: powershell -ExecutionPolicy Bypass -File tools\icon\make_icons.ps1
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Resolve-Path (Join-Path $here '..\..')
$edge = @(
  "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
  "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $edge) { throw 'Microsoft Edge not found: it renders the SVGs.' }

$tmp = Join-Path ([IO.Path]::GetTempPath()) ('tome_icon_' + [Guid]::NewGuid())
New-Item -ItemType Directory $tmp | Out-Null

# One big transparent render of an SVG.
function Render-Svg([string]$svg, [int]$size) {
  $out = Join-Path $tmp ([IO.Path]::GetFileNameWithoutExtension($svg) + "_$size.png")
  $html = Join-Path $tmp 'page.html'
  $uri = ([Uri](Resolve-Path $svg).Path).AbsoluteUri
  Set-Content $html -Encoding utf8 "<html><body style='margin:0;background:transparent'><img src='$uri' width='$size' height='$size' style='display:block'></body></html>"
  # Edge reports "bytes written" on stderr, which 5.1 would treat as an error.
  $ErrorActionPreference = 'Continue'
  & $edge --headless=new --disable-gpu --hide-scrollbars --default-background-color=00000000 `
    "--window-size=$size,$size" "--screenshot=$out" ([Uri]$html).AbsoluteUri 2>&1 | Out-Null
  $ErrorActionPreference = 'Stop'
  for ($i = 0; $i -lt 50 -and -not (Test-Path $out); $i++) { Start-Sleep -Milliseconds 100 }
  if (-not (Test-Path $out)) { throw "Edge didn't render $svg" }
  return $out
}

# [big] scaled to size x size, as PNG bytes.
function Scale-Png([string]$big, [int]$size) {
  $src = [Drawing.Image]::FromFile($big)
  $bmp = New-Object Drawing.Bitmap $size, $size, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $g.CompositingQuality = [Drawing.Drawing2D.CompositingQuality]::HighQuality
  $g.Clear([Drawing.Color]::Transparent)
  $g.DrawImage($src, 0, 0, $size, $size)
  $ms = New-Object IO.MemoryStream
  $bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose(); $src.Dispose()
  return , $ms.ToArray()
}

# An .ico holding one PNG per size (Windows Vista and later read these).
function Write-Ico([string]$big, [int[]]$sizes, [string]$path) {
  $images = @(foreach ($s in $sizes) { , (Scale-Png $big $s) })
  $ms = New-Object IO.MemoryStream
  $w = New-Object IO.BinaryWriter $ms
  $w.Write([UInt16]0); $w.Write([UInt16]1); $w.Write([UInt16]$sizes.Count)
  $offset = 6 + 16 * $sizes.Count
  for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i]; $len = $images[$i].Length
    $w.Write([byte]($(if ($s -ge 256) { 0 } else { $s })))
    $w.Write([byte]($(if ($s -ge 256) { 0 } else { $s })))
    $w.Write([byte]0); $w.Write([byte]0)
    $w.Write([UInt16]1); $w.Write([UInt16]32)
    $w.Write([UInt32]$len); $w.Write([UInt32]$offset)
    $offset += $len
  }
  foreach ($img in $images) { $w.Write($img) }
  $w.Flush()
  [IO.File]::WriteAllBytes($path, $ms.ToArray())
  "  $path ($($sizes -join ', ') px)"
}

try {
  $app = Render-Svg (Join-Path $here 'tome.svg') 1024
  $tray = Render-Svg (Join-Path $here 'tome_tray.svg') 1024

  Copy-Item $app (Join-Path $here 'tome.png') -Force
  Write-Ico $app @(16, 20, 24, 32, 40, 48, 64, 96, 128, 256) (Join-Path $root 'windows\runner\resources\app_icon.ico')
  Write-Ico $tray @(16, 20, 24, 32, 40, 48, 64) (Join-Path $root 'assets\tray\tray_icon.ico')
  [IO.File]::WriteAllBytes((Join-Path $root 'assets\tray\tray_icon.png'), (Scale-Png $tray 64))
  "  $(Join-Path $root 'assets\tray\tray_icon.png') (64 px)"
} finally {
  Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
