# Bergamot Marian NMT Converter (`tools/marian_conv`)

Converts pinned **Mozilla Bergamot (Firefox Translations)** `intgemm8` Marian models, SentencePiece
`.spm` vocabularies, and `lex.50.50.*.s2t.bin` lexical shortlists into deterministic, CRC-32-checked
firmware containers (`TMNT`, `TVOC`, `TSLT`) consumed by `libs/core/fw_translate`.

Container wire specifications live in [`docs/formats/TMNT.md`](../../docs/formats/TMNT.md).

## Pinned Upstream Models (`MPL-2.0`)

All pinned models come from Mozilla Remote Settings (`translations-models`, `MPL-2.0`,
https://github.com/mozilla/firefox-translations-models/blob/main/LICENSE) and are stored as
`base-memory` architectures with SSRU recurrent decoder cells (`dec-cell: ssru`) and zero step-0
decoder initialization (`bos = -1`):

| Pair | Version | Architecture | License | Artifacts (SHA-256 verified) |
|---|---|---|---|---|
| `ko-en` (primary) | `2.1` | `base-memory` (SSRU) | `MPL-2.0` | `model.koen.intgemm.alphas.bin`, `vocab.koen.spm`, `lex.50.50.koen.s2t.bin` |
| `ja-en` | `2.1` | `base-memory` (SSRU) | `MPL-2.0` | `model.jaen.intgemm.alphas.bin`, `vocab.jaen.spm`, `lex.50.50.jaen.s2t.bin` |
| `zh-en` | `2.1` | `base-memory` (SSRU) | `MPL-2.0` | `model.zhen.intgemm.alphas.bin`, `vocab.zhen.spm`, `lex.50.50.zhen.s2t.bin` |

Exact CDN paths, byte sizes, and SHA-256 digests are declared in [`src/manifest.py`](src/manifest.py).
Adding another pair is a single `LanguagePairSpec` entry in `PAIRS`. Converted `.tmnt`/`.tvoc`/`.tslt`
artifacts are kept out of git; Zig-verified reference goldens (single-sequence token IDs, per-step
logits + SHA-256 digests, and batched `TSLT` shortlist parity) live in
[`goldens/koen_reference_golden.json`](goldens/koen_reference_golden.json),
[`goldens/jaen_reference_golden.json`](goldens/jaen_reference_golden.json), and
[`goldens/zhen_reference_golden.json`](goldens/zhen_reference_golden.json).

## Usage

```bash
# List pinned pairs and license metadata
python tools/marian_conv/src/marian_conv.py pairs

# Download & SHA-256 verify raw Bergamot v2.1 assets into a local scratch cache
python tools/marian_conv/src/marian_conv.py fetch --pair ko-en --cache-dir /tmp/bergamot_cache

# Convert into <pair_tag>.tmnt, <pair_tag>.tvoc, <pair_tag>.tslt, and <pair_tag>.manifest.json
python tools/marian_conv/src/marian_conv.py convert --pair ko-en \
  --input-dir /tmp/bergamot_cache/koen --out-dir /tmp/bergamot_out

# Inspect converted containers
python tools/marian_conv/src/marian_conv.py inspect \
  --tmnt /tmp/bergamot_out/koen.tmnt --tvoc /tmp/bergamot_out/koen.tvoc

# Build the Zig C ABI parity runner & emit Zig-verified greedy/logit goldens
zig build --build-file tools/marian_conv/zig_runner/build.zig -Doptimize=ReleaseSafe
python tools/marian_conv/src/marian_conv.py emit-golden --pair ko-en \
  --model-dir /tmp/bergamot_out \
  --out-json tools/marian_conv/goldens/koen_reference_golden.json \
  --zig-runner tools/marian_conv/zig_runner/zig-out/bin/marian_zig_runner
```

## Verification

```bash
pytest tools/marian_conv/tests/test_marian_conv.py
zig build --build-file tools/marian_conv/zig_runner/build.zig test --summary all
```

## Verified Real `ja-en` Conversion & Zig Runner Parity (2026-12-19)

Converted from pinned Mozilla Bergamot v2.1 (`MPL-2.0`) on Windows and verified with `tools/marian_conv/zig_runner` (`--verify-payload`) on Linux:

- `jaen.tmnt`: `53,414,428 B` (SHA-256 `93045bfbb9b9b5ae5cd7a49025472d22f575c91ddd9519072a8c580c05817a33`, `d=384, ffn=1536, enc=6, dec=4, vocab=64000, flags=0x1e, first_k=50`)
- `jaen.tvoc`: `1,652,848 B` (SHA-256 `4273f8ffd3c1ca39c9943f04aefa7224afda1970c5063bec90e9ef7ccbe6eb55`)
- `jaen.tslt`: `9,092,136 B` (SHA-256 `a379fe6447026eb534c96f344fc30a23fac2e306d0a6b6746341bfb870678919`)
- Total `ja-en` OSPI footprint: `64,159,412 B` (~61.2 MiB)
- `marian_zig_runner --verify-payload` on `"これはテストです。"` -> `"This is a test."` (`stopped_on_eos=true`, `weight_bytes_read=251639040`)
