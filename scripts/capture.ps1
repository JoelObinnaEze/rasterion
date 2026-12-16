param(
    [Parameter(Mandatory)][string]$Port,
    [Parameter(Mandatory)][ValidatePattern('^[mMrRqQlLvVsS]$')][string]$Mode,
    [ValidateRange(1,3000)][int]$Seconds = 20,
    [string]$Directory = (Join-Path $PSScriptRoot '../build/measurements')
)

$ErrorActionPreference = 'Stop'
[void](New-Item -ItemType Directory -Force -Path $Directory)
$label = if ($Mode -cmatch '[A-Z]') { 'full' } else { 'selective' }
$file = Join-Path $Directory ("{0}-{1}-{2}.csv" -f $Mode.ToLower(), $label, (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
$serial = [System.IO.Ports.SerialPort]::new($Port, 115200)
$serial.ReadTimeout = 3000
$serial.DtrEnable = $true
try {
    $serial.Open()
    $serial.DiscardInBuffer()
    $serial.Write($Mode)
    $deadline = [datetime]::UtcNow.AddSeconds(8)
    do {
        $line = $serial.ReadLine().Trim()
        if ($line.StartsWith('#')) { Write-Warning $line }
        if ([datetime]::UtcNow -gt $deadline) { throw 'No V2 measurement header' }
    } until ($line.StartsWith('mode,full,frame,'))
    $writer = [IO.StreamWriter]::new($file, $false)
    $writer.AutoFlush = $true
    $writer.WriteLine($line)
    $row = 0
    $start = $null
    do {
        $line = $serial.ReadLine().Trim()
        if ($line.StartsWith('#')) { throw $line }
        $fields = $line.Split(',')
        if ($fields.Length -ne 25 -or $fields[0] -cne $Mode.ToLower() -or
            [int]$fields[1] -ne [int]($label -eq 'full') -or [int]$fields[2] -ne $row) {
            throw "Unexpected serial row $line"
        }
        $writer.WriteLine($line)
        if ($row -eq 1) { $start = [long]$fields[3] }
        $row++
    } until ($null -ne $start -and (([long]$fields[3] - $start) -band 4294967295L) -ge $Seconds * 1000000L)
} finally {
    if ($writer) { $writer.Dispose() }
    $serial.Dispose()
    Write-Output $file
}
& python -B (Join-Path $PSScriptRoot 'results.py') $file
exit $LASTEXITCODE
