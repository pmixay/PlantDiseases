# The training notebook, section by section

`server/train_notebook.ipynb` is the only recipe. It fetches the data, trains both
stages, calibrates, runs the ship gate and writes the bundle. It runs on the user's GPU
(a rented machine, vast.ai, or a local card), never in an agent session.

Constants below are orientation. **Read the live value before relying on one:**
`scripts/nbtool.py grep "NAME"`. Edit with `nbtool.py edit` (exact replacements), then
`nbtool.py check` and the notebook tests.

## Map

| § | Cell | What it does | Knobs that matter |
|---|---|---|---|
| 1 | 2 | deps (floors only), `MODEL_VERSION`, `SEED`, `TRAIN_MODE`, GPU and machine preflight (worker sizing), clears the files it owns in `models/`, determinism helper, sidecar schema, loaders, credential helpers, Aqua export env + preflight | `TRAIN_MODE`, `MODEL_VERSION`, `SEED`, `CLASS_LOGIT_BIAS`, `INCLUDE_PHYSIOLOGICAL_CLASSES`, `DINOV2_REPO_REF`, `DATA_WORKERS` |
| 1 | 4 | Kaggle / HF credentials from the environment, hidden prompt as fallback | `PROMPT_FOR_MISSING_TOKENS` |
| 2 | 6 | every fetcher, supplement routing, dedup, holdout + four ratio splits, hard gates, `source_inventory.json`, next manifest | `REQUIRE_SUPPLEMENT`, `SUPPLEMENT_MIN_ROWS`, `SUPPLEMENT_PREFLIGHT`, `HOLDOUT_PERMILLE`, `THRESH_TRAIN_*`, `STRICT_SOURCE_FLOORS`, `PURGE_KAGGLE_CACHE` |
| 3 | 8 | leakage audit, `data_manifest.json`, Stage 1 YOLOv8n, DINOv2 linear probe | `TRAIN_DETECTOR_FROM_SCRATCH`, `DETECTOR_HELDOUT_ROOTS`, `DETECTOR_FITNESS_TOL` |
| 4 | 10 | loss, sampler, augmentation, backbone + LoRA + head, training loop | `USE_REGISTERS`, `TRAIN_AUGMENTATION`, `USE_LORA`, `LORA_*`, `SOURCE_WEIGHTS`, `PRIOR_SOURCE_WEIGHTS`, `BATCH`, `HEAD_EPOCHS` |
| 5 | 12 | combined mode only: distil the MobileNetV3-Small student, export FLOAT32 TFLite, fit its OOD floor | `KD_T`, `KD_ALPHA`, `KD_BETA`, `KD_EPOCHS`, `KD_PATIENCE` |
| 6 | 14 | ONNX export, INT8 + drift gate, temperature, conformal, OOD, served gate, ship gate, diagnostic, persist, manifests, served pass | `USE_TTA_HFLIP`, `PREFER_FP32`, `WARN_DRIFT`/`FAIL_DRIFT`, `TARGET_PLANT_FPR`, `MIN_DISEASE_F1`, `REQUIRE_OOD_BENCHMARK` |
| 6b | 15 | pack `models/plantvision_<RUN_ID>.tar` (deploy files at the root, evidence under `analysis/`, `aqua/`) | none |

`TRAIN_MODE`: `gamma` (ViT-S/14, server bundle only), `combined` (default: gamma
bundle + distilled aqua TFLite), `frontier` (ViT-B/14 server bundle). The mode names
the run; `classes.json -> model_family` names the artefact (`gamma` for both gamma and
combined).

## What each section guarantees

**§1.** A run starts clean: the notebook's own files in `models/` are deleted, so a
failed run leaves nothing that looks like a bundle. Determinism is set by
`assert_determinism(phase)` and re-asserted at the top of §4, §5 and §6, because
Ultralytics turns it off when the detector finishes. The Aqua converter (TensorFlow
2.19 + onnx2tf 1.28.8) lives in its own CPython 3.12 env built with `uv`, and the whole
export path is tested on a throwaway student before any training.

