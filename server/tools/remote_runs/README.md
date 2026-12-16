# Run specs for `tools/remote_train.py`

One file per run: `EDITS = [(cell_index, old, new), ...]`, the format of the ML
skill's `nbtool.py edit`. Each `old` must occur exactly once in its cell, so a spec
that no longer matches the notebook fails before anything is uploaded
(`tests/test_remote_train.py` checks every spec against the live notebook).

A spec changes one knob against the run named in its docstring. The default run has
no edits and needs no spec: `remote_train.py launch 2.7.6-default`.

| Spec | Against | Knob |
|---|---|---|
| `aug_off.py` | default run | §4 `TRAIN_AUGMENTATION='off'` (ROADMAP P1, run 2) |
| `crop_aug.py` | default run's gamma bundle | §4 `CROP_CONSISTENCY_WEIGHT=0.25`, soft agreement on tighter views (hypothesis) |
| `gamma_224.py` | default run's gamma bundle | input 224 px, the default before 2.7.6 (the default is 336) |
| `registers.py` | default run's gamma bundle | `USE_REGISTERS=True` (ROADMAP P3) |
| `vote_equal.py` | default run's gamma bundle | §1 `SERVE_VOTE=None`: the equal vote and single-image calibration of the bundles before 2.7.6. The default weights each unpadded box by its fraction of frame area, frame weight 1.0, and §6 refits temperature, RAPS and the served gate on it. |
| `s6speed.py` | default run | §1 `SERVED_PASS_WORKERS=0` enables §6 batch reuse and automatic photo concurrency. The default 1 keeps the original passes. |
| `seed1.py`, `seed2.py` | default run's gamma bundle | `SEED` (run-to-run spread, not a lever) |
| `int8_per_channel.py` | default run's gamma bundle | §6 `per_channel=True` (lab-notes lever 5) |
| `frontier.py` | none: baseline for frontier arms | `TRAIN_MODE='frontier'` |
| `siglip2_gamma.py` | default run's gamma bundle | SigLIP 2 ViT-B/32 at 256 px |
| `siglip2_frontier.py` | `frontier.py` | SigLIP 2 ViT-B/16 at 224 px |
| `supcon_w01.py`, `supcon_w03.py` | default run's gamma bundle | §4 `CROSS_SOURCE_SUPCON_WEIGHT` of 0.1 or 0.3 |
| `corpus_write.py` | default run | Publish the §2 corpus at `/plantvision/corpus/s0` |
| `corpus_read.py` | `corpus_write.py` | Verify and reuse that corpus in a fresh run |

The gamma-bundle specs also set `TRAIN_MODE='gamma'`: a combined run
trains the same teacher and then distils the student from it, so skipping §5 does
not change the server bundle being compared.

The corpus specs keep `TRAIN_MODE='combined'`. Use a private, unused snapshot
path for the writer. Wait for its §2 digest before starting readers. Keep the
seed, model version, data settings and §2 source identical. Compare the snapshot
digest and the post-audit §3 classification hash across runs. Seed replicates
need separate corpora.

The PlantDoc duplicate cleanup changes the §2 source hash. Use a fresh writer
path and the same new path for its readers. Keep earlier snapshots for their
original recipe.
