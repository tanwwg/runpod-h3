# syntax=docker/dockerfile:1
FROM runpod/worker-comfyui:5.10.0-base-cuda12.8.1

# Native ComfyUI adapter with fused QKV projections.
ADD --checksum=sha256:c396a9a06f58399e9df9754b18299818d84a2ddd371724ba48fe4a41221437dc https://huggingface.co/Comfy-Org/MiniMax-H3/resolve/4b53a35191437de05370da548e59aeabe2a5a09a/loras/minimax_h3_fl2v_turbo_4step_v1.0_768p_comfyui_bf16.safetensors /comfyui/models/loras/

COPY extra_model_paths.yaml /comfyui/extra_model_paths.yaml
COPY --chmod=755 <<'SH' /start-h3.sh
#!/bin/bash
set -eu
repo=/runpod-volume/huggingface-cache/hub/models--RunningHubAI--MiniMax-H3-INT8-CONVROT
if [[ -s "$repo/refs/main" ]]; then
    H3_SNAPSHOT="$repo/snapshots/$(cat "$repo/refs/main")"
else
    snapshots=("$repo"/snapshots/*)
    if (( ${#snapshots[@]} != 1 )); then
        echo "Ambiguous H3 cache under $repo" >&2
        exit 1
    fi
    H3_SNAPSHOT=${snapshots[0]}
fi
for name in MiniMax-H3-FL2VA-int8_convrot qwen3-vl-32b-int8_convrot MiniMax-H3-video_vae MiniMax-H3-audio_vae; do
    if [[ ! -s "$H3_SNAPSHOT/$name.safetensors" ]]; then
        echo "Missing $name in $H3_SNAPSHOT. Set RunPod Cached Model to RunningHubAI/MiniMax-H3-INT8-CONVROT." >&2
        exit 1
    fi
done
export H3_SNAPSHOT
exec /start.sh "$@"
SH
CMD ["/start-h3.sh"]