**§2.** Every saved image has a JSON sidecar (`CropAnnotation`: `source`, `plant_id`,
rights, `capture_family_id`, `first_seen_model_version`). Order is the contract:
fetch all sources, dedup train (SHA-256, pHash within Hamming 6), carve the permanent
holdout (sha1 bucket of eval-eligible supplement groups), then `val_realworld` 0.15,
`val_indomain` 0.10, `temperature_cal` 0.12, `conformal_cal` 0.15. Splits move whole
`(source, plant_id)` groups from a sorted listing. PlantVillage and train-only sources
are in no split's `allowed_sources`. The supplement is required and fails loud; other
Kaggle sources fail soft, then the per-source floors catch a silent loss.

**§3.** Held-out near-duplicates of train rows are dropped from the held-out side;
for the holdout the train side is pruned instead, so the holdout never changes. The
detector trains every run: the bundle ships this run's detector. Photos that the
classifier holds out in a split scored through the detector go to detector validation.

**§4.** Backbone frozen; LoRA (rank 16, alpha 32, dropout 0.05) on `attn.qkv`,
`attn.proj`, `mlp.fc1`, `mlp.fc2` of the last 8 blocks at `LORA_LR`; head
`LayerNorm → Linear → GELU → Dropout → Linear` at `HEAD_LR`. Loss is logit adjustment
(τ 0.5) + label smoothing 0.05 with a source-weighted prior. The source-weighted
sampler is on, the class-balanced one is off, and they cannot be combined. Early stop
on `val_indomain` disease macro-F1. Augmentation keeps serving geometry
(`Resize(int(IMG * 1.05))` then `RandomCrop(IMG)`): no RandomResizedCrop, no erasing.

**§5.** Student trained with soft-target KL (T 3), hard CE and a cosine feature term
to the teacher's CLS embedding, on a class-balanced sampler. Checkpoint chosen on
all-class macro-F1 of `val_indomain` at the served view. Export is ONNX then onnx2tf:
exactly one FLOAT32 TFLite, input `[1,H,W,3]`, parity with the torch student on CPU.
INT8 collapses this student and FLOAT16 needs a delegate; neither is a fallback. The
run aborts if the Aqua artefact fails.

**§6.** Everything is fitted on the graph that ships and through the TTA mode that
ships. Order: export → INT8 → drift gate → temperature → conformal → OOD → served gate
→ ship gate → diagnostic → persist → manifests → served pass. Details in
`evaluation.md` and `serving.md`.

## Making a change

- **One knob per run.** Run-to-run noise at a fixed seed is about 2 points of macro-F1;
  two changes in one run cannot be told apart.
- **A recipe change that moves shipped numbers bumps `MODEL_VERSION`**, unless the
  current version has not produced a bundle yet (check `docs/ROADMAP.md`). The version
  also drives supplement routing (`first_seen_model_version`), so do not bump it casually.
- **Add a class:** `CLASSES` (§1, alphabetical is the logit order), a source in §2 with
  a floor in `THRESH_TRAIN_PER_CLASS`, a content card in `server/diseases_data.py` (EN
  and RU), `classifier.DEFAULT_CLASS_NAMES`. The server refuses a bundle whose class
  list does not match the ONNX head, so old and new bundles are not interchangeable.
- **Add a data source:** a fetcher that writes sidecars with a real `plant_id` (the
  photo or the plant, not the file), then decide: eval-eligible (add to every
  `make_*_split` `allowed_sources`) or train-only (add to none). Give it a
  `SOURCE_WEIGHTS` entry and a `REQUIRED_SOURCE_FLOORS` entry. Check it against the
  deny-lists first (`data.md`).
- **Switch backbone family:** `TRAIN_MODE`, or `USE_REGISTERS`. A backbone outside
  DINOv2 means a new `hub_id` path in §4 and a licence check (`lab-notes.md`).
- **Change input resolution:** `FAMILY_CONFIG[mode]['img_size']` in §1, a multiple of
  the patch size (14). §4, §6 and the bundle read it as `IMG`, the server reads it
  from `classes.json`, and the student keeps its own `STUDENT_IMG`. Training memory and
  serving latency grow with the token count, about 2.25 times from 224 to 336.
- **Ablation:** one arm differs in one knob, same seed, same corpus, scored with
  `tools/paired_eval.py` then `tools/eval_bootstrap.py`. `TRAIN_AUGMENTATION = 'off'`
  is the wired example and seals its own profile name in `run_manifest.json`.

## Tests that read the notebook

