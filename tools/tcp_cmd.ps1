param(
    [Parameter(Mandatory = $true)][string]$Command,
    [string]$ParamsJson = "{}"
)
$ErrorActionPreference = "Stop"
$payload = '{"id":1,"command":"' + $Command + '","params":' + $ParamsJson + '}'
$client = New-Object System.Net.Sockets.TcpClient("127.0.0.1", 9090)
try {
    $stream = $client.GetStream()
    $writer = New-Object System.IO.StreamWriter($stream)
    $writer.AutoFlush = $true
    $reader = New-Object System.IO.StreamReader($stream)
    $writer.WriteLine($payload)
    $line = $reader.ReadLine()
    if ($null -eq $line) { "NO_RESPONSE" } else { $line }
}
finally {
    $client.Close()
}
