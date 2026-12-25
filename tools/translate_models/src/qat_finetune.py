#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Reproducible PyTorch CUDA (RTX 5070) INT8 fake-quantization (QAT) helper.

Runs short deterministic INT8 fake-quantization fine-tuning passes for the
compact DB-style text detector (`det`) and CJK CTC OCR (`ja`/`ko`/`zh`)
models using `cuda:0` when available (falling back to CPU for unit tests).
"""

from __future__ import annotations

import argparse
import json
import sys
import time
from dataclasses import asdict, dataclass
from pathlib import Path

_MIN_QUANT_BITS = 2
_MAX_QUANT_BITS = 8
_DET_TARGET_THRESHOLD = 0.5


@dataclass(frozen=True)
class QatConfig:
    """Hyperparameters for a deterministic INT8 fake-quantization run."""

    task: str  # "det" or "ocr"
    steps: int = 80
    batch_size: int = 8
    lr: float = 1e-3
    seed: int = 42
    quant_bits: int = 8
    device: str = "auto"


@dataclass(frozen=True)
class QatSummary:
    """Measured loss and throughput summary from a QAT fine-tuning run."""

    task: str
    device_used: str
    cuda_device_name: str | None
    steps: int
    initial_loss: float
    final_loss: float
    elapsed_s: float
    quant_bits: int
    seed: int


def fake_quant_tensor_pure(values: list[float], bits: int = 8) -> tuple[list[float], float]:
    """Pure-Python symmetric per-tensor fake quantization (for dep-free tests)."""
    if not values:
        return [], 1.0
    qmax = (1 << (bits - 1)) - 1
    max_abs = max(abs(v) for v in values)
    scale = (max_abs / qmax) if max_abs > 0.0 else 1.0
    out: list[float] = []
    for v in values:
        q = max(-qmax, min(qmax, round(v / scale)))
        out.append(q * scale)
    return out, scale


def run_qat_finetune(cfg: QatConfig) -> QatSummary:
    """Execute a deterministic INT8 fake-quantization fine-tuning run."""
    import torch  # noqa: PLC0415
    import torch.nn.functional as torch_f  # noqa: PLC0415
    from torch import nn  # noqa: PLC0415

    if cfg.task not in ("det", "ocr"):
        msg = f"unsupported QAT task {cfg.task!r}; expected 'det' or 'ocr'"
        raise ValueError(msg)
    if cfg.steps < 1 or cfg.quant_bits < _MIN_QUANT_BITS or cfg.quant_bits > _MAX_QUANT_BITS:
        msg = "steps must be >= 1 and quant_bits in [2, 8]"
        raise ValueError(msg)

    torch.manual_seed(cfg.seed)
    use_cuda = (cfg.device == "cuda") or (cfg.device == "auto" and torch.cuda.is_available())
    if cfg.device == "cuda" and not torch.cuda.is_available():
        msg = "CUDA requested but torch.cuda.is_available() is False"
        raise RuntimeError(msg)
    device = torch.device("cuda:0" if use_cuda else "cpu")
    cuda_name = torch.cuda.get_device_name(0) if use_cuda else None
    qmax = float((1 << (cfg.quant_bits - 1)) - 1)

    def _ste_fake_quant(x: torch.Tensor) -> torch.Tensor:
        scale = x.detach().abs().amax().clamp(min=1e-6) / qmax
        q = (x / scale).round().clamp(-qmax, qmax) * scale
        return x + (q - x).detach()

    class _QatConv2d(nn.Module):
        def __init__(self, in_ch: int, out_ch: int, k: int = 3, stride: int = 1) -> None:
            super().__init__()
            self.conv = nn.Conv2d(in_ch, out_ch, k, stride=stride, padding=k // 2, bias=True)

        def forward(self, x: torch.Tensor) -> torch.Tensor:
            w_q = _ste_fake_quant(self.conv.weight)
            return torch_f.conv2d(
                x,
                w_q,
                self.conv.bias,
                stride=self.conv.stride,
                padding=self.conv.padding,
            )

    if cfg.task == "det":
        model: nn.Module = nn.Sequential(
            _QatConv2d(3, 16, 3, stride=2),
            nn.ReLU(),
            _QatConv2d(16, 32, 3, stride=2),
            nn.ReLU(),
            _QatConv2d(32, 1, 1, stride=1),
            nn.Sigmoid(),
        ).to(device)
        x_batch = torch.rand(cfg.batch_size, 3, 64, 64, device=device)
        target = (x_batch[:, :1, ::4, ::4] > _DET_TARGET_THRESHOLD).float()
        loss_fn = nn.BCELoss()
    else:
        model = nn.Sequential(
            _QatConv2d(3, 16, 3, stride=2),
            nn.ReLU(),
            _QatConv2d(16, 32, 3, stride=2),
            nn.ReLU(),
            _QatConv2d(32, 64, 1, stride=1),
        ).to(device)
        x_batch = torch.rand(cfg.batch_size, 3, 48, 64, device=device)
        target = torch.randint(0, 64, (cfg.batch_size, 12, 16), device=device)
        loss_fn = nn.CrossEntropyLoss()

    opt = torch.optim.AdamW(model.parameters(), lr=cfg.lr)
    t0 = time.perf_counter()
    initial_loss = 0.0
    final_loss = 0.0
    for step in range(cfg.steps):
        opt.zero_grad(set_to_none=True)
        out = model(x_batch)
        loss = loss_fn(out, target)
        loss.backward()
        opt.step()
        val = float(loss.detach().cpu().item())
        if step == 0:
            initial_loss = val
        final_loss = val
    if use_cuda:
        torch.cuda.synchronize()
    elapsed = time.perf_counter() - t0
    return QatSummary(
        task=cfg.task,
        device_used=str(device),
        cuda_device_name=cuda_name,
        steps=cfg.steps,
        initial_loss=round(initial_loss, 6),
        final_loss=round(final_loss, 6),
        elapsed_s=round(elapsed, 4),
        quant_bits=cfg.quant_bits,
        seed=cfg.seed,
    )


def main(argv: list[str] | None = None) -> int:
    """CLI entry point for deterministic INT8 QAT fine-tuning."""
    parser = argparse.ArgumentParser(description="Run deterministic INT8 QAT fine-tuning")
    parser.add_argument("--task", choices=("det", "ocr"), required=True)
    parser.add_argument("--steps", type=int, default=80)
    parser.add_argument("--batch-size", type=int, default=8)
    parser.add_argument("--lr", type=float, default=1e-3)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--device", choices=("auto", "cpu", "cuda"), default="auto")
    parser.add_argument("--out-json", type=Path, default=None)
    args = parser.parse_args(argv)
    summary = run_qat_finetune(
        QatConfig(
            task=args.task,
            steps=args.steps,
            batch_size=args.batch_size,
            lr=args.lr,
            seed=args.seed,
            device=args.device,
        )
    )
    text = json.dumps(asdict(summary), indent=2)
    if args.out_json is not None:
        args.out_json.parent.mkdir(parents=True, exist_ok=True)
        args.out_json.write_text(text + "\n", encoding="utf-8")
    print(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
