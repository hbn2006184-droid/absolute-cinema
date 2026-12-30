# Stands where Discord would: answers the greeting and writes down what it is told, one line each.
$utf = New-Object Text.UTF8Encoding $false
while ($true) {
  $p = New-Object IO.Pipes.NamedPipeServerStream 'discord-ipc-0', 'InOut', 1, 'Byte', 'None', 65536, 65536
  $p.WaitForConnection()
  try {
    while ($true) {
      $head = New-Object byte[] 8; $n = 0
      while ($n -lt 8) { $r = $p.Read($head, $n, 8 - $n); if ($r -eq 0) { throw 'gone' }; $n += $r }
      $op = [BitConverter]::ToInt32($head, 0); $size = [BitConverter]::ToInt32($head, 4)
      $body = New-Object byte[] $size; $n = 0
      while ($n -lt $size) { $r = $p.Read($body, $n, $size - $n); if ($r -eq 0) { throw 'gone' }; $n += $r }
      [IO.File]::AppendAllText("$PWD/discord.txt", "$op $($utf.GetString($body))`n", $utf)
      if ($op -eq 0) {
        $say = $utf.GetBytes('{"cmd":"DISPATCH","evt":"READY","data":{"v":1}}')
        $all = [BitConverter]::GetBytes([int]1) + [BitConverter]::GetBytes([int]$say.Length) + $say
        $p.Write($all, 0, $all.Length); $p.Flush()
      }
    }
  } catch { [IO.File]::AppendAllText("$PWD/discord.txt", "gone`n", $utf) }
  $p.Dispose()
}