`tests/test_data_invariants.py` (string and regex pins on recipe invariants),
`test_notebook_determinism.py`, `test_notebook_holdout.py`, `test_notebook_supplement.py`
(these execute notebook code against synthetic folders), `test_served_gate_mirror.py`
(the §6 gate must equal `pipeline._decide_nap_route`), `test_training_boundary.py`,
`test_build_ood_benchmark.py`. A notebook edit that changes behaviour gets a test that
executes the changed block; a string pin is the fallback.

## Running it

- **Target machine:** one rented GPU container (vast.ai, a PyTorch image with
  Jupyter): RTX 4090 (24 GB) or RTX 5090 (32 GB), about 32 GB RAM, 100 GB disk, 12 or
  more vCPUs. Nothing in the notebook imports a hosted-notebook SDK.
- **Needs:** CUDA GPU, `KAGGLE_API_TOKEN` for an account that can read the private
  supplement (§2 checks this in its first minute), network for iNat, HF, COCO, Zenodo,
  GitHub and `dl.fbaipublicfiles.com`. Tokens come from the kernel's environment; the
  credentials cell asks with hidden input for a missing one and writes nothing to disk.
  An unattended run (nbconvert, papermill) exports them in the launching shell and sets
  `PROMPT_FOR_MISSING_TOKENS = False`.
- **GPU fit.** One training step of the §4 shape costs about 60 MB per image for
  ViT-S/14 and about 120 MB for ViT-B/14 in fp32 (measured on CPU, 2026-12; bf16
  autocast roughly halves it), so `BATCH = 128` needs under 10 GB for gamma and under
  16 GB for frontier. The detector at `batch=128, imgsz=640` is the larger consumer
  (near 12 GB on the 40 GB A100 the recipe was first sized on); Ultralytics halves the
  batch on an out-of-memory error in the first epoch. A 24 GB card runs every mode.
  Batch sizes are the recipe: do not scale them to the card.
- **Machine preflight (§1).** In a container `os.cpu_count()` and `psutil` describe the
  host, so §1 reads the scheduler affinity, the cgroup CPU quota and memory limit,
  `/dev/shm` and the free disk, prints them, and sizes the worker pools:
  `EVAL_WORKERS` (train and eval loaders: half the usable cores, at most 12) and
  `WORKER_CEILING` (detector and distillation, each also capped at 8). It stops the run
  when `/dev/shm` cannot hold two workers' batches (Docker's default is 64 MB and ends
  in "Bus error" in §3) or the disk has under 10 GB free, and warns under 40 GB disk,
  24 GB RAM or 16 GB VRAM. A first run writes about 30 to 40 GB (an estimate from the
  source sizes, not measured). Lab notes hold the loader memory measurement.
- **Worker count is part of a comparison.** The train loader seeds its augmentations
  per worker, so two same-seed runs on different worker counts differ. Run both arms of
  an ablation on the same machine type, or set `DATA_WORKERS` to the same number in
  both. Numbers from a different card are not bitwise comparable either way.
- **Everything is written beside the notebook** (`data_v2/`, `models/`,
  `.aqua_export_env/`). Copy `models/plantvision_<RUN_ID>.tar` off the machine before
  the instance is destroyed.
- **A local card newer than the wheel** (RTX 50-series is `sm_120`): install a torch
  build for it before running; §1 stops with the fix if the wheel does not match.
- **Python 3.14 kernels:** DataLoader workers are forced to `fork` (`MP_CONTEXT`),
  because datasets defined in cells cannot be pickled into a forkserver worker.
- **After the run:** `python tools/verify_bundle.py <extracted dir>`, then score against
  the deployed bundle (`evaluation.md`), then add the ledger row in
  `docs/MODEL_HISTORY.md` and update `docs/ROADMAP.md`.

## Known limits (need a GPU run to change safely)

- iNat groups are per observation, not per observer, so one person's plant can sit on
  both sides of a split.
- Temperature and conformal are fitted on single-image probabilities; the server votes
  across crops. The served gate is the only threshold fitted on the served statistic.
- The conformal audit fold is also what the grid search selects on, so its coverage is
  slightly optimistic. Small-sample coverage bands are in `evaluation.md`.
- The ship gate is classifier-only on whole images; the served numbers are reported
  beside it, not gated on.
- §5's export goes through torch's default exporter (dynamo since torch 2.9) while §6
  pins the legacy one (`dynamo=False`). Both are tested by the run itself; a torch
  upgrade can change either.
