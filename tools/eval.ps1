param(
    [Parameter(Mandatory = $true)][string]$CodeFile
)
$ErrorActionPreference = "Stop"
$code = Get-Content -Raw -Encoding UTF8 $CodeFile
# Manual JSON string escaping (PS 5.1 ConvertTo-Json mangles raw multi-line strings)
$escaped = $code.Replace('\', '\\').Replace('"', '\"').Replace("`r", '\r').Replace("`n", '\n').Replace("`t", '\t')
$payload = '{"id":1,"command":"eval","params":{"code":"' + $escaped + '"}}'
$client = New-Object System.Net.Sockets.TcpClient
$client.Connect("127.0.0.1", 9090)
$stream = $client.GetStream()
$bytes = [System.Text.Encoding]::UTF8.GetBytes($payload + "`n")
$stream.Write($bytes, 0, $bytes.Length)
$stream.Flush()
$stream.ReadTimeout = 15000
$buf = New-Object byte[] 1048576
$sb = New-Object System.Text.StringBuilder
try {
    while ($true) {
        $n = $stream.Read($buf, 0, $buf.Length)
        if ($n -le 0) { break }
        [void]$sb.Append([System.Text.Encoding]::UTF8.GetString($buf, 0, $n))
        if ($sb.ToString().Contains("`n")) { break }
    }
    $sb.ToString()
}
catch {
    "READ_ERROR: $($_.Exception.Message)"
}
finally {
    $client.Close()
}
