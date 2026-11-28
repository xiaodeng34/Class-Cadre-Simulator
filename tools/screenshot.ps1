$ErrorActionPreference = "Stop"
$payload = '{"id":1,"command":"screenshot","params":{}}'
$client = New-Object System.Net.Sockets.TcpClient
$client.Connect("127.0.0.1", 9090)
$stream = $client.GetStream()
$bytes = [System.Text.Encoding]::UTF8.GetBytes($payload + "`n")
$stream.Write($bytes, 0, $bytes.Length)
$stream.Flush()
$stream.ReadTimeout = 20000
$buf = New-Object byte[] 1048576
$sb = New-Object System.Text.StringBuilder
while ($true) {
    $n = $stream.Read($buf, 0, $buf.Length)
    if ($n -le 0) { break }
    [void]$sb.Append([System.Text.Encoding]::UTF8.GetString($buf, 0, $n))
    if ($sb.ToString().Contains("`n")) { break }
}
$client.Close()
$obj = $sb.ToString() | ConvertFrom-Json
if ($obj.data) {
    $out = Join-Path (Get-Location) "tools/screen.png"
    [System.IO.File]::WriteAllBytes($out, [System.Convert]::FromBase64String($obj.data))
    "SAVED $out"
}
else {
    $sb.ToString()
}
