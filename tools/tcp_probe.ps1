$ErrorActionPreference = "Stop"
$code = Get-Content -Raw -Encoding UTF8 "tools/tmp_eval.gd"
$paramsJson = @{ code = $code } | ConvertTo-Json -Depth 5 -Compress
$payload = '{"id":1,"command":"eval","params":' + $paramsJson + '}'
$client = New-Object System.Net.Sockets.TcpClient
$client.Connect("127.0.0.1", 9090)
$stream = $client.GetStream()
$bytes = [System.Text.Encoding]::UTF8.GetBytes($payload + "`n")
$stream.Write($bytes, 0, $bytes.Length)
$stream.Flush()
$stream.ReadTimeout = 8000
$buf = New-Object byte[] 65536
try {
    $n = $stream.Read($buf, 0, $buf.Length)
    "BYTES=$n"
    if ($n -gt 0) { [System.Text.Encoding]::UTF8.GetString($buf, 0, $n) }
}
catch {
    "READ_ERROR: $($_.Exception.Message)"
}
$client.Close()
