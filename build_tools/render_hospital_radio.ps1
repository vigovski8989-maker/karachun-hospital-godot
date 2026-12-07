param([string]$VoiceName = 'Microsoft Irina Desktop')

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$source = [IO.File]::ReadAllText((Join-Path $project 'scripts/audio/hospital_radio.gd'))
$clips = [regex]::Matches($source, '(?m)^\s*"([a-z]+)": "([^"\r\n]+)",\s*$')
if ($clips.Count -eq 0) { throw 'No radio lines found.' }
$voice = New-Object -ComObject SAPI.SpVoice
$voices = $voice.GetVoices()
$selected = $null
for ($index = 0; $index -lt $voices.Count; $index++) {
    $token = $voices.Item($index)
    if ($token.GetAttribute('Language') -notmatch '(^|;)0*419($|;)') { continue }
    if ($null -eq $selected) { $selected = $token }
    if ($token.GetDescription() -like "*$VoiceName*") { $selected = $token; break }
}
if ($null -eq $selected) { throw 'No installed Russian SAPI voice is available.' }
$voice.Voice = $selected
$voice.Rate = 0
$out = Join-Path $project 'assets/audio/radio'
New-Item -ItemType Directory -Force -Path $out | Out-Null
foreach ($clip in $clips) {
    $file = Join-Path $out ('radio_' + $clip.Groups[1].Value + '.wav')
    $stream = New-Object -ComObject SAPI.SpFileStream
    $stream.Format.Type = 22 # 22.05 kHz, 16-bit mono
    $stream.Open($file, 3, $false)
    try {
        $voice.AudioOutputStream = $stream
        $null = $voice.Speak($clip.Groups[2].Value, 0)
    } finally {
        $stream.Close()
    }
}
Write-Output "Rendered $($clips.Count) Russian radio clips."
