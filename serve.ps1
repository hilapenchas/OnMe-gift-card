# Tiny static web server for this folder. Usage: powershell -File serve.ps1 [-Port 8080]
param([int]$Port = 8080)

$root = $PSScriptRoot
$types = @{
  '.html' = 'text/html; charset=utf-8'; '.css' = 'text/css'; '.js' = 'text/javascript'
  '.mp4' = 'video/mp4'; '.webm' = 'video/webm'; '.png' = 'image/png'; '.jpg' = 'image/jpeg'
  '.svg' = 'image/svg+xml'; '.ico' = 'image/x-icon'; '.json' = 'application/json'
}

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://localhost:$Port/")
$listener.Start()
Write-Host "Serving $root at http://localhost:$Port/  (Ctrl+C to stop)"

while ($listener.IsListening) {
  $ctx = $listener.GetContext()
  $res = $ctx.Response
  try {
    $rel = [Uri]::UnescapeDataString($ctx.Request.Url.AbsolutePath.TrimStart('/'))
    if ($rel -eq '') { $rel = 'index.html' }
    $path = [IO.Path]::GetFullPath((Join-Path $root $rel))

    if (-not $path.StartsWith($root) -or -not (Test-Path -LiteralPath $path -PathType Leaf)) {
      $res.StatusCode = 404
    } else {
      $ext = [IO.Path]::GetExtension($path).ToLower()
      $res.ContentType = if ($types.ContainsKey($ext)) { $types[$ext] } else { 'application/octet-stream' }
      $res.AddHeader('Accept-Ranges', 'bytes')

      $fs = [IO.File]::Open($path, 'Open', 'Read', 'ReadWrite')
      try {
        $start = 0; $end = $fs.Length - 1
        $range = $ctx.Request.Headers['Range']
        if ($range -match 'bytes=(\d*)-(\d*)') {
          if ($Matches[1] -ne '') { $start = [long]$Matches[1] }
          if ($Matches[2] -ne '') { $end = [long]$Matches[2] }
          if ($Matches[1] -eq '' -and $Matches[2] -ne '') { $start = $fs.Length - [long]$Matches[2]; $end = $fs.Length - 1 }
          if ($end -ge $fs.Length) { $end = $fs.Length - 1 }
          $res.StatusCode = 206
          $res.AddHeader('Content-Range', "bytes $start-$end/$($fs.Length)")
        }
        $count = $end - $start + 1
        $res.ContentLength64 = $count
        $fs.Seek($start, 'Begin') | Out-Null
        $buf = New-Object byte[] 65536
        while ($count -gt 0) {
          $n = $fs.Read($buf, 0, [int][Math]::Min($buf.Length, $count))
          if ($n -le 0) { break }
          $res.OutputStream.Write($buf, 0, $n)
          $count -= $n
        }
      } finally { $fs.Dispose() }
    }
  } catch {
    # client closed the connection mid-stream (normal for video); ignore
  } finally {
    try { $res.Close() } catch {}
  }
}
