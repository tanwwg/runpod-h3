$config = @{
    RUNPOD_API_KEY = $env:RUNPOD_API_KEY
    RUNPOD_ENDPOINT_ID = $env:RUNPOD_ENDPOINT_ID
}
$envFile = Join-Path $PSScriptRoot '.env'
if (Test-Path -LiteralPath $envFile -PathType Leaf) {
    foreach ($line in Get-Content -LiteralPath $envFile -Encoding UTF8 -ErrorAction Stop) {
        if ($line -match '^\s*(RUNPOD_API_KEY|RUNPOD_ENDPOINT_ID)\s*=\s*(?:"([^"]*)"|''([^'']*)''|([^\s#]*))\s*(?:#.*)?$') {
            $key = $Matches[1]
            if (!$config[$key]) {
                $config[$key] = "$($Matches[2])$($Matches[3])$($Matches[4])"
            }
        }
    }
}
if (!$config.RUNPOD_API_KEY -or !$config.RUNPOD_ENDPOINT_ID) {
    throw 'Set RUNPOD_API_KEY and RUNPOD_ENDPOINT_ID in .env or your environment.'
}

$base = "https://api.runpod.ai/v2/$($config.RUNPOD_ENDPOINT_ID)"
$headers = @{ Authorization = "Bearer $($config.RUNPOD_API_KEY)" }
$result = Invoke-RestMethod -Method Post -Uri "$base/runsync" -Headers $headers -ContentType 'application/json' -InFile "$PSScriptRoot/request.json" -ErrorAction Stop
$jobId = $result.id
Write-Host "Job $jobId"

# A slow job can outlast the synchronous wait. Continue with the same job.
while ($result.status -in 'IN_QUEUE','IN_PROGRESS') {
    Start-Sleep -Seconds 5
    $result = Invoke-RestMethod -Uri "$base/status/$jobId" -Headers $headers -ErrorAction Stop
}
if ($result.status -ne 'COMPLETED') { throw "$($result.status) $($result.error)" }

$clip = $result.output.images | Where-Object { $_.filename -like '*.mp4' } | Select-Object -First 1
if (!$clip) { throw "No MP4 returned. Check worker logs and job $jobId." }
if ($clip.type -eq 'base64') {
    [IO.File]::WriteAllBytes("$PWD/$jobId.mp4", [Convert]::FromBase64String($clip.data))
} else {
    Write-Output $clip.data
}
