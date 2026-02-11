#!/bin/bash
# =============================================================================
# Inference Server Entrypoint
# =============================================================================

set -e

echo "Starting Local LLM Inference Server..."

# Model directory
MODEL_DIR="/models"
MODEL_PATH="$MODEL_DIR/$MODEL_FILE"

# Check if model exists, if not download it
if [ ! -f "$MODEL_PATH" ]; then
    echo "Model not found. Downloading $MODEL_NAME..."
    mkdir -p "$MODEL_DIR"

    # Download from HuggingFace
    python3 -c "
from huggingface_hub import hf_hub_download
import os

model_name = os.environ.get('MODEL_NAME')
model_file = os.environ.get('MODEL_FILE')
model_dir = os.environ.get('MODEL_DIR', '/models')

print(f'Downloading {model_name}/{model_file}...')
try:
    hf_hub_download(
        repo_id=model_name,
        filename=model_file,
        local_dir=model_dir,
        local_dir_use_symlinks=False
    )
    print('Download complete!')
except Exception as e:
    print(f'Error downloading model: {e}')
    print('Please manually place the model file in the models volume.')
    exit(1)
"
else
    echo "Model found at $MODEL_PATH"
fi

# Verify GPU is available
echo "Checking GPU availability..."
nvidia-smi || echo "WARNING: nvidia-smi failed. GPU may not be available."

# Start the inference server
echo "Starting llama.cpp server..."
exec python3 -m llama_cpp.server \
    --model "$MODEL_PATH" \
    --host "${HOST:-0.0.0.0}" \
    --port "${PORT:-8080}" \
    --n_gpu_layers "${GPU_LAYERS:-35}" \
    --n_ctx "${N_CTX:-4096}" \
    --n_batch "${N_BATCH:-512}" \
    --n_threads "${N_THREADS:-8}" \
    --interrupt_requests true \
    --verbose
