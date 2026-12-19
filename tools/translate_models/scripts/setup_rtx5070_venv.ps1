# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# Reproducible local Windows RTX 5070 PyTorch/TFLite INT8 QAT + Arm Vela 5.1.0 setup.
param(
    [string]$VenvPath = "$env:USERPROFILE\.venvs\ra8-ml",
    [string]$PythonExe = "python"
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$ReqFile = Join-Path $RepoRoot "requirements-rtx5070.txt"

if (-not (Test-Path "$VenvPath\Scripts\python.exe")) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $VenvPath) | Out-Null
    & $PythonExe -m venv $VenvPath
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

$VenvPy = Join-Path $VenvPath "Scripts\python.exe"
$VelaExe = Join-Path $VenvPath "Scripts\vela.exe"

& $VenvPy -m pip install --upgrade pip
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $VenvPy -m pip install --no-cache-dir -r $ReqFile
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $VenvPy -c "import torch, tensorflow as tf, onnx, onnxruntime, numpy, PIL, sentencepiece; assert torch.cuda.is_available(), 'CUDA unavailable'; print('OK', torch.__version__, torch.cuda.get_device_name(0), tf.__version__, onnx.__version__, onnxruntime.__version__, numpy.__version__)"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$velaVer = (& $VelaExe --version).Trim()
if ($velaVer -ne "5.1.0") {
    throw "Expected ethos-u-vela 5.1.0, got '$velaVer'"
}
Write-Host "ra8-ml venv verified at $VenvPath (vela $velaVer)"
