# MiniMax H3 on RunPod Serverless

Generate a roughly five-second, 24 fps H.264 MP4 with synchronized audio from a text prompt. The example requests 832 × 480 on one RTX 5090. Actual memory use and runtime have not been benchmarked.

## Deploy

Build and push from this directory with Docker BuildKit. Replace YOUR_USER with your registry username.

```powershell
docker build --platform linux/amd64 -t YOUR_USER/runpod-h3:turbo .
docker push YOUR_USER/runpod-h3:turbo
```

Create a queue-based RunPod endpoint using that image. Select an RTX 5090 with 32 GB VRAM and start with one job per worker and a 900-second execution timeout. Allow ample host RAM for model offloading.

Set **Cached Model** to [RunningHubAI/MiniMax-H3-INT8-CONVROT](https://huggingface.co/RunningHubAI/MiniMax-H3-INT8-CONVROT). Leave the network volume unset. The worker includes native H3 support. At startup it resolves the mounted Hugging Face snapshot and exports H3_SNAPSHOT for [extra_model_paths.yaml](extra_model_paths.yaml). No model links or custom nodes are needed.

RunningHub documents its own ComfyUI extension. Loading its diffusion model, text encoder and VAEs with native nodes is experimental. These files share one directory, so each loader lists multiple model types. Keep the filenames in the workflow. The image separately includes the Comfy-Org native four-step adapter (1.96 GB, checksum verified during build) because the bundled adapter uses Diffusers keys. Rebuild the image when switching from the previous cache.

## Generate a video

[request.json](request.json) is a complete RunPod request. Set RUNPOD_API_KEY and RUNPOD_ENDPOINT_ID in your environment, then run this PowerShell example from the project folder. It submits one billable job, polls for completion and saves the first returned MP4.

```powershell
$base = "https://api.runpod.ai/v2/$env:RUNPOD_ENDPOINT_ID"
$headers = @{ Authorization = "Bearer $env:RUNPOD_API_KEY" }
$job = Invoke-RestMethod -Method Post -Uri "$base/run" -Headers $headers -ContentType 'application/json' -InFile ./request.json
Write-Host "Job $($job.id)"
do {
    Start-Sleep -Seconds 5
    $result = Invoke-RestMethod -Uri "$base/status/$($job.id)" -Headers $headers
    Write-Host $result.status
} while ($result.status -in 'IN_QUEUE','IN_PROGRESS')
if ($result.status -ne 'COMPLETED') { throw "$($result.status) $($result.error)" }
$clip = $result.output.images | Where-Object { $_.filename -like '*.mp4' } | Select-Object -First 1
if (!$clip) { throw "No MP4 returned. Check worker logs and job $($job.id)." }
if ($clip.type -eq 'base64') {
    [IO.File]::WriteAllBytes("$PWD/$($job.id).mp4", [Convert]::FromBase64String($clip.data))
} else {
    Write-Output $clip.data
}
```

The [worker](https://github.com/runpod-workers/worker-comfyui/blob/5.10.0/handler.py) uses the images field for file results. Keep clips short for inline base64 responses. Larger videos may exceed response limits and require object storage.

## Customize

Edit input.workflow in request.json. For direct ComfyUI use, [workflow.json](workflow.json) contains the same API graph. Submit it under the prompt key to ComfyUI's POST /prompt endpoint.

- Nodes 1–5 load the RunningHub INT8 ConvRot diffusion model, 4-step v1.0 turbo adapter at strength 1, INT8 text encoder and both VAEs.
- Node 6 takes the prompt and dimensions. Without input images it generates from text. H3 uses 17k + 5 frames, so 124 frames at 24 fps gives about 5.17 seconds. The 768p adapter is used at 832 × 480 for a smaller test. Try 1344 × 768 for its target resolution.
- Node 7 controls the seed. Node 10 sets four actual scheduler steps with the native ComfyUI sampler.
- Nodes 11–15 sample, decode and save synchronized video and audio.

See the [native H3 guide](https://docs.comfy.org/tutorials/video/minimax/minimax-h3).

After editing workflow.json, regenerate request.json in PowerShell to keep both files aligned.

```powershell
$graph = Get-Content ./workflow.json -Raw | ConvertFrom-Json
@{ input = @{ workflow = $graph } } | ConvertTo-Json -Depth 20 | Set-Content ./request.json -Encoding utf8
```
