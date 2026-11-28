param([int]$X = 960, [int]$Y = 540, [int]$Count = 1)
$ErrorActionPreference = "Stop"
$client = New-Object System.Net.Sockets.TcpClient
$client.Connect("127.0.0.1", 9090)
$stream = $client.GetStream()
$stream.ReadTimeout = 20000
$buf = New-Object byte[] 65536
for ($i = 0; $i -lt $Count; $i++) {
    $payload = '{"id":' + ($i + 1) + ',"command":"click","params":{"x":' + $X + ',"y":' + $Y + '}}'
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload + "`n")
    $stream.Write($bytes, 0, $bytes.Length)
    $stream.Flush()
    $n = $stream.Read($buf, 0, $buf.Length)
    if ($n -gt 0) { [System.Text.Encoding]::UTF8.GetString($buf, 0, $n) }
    Start-Sleep -Milliseconds 400
}
$client.Close()
