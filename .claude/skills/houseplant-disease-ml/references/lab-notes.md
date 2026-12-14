# Lab notes: measurements and research, dated

Each entry states its instrument. A CPU screen is a hint for a GPU run, never release
evidence. Literature items carry the date they were read; re-check a licence or a
version before relying on it. Add new entries at the top of their section.

## Backbone screen (2026-12-14)

**Instrument.** `scripts/backbone_probe.py`: frozen features of whole images at the
serving view, linear probe, 5-fold cross-validation grouped by capture family, 3
seeds, all 3,944 supplement v9 photos train the probe, the 2,312 `eval_ok` rows
(2,292 families) are scored out of fold. Macro-F1 over the five classes with real
support (gray mold, scorch, leaf spot, nutrient, powdery mildew). Differences are a
paired family bootstrap against the first row.

What it cannot see: LoRA adaptation, detector crops, the public sources, the vote.
The baseline's accuracy (0.845) matches the notebook's own §3 linear probe, which is
the one cross-check available.

<!-- screen-table:start -->
| Arm | Params | Supported macro-F1 | Accuracy | Δ macro-F1 vs baseline [95 % CI] | Licence |
|---|---|---|---|---|---|
| DINOv2 ViT-S/14 @224 (gamma today) | 21.6 M | 0.841 | 0.845 | baseline | Apache-2.0 |
| DINOv2 ViT-S/14 @224, registers | 21.6 M | 0.833 | 0.829 | -0.011 [-0.031, +0.007] | Apache-2.0 |
| DINOv3 ViT-S/16 @256 | 21.6 M | 0.871 | 0.863 | +0.028 [+0.011, +0.046] | DINOv3 licence |
<!-- screen-table:end -->

## Other measurements

- **Training memory (2026-12-14, CPU fp32, one step, the §4 shape: LoRA r16 on the
  last 8 blocks).** ViT-S/14 @224: about 60 MB per image, 0.94 M trainable of 22.6 M
  parameters. ViT-B/14 @224: about 120 MB per image, 1.87 M trainable of 87.6 M.
  Memory scales with the token count, so 336 px costs about 2.25 times 224 px.
- **Temperature fit (2026-12-14, synthetic logits with a known optimum).** The old
  fixed-step `LBFGS(lr=0.05, max_iter=50)` stopped 4.8 % below to 8.1 % above the
  optimal T. With `lr=1.0, max_iter=200, line_search_fn='strong_wolfe'` it matches the
  optimum to three decimals. The notebook now uses the second.
- **Thin eval classes (2026-12-14, v9 manifest).** `evaluation.md`, "Thin classes".
- **Supplement preflight (2026-12-14).** `kagglehub.dataset_download(slug,
  path='manifest.csv')` fetches one file in seconds and leaves the whole-dataset cache
  marker untouched, so the later full download is unaffected.

## Licences that constrain choices (read 2026-12-14)

- **DINOv2:** code and weights Apache-2.0. No constraint.
- **DINOv3:** Meta's own "DINOv3 License", not Apache. Commercial use is allowed, but
  the licence travels with the weights and with derivatives (a LoRA-merged ONNX graph
  is one), a copy and a "Built with DINOv3" notice are required, and it carries
  trade-control and termination terms. Weights are gated behind an access request.
  Have the full text read before a DINOv3 bundle ships.
- **Ultralytics (the Stage 1 detector):** AGPL-3.0 or a paid Enterprise licence, and
  Ultralytics states that models trained with it are AGPL by default. A closed app
  serving a YOLOv8 detector is a licensing exposure today. Apache-2.0 alternatives of
  similar size: RF-DETR (Nano to Large) and D-FINE-N. Neither has been tried here;
  CPU latency and ONNX export need measuring first.
- **Students:** MobileNetV3 and MobileNetV4 timm weights are Apache-2.0.
- **Other encoders looked at:** SigLIP 2 and Perception Encoder are Apache-2.0; TIPS
  is Apache-2.0 code with CC-BY-4.0 weights; BioCLIP 2 (MIT) has no small size and is
  weak on disease benchmarks; RADIO's code is non-commercial.

## Tooling facts (read 2026-12-14)

- torch 2.15 is current. `torch.onnx.export` defaults to the dynamo exporter since 2.9
  and no longer falls back silently since 2.10. §6 pins `dynamo=False` with
  `dynamic_axes`; §5 uses the default. `dynamic_axes` means nothing on the dynamo
  path (`dynamic_shapes` replaces it), so do not copy arguments between the two.
- RTX 50-series (`sm_120`) needs torch 2.7 or later built for CUDA 12.8 or later.
- Colab's default runtime is Python 3.13 with torch 2.11 and TensorFlow 2.21, and a
  runtime version can be pinned for a year. The Aqua converter does not depend on it:
  it runs in its own CPython 3.12 environment.
- onnx2tf 1.28.8 and TensorFlow 2.19 are pinned for the Aqua export and are several
  releases behind upstream. The pin is deliberate: the §1 preflight tests that exact
  pair. Move both together and only with the preflight green.
- ONNX Runtime's own guidance: dynamic quantisation for transformers, static for
  CNNs. Per-channel on AVX2/AVX512 generally needs `reduce_range`.

## Methods worth knowing (read 2026-12-14)

- **Split-conformal coverage** given the calibration set is Beta-distributed; the
  bands are tabulated in `evaluation.md`.
- **Temperature and conformal interact:** temperature scaling tends to enlarge
  APS/RAPS sets while improving class-conditional coverage (Dabah and Tirer, 2025).
  Judge a temperature change by set size and coverage together.
- **Mahalanobis++** (L2-normalise the features, then Mahalanobis distance) beat k-NN
  on average over 44 ImageNet models, most clearly on near-OOD. DINOv2 was not among
  them. It is the obvious comparator for the k-NN bank in `ood.py`: same embeddings,
  no new artefact type beyond a mean and a covariance.
- **Clustered standard errors and paired differences** (Miller, 2024): ignoring
  clusters understates the error by up to about three times. The family bootstrap in
  `eval_bootstrap.py` is the same idea.
- **LoRA variants** (DoRA, rsLoRA, PiSSA): tuned head to head they land within about a
  point of plain LoRA. Not worth a run before the levers below.

## Levers, in the order the evidence supports

Each is one knob and one GPU run, judged by the paired comparison in `evaluation.md`.
Read `docs/ROADMAP.md` "Settled" first.

<!-- levers:start -->
1. **DINOv3 ViT-S/16 at 256 px.** The only arm so far whose frozen features beat the
   baseline outside the interval, at the same token count as ViT-S/14 at 224 px, so
   serving cost should not change. Costs: the licence above, a new `hub_id` path in
   §4, and an ONNX export that must pass parity (RoPE buffers are a known drift
   source).
2. **`USE_REGISTERS`.** No gain on frozen features here and none in the DINOv2
   paper's classification numbers. Lowest priority; drop unless dense features start
   to matter.
<!-- levers:end -->

## What a GPU run must answer (a CPU cannot)

- Whether a frozen-feature gain survives LoRA adaptation: adapters can close a gap
  that a linear probe sees.
- Served numbers: crops, vote, temperature, conformal set size, OOD gate.
- Student quality after distillation, and TFLite parity.
- Anything about the detector.
