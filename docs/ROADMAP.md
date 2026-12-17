# PlantDiseases — roadmap

**Open work only, in priority order.** Finished work lives in git history; every model
run, with its numbers, lives in `MODEL_HISTORY.md`. Companions: `DATASET_LABELING_PLAN.md`
(data loop, v9 protocol), `../deploy/README.md` (deploy, Android signing/FCM),
`../server/models/MODEL_CARD.md` (version-agnostic pipeline overview).

★ = needs a human decision or a human-only task. Tiers are in priority order, and so
are the items inside each tier. Human (★) and code items run in parallel: a code item
in a lower tier can start while a ★ item above it waits on a person. Code-checkable
items were re-verified against the tree on 2026-12-14 (every item below was still
open); data and human-task items are as last recorded. Line counts are approximate; re-measure before acting on one.

---

## Status

| track | now |
|---|---|
| **App** | 1.9 / versionCode 19 on RuStore since 2026-11-22, and it stays the current version for now (no release planned). Later app work waits on the branch for the next release. Free, Plus and Pro are shown, payment stays off (`ProUi.PAYMENTS_OPEN = false`). |
| **Server** | `main`'s app API and account service have the second-opinion system retired and scan likes, author profiles and scan report/block removed, and following spaces added. For 1.9, which still calls those routes, the reads answer empty (`routes_legacy_app.py`, outside the schema) so its opinion poll stops retrying; the retired writes and profiles answer 404, which 1.9 shows as a failed action. |
| **Model** | 2.7.5 remains deployed (dataset v8). A 13-arm 2.7.6 experiment batch ran on dataset v9 (none deployed yet; ledger and served holdout table in `MODEL_HISTORY.md`). Best arm: `gamma-336-area` (92.19% accuracy, 91.43% core F1, 90.05% scorch recall, 84.55% healthy precision on the 653-photo v9 holdout, single seed 0). The default notebook recipe is now gamma at 336 px with the area-weighted vote sealed in `classes.json` (frontier gets the area vote at 224 px; section 6 checks Aqua at its own TFLite input size). |
| **iPhone** | A SwiftUI app in `ios/` (iOS 18 and later, Liquid Glass on iOS 26 and later) whose screens are rebuilt after the Android app's, with its texts, icons and colours read from the Android sources at build time: scanner, result, species page, plant doctor, garden and care, guide, community with posting and the map, Yandex ID and email sign-in, the account screens. CI builds an unsigned `.ipa` and runs demo-mode UI tests on a simulator. It has not run on a physical iPhone and is not on the App Store. Coverage and differences from Android: `../ios/README.md`. |
| **Accounts backend** | Live on the production VDS under `/id/`; real Yandex flow and deletion verified; email sign-in live (owner, 2026-12-14); privacy policy served at `/privacy.html`; a Telegram alert watches for stuck deletions. No backup job (owner's decision). |
| **Data** | Supplement v9 is published (Kaggle revision of the same handle, 2026-12-07): 3,910 rows after `filter_supplement`, 214 early-scorch and 118 houseplant `leaf_spot` families agreed by agent review, 77 v8 brown-tip negatives relabelled to scorch, leaf boxes on 419 rows. The 2.7.6 experiment batch (13 arms, none deployed) trained on v9 (14,154 train rows on the s0 snapshot; 653-photo holdout with 0 viral and 3 pests photos). Locked test set T and OOD benchmark v3 are specified, not started. |
| **Code / CI** | `main` is at #190. Work since 2026-11-24 is on `claude/likikikpa` (PR #191, open): OpenRouter replaced by an OpenAI-compatible backend (codex-lb), consented error reports enabled in production, the dataset round tool (`server/tools/dataset_round.py`), the in-app Community Rules accepted at sign-in, a prompt-cache check on the staff panel's Status page, the Plus plan and the panel's Subscriptions page, the YooKassa order ledger (merged 2026-12-14, switched off), push delivery through FCM (2026-12-14, off until the host has the key), shared-scan moderation in the staff panel, season defaults that follow the phone's hemisphere, Android UI polish. Deployment is one Docker stack for both services (`deploy/compose.yml`, the only production configuration; the systemd unit, start scripts and `config.example.json` are gone); the host has not moved to it yet (P0). Compatibility code for app and server versions before 1.8 was removed on 2026-12-14: the app's database migrations start at schema 5 and the community store upgrades from the 1.8-era server's shape. The server job gates on ruff, mypy (every server module) and pytest; every app response is checked against the app's own models (`tests/app_contract.py`). |

---

## P0 — Production

- [ ] ★ **Move the production host to the Docker-only stack.** The repository has
      one production configuration (`deploy/compose.yml`, guide `deploy/README.md`)
      and no systemd unit or start script. As last recorded (2026-11-28) the host
      still ran the app API as `plantdiseases.service` from `/opt/plantdiseases`
      with `/etc/plantdiseases/config.json`, and the account stack from its own
      copies under `/opt/pd-account-prod/deploy/`. The stack was built and run from
      the checkout in a sandbox on 2026-12-14 with a stand-in model, LLM gateway
      and Firebase key; nothing has been done on the host. One-time steps:
      1. Clone the repository to `/opt/pd-account-prod/repo`. Compare
         `/etc/pd-account-prod/account-prod.env` with
         `deploy/production.env.example`: keep `PROD_PROJECT` and
         `PROD_VOLUME_PREFIX` (they name the existing database and key volumes),
         add the app API lines (`PROD_APP_IMAGE`, `PROD_APP_API_PORT`,
         `PROD_MODELS_DIR`, `PROD_APP_DATA_DIR=/var/lib/plantdiseases`) and delete
         any blank `FCM_SERVICE_ACCOUNT_FILE=`, `PROD_LLM_BASE_URL=`,
         `PROD_PLANTNET_KEY_FILE=` or `PROD_GEOIP_DB_PATH=` line: a blank value now
         means "switched off".
      2. Go through `/etc/plantdiseases/config.json` once. A value that differs
         from `deploy/compose.yml` and should stay goes into `compose.yml` in a
         commit. Not checked against the host: rate limit 25 per second with burst
         40, the three LLM model ids, the 4 GB memory cap. Move the two key files
         to `/etc/pd-account-prod/app-secrets/llm.key` and `plantnet.key` (mode
         0400, owner uid 10001).
      3. Make codex-lb listen on the edge gateway address (`172.31.250.1:2455`)
         with API-key auth on, and keep the port closed from outside: a container
         cannot reach the host's `127.0.0.1`.
      4. Point `PROD_MODELS_DIR` at the deployed bundle. The on-device model is
         served from the bundle's `aqua/` directory, no longer from
         `server/static/aqua`.
      5. Build both images, then `systemctl disable --now plantdiseases`,
         `chown -R 10001:10001 /var/lib/plantdiseases`, `up -d` and
         `deploy/nginx/switch.sh pdis.arbuz.lol`. The state directory is used as it
         is, nothing is copied; the site answers 502 between the stop and the
         switch (about a minute).
      6. Check `/api/health`, a scan, `/api/aqua/manifest`, `/id/ready` and the
         staff panel's status page (LLM backend, push, GeoIP).
      7. Going back before the cleanup: `deploy/nginx/rollback.sh`, stop
         `prod-app-api`, `chown -R plantd:plantd /var/lib/plantdiseases`, start the
         unit. After a quiet week remove the unit file, `/opt/plantdiseases`,
         `/etc/plantdiseases`, the `plantd` user and the old copies under
         `/opt/pd-account-prod/deploy/`, and reinstall the deletion alert
         (`deploy/README.md` §8.4: it now reads the app queue inside the container).
- [ ] **Check the prompt cache after that deploy.** On 2026-11-28 codex-lb required
      a key and served `gpt-5.6-luna`, doctor output and care-plan polishes were
      counted, and the cache hit ratio stayed 0.0 (16 requests before the 13:47 UTC
      restart, 4 after it). Read the staff panel's Status page, "Prompt cache"
      (Integrations): it totals every completion's cached prompt tokens per feature
      over 7 days and turns degraded after 5 cacheable requests (prompt of 1024+
      tokens) with no hit.
- [ ] ★ **Deploy the 2.7.6 `gamma-336-area` bundle.** Server code with area-vote
      support (`server/bundle.py` and `server/pipeline.py` reading the vote rule
      from `classes.json`, commit `73f129d5`) must be deployed first so the bundle
      serves with the area-weighted vote instead of falling back to equal mean.
      Note `gamma-336-area` is `gamma`-only (no Aqua TFLite); when 2.7.5's
      successor ships, refresh the README status section and
      `docs/assets/per-class.svg`.

---

## P1 — Scorch, the model's critical path

Nothing done to the scorch class can be judged without T, and nothing fixes it
without data. Specified in `DATASET_LABELING_PLAN.md`.

- [ ] ★ **Carve T_v1.** Adjudicate the 80 export rows and use `server/tools/plan_locked_set.py`
      on the reviewed export. Carve T before any export row
      enters a supplement. It is the only slice fair to the deployed model and a
      candidate alike.
- [ ] ★ **OOD benchmark v3**: 8–12 species plus a non-plant arm (the non-plant arm
      needs no plants; do it first). The tool is ready: declare the sources in a
      `--config sources.json` for `tools/build_ood_benchmark.py` (layout, class map,
      arms, rights), and §6 scores the negative arms. Put the benchmark's slug in
      §2's `KAGGLE_BENCHMARK_SLUGS`, not `KAGGLE_DENY_SLUGS` (§6 downloads it).
      `REQUIRE_OOD_BENCHMARK` stays `False` until it exists. Synthetic smoke
      cases in `server/tests/fixtures/synthetic_ood` are excluded from v3.
- [ ] **Watch feedback correcting "healthy" to scorch** (ongoing,
      `server/tools/analyse_training_data.py`). 15 of 2.7.5's 25 wrong "healthy" calls
      on the holdout are scorch; production feedback is the only real-distribution
      signal until T exists.

---

## P2 — Code that unblocks the data loop (no data needed)

- [ ] **OOD benchmark v3 follow-ups that block nothing yet** (details in
      `DATASET_LABELING_PLAN.md`): per-row rights for internet sources (a rights
      record is per source today; the non-plant arm doesn't need it), and per-arm
      floors, since `OOD_ARM_FLOORS` is keyed by species and scorch-only (decide when
      `REQUIRE_OOD_BENCHMARK` returns).

---

## P3 — Model experiments (GPU machine, 2.7.6 follow-ups)

`MODEL_VERSION = '2.7.6'` (notebook §1; 2.7.5 remains deployed); default mode
`combined` now trains gamma ViT-S/14 at 336 px with the area-weighted vote sealed in
`classes.json` (plus distilled Aqua MobileNetV3-Small), and frontier trains at 336 px
with the same vote. Read "Completed in the 2.7.6 batch" and "Settled — do not retry"
before proposing a lever.

- [ ] **INT8 that frontier survives.** Plain dynamic INT8 collapses every ViT-B run
      (drift about 0.8 disease F1), so frontier ships a 345 MB FP32 graph. Screen
      MLP-only, smoothed and weight-only variants on CPU; the winner must pass the
      unchanged section 6 drift gate on the full `val_realworld`.
- [ ] **Seed replicates of gamma 336.** Every 2.7.6 arm on the v9 snapshot is a single
      `SEED=0` run; run extra seeds of the gamma 336 + area-vote recipe to measure
      variance on the 653-photo holdout.
- [ ] **Aqua re-distilled from the 336 teacher.** Now that section 6 checks Aqua at
      its own TFLite input size (`80fd72e7`), run `combined` at 336 px + area vote and
      measure the distilled student on the holdout. Baseline, the 2.7.6 default run's
      Aqua (teacher at 224 px) on the 653 photos, one whole-image pass: accuracy 0.793,
      core F1 0.815, disease F1 0.729 (0.783 accuracy with the app's MaxLogit floor).
      A run cut off in section 6 on 12-16 gave a first student: 0.804 against 0.783
      accuracy with the floor (+2.1 pp, CI -0.6 to 5.1, inconclusive).

When 2.7.5's successor ships, refresh the README status section and
`docs/assets/per-class.svg` (its numbers are hand-copied into `generate_assets.py`).

---

## P4 — Product

- [ ] ★ **Switch push delivery on (answers arrive at once, not at the next
      half-hourly check).** The code is on `claude/likikikpa`: the app API reports
      new answers to the account service, which queues a job per account and sends
      a contentless FCM wake-up (`type` and the community actor, nothing else); the
      phone then runs its usual answer check, which stays as the fallback
      (`deploy/README.md` §5.3). The compose file has push on by default, and
      nothing is sent until the host has the key file. The push disclosure in both
      privacy policies is approved (owner, 2026-12-14; `push_provider` in
      `deploy/release-policy-gates.json`). Left: (1) publish the current
      `privacy.html` on the site; (2) on the host, after the move
      to the Docker stack (P0): the Firebase service-account key file and an
      `up -d`, which also runs migration `0017`; (3) ship an app build with the
      receiver: 1.9 has none, and the account service registers only builds that
      say they handle the wake-up, so 1.9 keeps polling and none of its tokens are
      stored; (4) check one real delivery on a phone, and one dead token:
      the sender reads FCM's `UNREGISTERED` from the error body's `details`, a
      shape written from the SDK's behaviour and not yet seen live (a wrong guess
      shows as `fcm_not_found` on the status page and leaves the device
      registered, it never removes a live one).
- [ ] ★ **Check `util/PlantHealth.kt` thresholds against real scan histories.**
      `PlantHealth` turns a plant's scans into the one status the plant header, the
      health card and the room list show. Each scan scores 0 to 100: a healthy
      verdict 50 + 50 × confidence, a disease verdict 50 − 50 × confidence. The
      tunables: only scans from the last 60 days count; no score before 2 of them;
      HEALTHY needs the latest score ≥ 75 (healthy at ≥ 0.5 confidence) and no
      decline; POOR needs the last 2 or more scores < 25 (disease at > 0.5 confidence
      each), the first of them at least a day before the latest, so retakes in one
      sitting confirm nothing;
      a change of 10 points or more against a scan at least 7 days older is a trend,
      less is noise; under a treatment plan, RECOVERING needs ≥ 70 % of due work done
      and a healthy reading or a rising trend. They were reasoned, not measured:
      compare them with a few real plants before trusting a red "Poor condition".
      Android and iOS share 13 synthetic histories in `android/app/src/test/resources/health.csv`
      to check boundary behavior. Real-world calibration is still open.
- [ ] ★ **First run of the iPhone app on a real phone.** Everything in `ios/` was
      written without a Mac: the macOS job proves it compiles and that the demo-mode
      UI tests pass on a simulator, nothing more. Install the unsigned `.ipa` from the
      iOS workflow (signed with your own Apple ID) and walk the list in
      `ios/README.md`, "Not checked on a device": sign-in and registration against the
      live account service, token renewal and the Keychain, a scan end to end, a
      community post and a shared scan, the map's location prompt, notifications,
      Aqua on the LiteRT runtime against the Android build on the same photos, and
      the layout with large text. Fix what it shows before anything else on iPhone.
      Checked by hand off a phone on 2026-12-15, with scratch harnesses that are not in
      the repository: the app's account engine ran register, code, nickname, relaunch
      with token rotation, logout, sign-in, password reset and deletion against the
      account service's test application; every scan and community request the app
      builds was accepted by the app API's test client and every answer decoded with
      the app's models; the public production reads (capabilities, feed, a thread,
      spaces, map, heatmap, a helper profile, the Aqua manifest and its digests)
      decoded too. Nothing keeps the Swift models in step with the server after that:
      `tests/app_contract.py` reads only the Kotlin DTOs.
- [ ] ★ **Yandex ID on iPhone: try it with a real login.** The app asks Yandex for a
      token in the system web sheet with the Android app's client id and the
      custom-scheme redirect of Yandex's Android library
      (`yx<client id>:///auth/finish?platform=android`), then calls the same
      `auth/yandex/exchange`. Nothing was registered for iPhone. Untried: whether
      Yandex accepts that redirect for a request that does not come from the Android
      app. If it does not, the Yandex OAuth client needs an iOS platform of its own
      (the App ID: team prefix and bundle id) and the sign-in has to follow Yandex's
      iOS library.
- [ ] **iPhone gaps against Android** (each is listed in `ios/README.md`): push
      (answers are asked for when the app opens), model update and revocation for
      Aqua, VK ID and linking a second sign-in method, checkout, the Profile switches
      (autosave to the gallery, answer notifications, telemetry, the community photo
      of a scan), the light meter's peak on the plant, Done and Snooze on a reminder
      notification.
      RuStore's subscription restore and the in-app update and review prompts belong
      to Android's stores and are not planned.
      The account service labels every session "Android device"
      (`services/accounts.py`), so an iPhone shows up under that name in the session
      list of both apps until the label follows the client.
- [ ] ★ **App Store, if the iPhone app is to be published.** Needs an Apple
      developer account and signing, a privacy policy and data-disclosure answers
      that describe the iPhone build, and two review rules checked first: the login
      rule (guideline 4.8) if Yandex ID is offered, and the in-app purchase rules
      against the plans screen.

---

## Later — not scheduled

- **2.8, from leaf classifier to plant doctor.** Waits for a stable scorch/nutrient
  boundary. Real-distribution data at scale (production scans; DoctorP already feeds
  starved classes); multi-label (sigmoid head, per-class thresholds and conformal,
  after the boundary is stable, never during); segmentation instead of a box, for
  measured lesion area and severity.
- ★ **Selling Plus and Pro.** Blocked on an owner with a confirmed Gosuslugi
  account. The plans are shown but payment is off (`ProUi.PAYMENTS_OPEN = false`,
  `YOOKASSA_MODE=off`, `RUSTORE_LIFECYCLE_ENABLED` / `RUSTORE_CHECKOUT_ENABLED` off).
  Merged 2026-12-14 from `feature/yookassa-payment-v2`: checkout moved from the RuStore
  pay sheet to a server-owned order ledger for YooKassa (one prepaid period per order,
  no auto-renewal; migration `0016_yookassa_orders`), prices come from one catalog file
  shared by the server and the Android build, and the RuStore SDK only restores earlier
  subscriptions (its validation and callback inbox stay in the code). What exists is the
  ledger and its tests against an injected sandbox provider: the service only starts in
  the `test` environment and the schema accepts sandbox orders only. Opening it needs a
  real provider adapter (HTTP client, keys, webhook address), lifting the sandbox-only
  constraints, a privacy-policy entry for the payment processor, a sandbox purchase test
  and the app switch. A RuStore subscription does not gate checkout (the check was
  removed 2026-12-14: none was ever sold). Open question from the merge review: a way
  out of an unpaid order when a member picks another plan (today: wait until the
  provider expires it). Runbook: `docs/YOOKASSA_DEPLOYMENT.md`. Also a
  decision on the achievement discount: the account service
  already derives 2 % per achievement up to 40 % (`/v1/me/community-reward`). With the
  server setting each order's amount it no longer needs a store product per step, but
  neither the catalog nor the order amount applies it yet.
- ★ **VK ID sign-in.** Blocked on an owner with a confirmed Gosuslugi account.
  Merged and switched off; it also needs VK registration.
- **Ship Aqua's OOD floor** with the first `combined` notebook run after the next app
  release is planned: §5 writes it into the Aqua sidecar (`ood`), and the server
  serves the on-device model straight from the deployed bundle's `aqua/`
  directory. Only apps after 1.9 read it, and the v9 ablation runs are `gamma`-only.
- **Delete `routes_legacy_app.py`** (with `tests/test_legacy_app_routes.py` and
  `tests/fixtures/app_1_9_models.kt`) once few installs still run 1.9, i.e. after the
  next app release: it answers 1.9's retired-feature reads with empty shapes.
- Spider-mite split from `pests` (precision already high).
- More UI languages (server content is already bilingual).
- Expert-human consultation (ties into 2.8 safety escalation; builds on the forum).

---

## Model track: reference

### Synthetic scorch

Owner's choice (2026-11-14): try generated images for the weak class. An independent
review of the first synthetic batch (`scorch_synthetic_100`) found the stage right
(all early, edge-confined) but said do not train on it as it stood: only scorch was
synthetic, so "generator look ⇒ scorch" is easier to learn than the rim; the 100
images are about 10 templates (lesion position tied to species, 10 fixed scenes);
about 20 are ambiguous against healthy / `leaf_spot`; 3 fail the server's blur
statistic and 11 boxes need redrawing.

The v9 minimum round (2026-11-27) settles the rule: AI-generated photos may be up to
5 % of a round's kept photos, always `train_only`, one family per template, spread
across classes, agent-reviewed like any other photo (`server/tools/dataset_round.py`
enforces the cap). A larger synthetic share
would need its own run first: a matched synthetic healthy image per scorch image,
lesion position, extent and colour randomised independently of species, a
`supplement_synthetic` source at reduced weight in no `allowed_sources`, then one
paired `SEED=0` run with real-only evaluation, stopping if healthy false alarms
rise or scorch recall's CI straddles 0.

### Completed in the 2.7.6 batch (2026-12-16)

Closed from P1 and P3 after the 13-arm v9 experiment batch (full ledger and served
holdout comparison in `MODEL_HISTORY.md`):

- **2.7.6 on v9 with the augmentation ablation:** 13 arms run on v9 (`SEED=0` snapshot
  plus gamma seeds 1 and 3); `aug-off` (`serve_parity_v2_geometry_only`) was
  inconclusive on disease F1 (+4.83 pp, CI 1.53 to 9.09, inside the 9.32 pp gamma seed
  range) and doubled healthy false fires (4.04% to 8.08%), so default augmentation stays.
- **Crop-vs-whole gap:** fixed by the area-weighted vote (`SERVE_VOTE =
  area_weighted_mean`, sealed in `classes.json`), lifting the same gamma bundle from
  0.784 to 0.887 accuracy and 0.762 to 0.852 disease F1 (+9.0 pp, CI 4.3 to 16.7), and
  frontier from 0.877 to 0.931 accuracy and 0.873 to 0.924 disease F1 (+5.1 pp, CI 1.8
  to 10.0) on the 653-photo holdout.
- **Frontier resolution:** 336 px adopted so every server family shares one input
  size. On the holdout it ties the matched 224 px control (0.933 accuracy each).
- **Backbone and resolution:** 336 px adopted for gamma (`gamma-336-area`: 92.19%
  accuracy, 91.43% core F1 on the 653-photo holdout); SigLIP 2 (`siglip2-gamma`,
  `siglip2-frontier`) did not beat DINOv2, and dynamic INT8 lost 0.435 / 0.430
  disease F1 against the 0.05 fail limit, so both shipped FP32.
- **`USE_REGISTERS`:** dropped by the owner (no gain on the frozen-feature screen, not
  run on GPU).
- **Domain-robust training objective:** cross-source SupCon at weights 0.1 and 0.3
  (`supcon-w01`, `supcon-w03`) gave no clear gain over default gamma (+1.87 and +1.56
  pp disease F1, both inconclusive inside the seed band).

### Settled — do not retry

Each was run as a single knob and measured; re-proposing costs a run. The scorch
numbers come from the v2 hibiscus arm, a one-species regression alarm that the
2026-08-23 audit withdrew as evidence. So read every row but the last as "do not
retry on the same instrument": a lever may be reopened once T or the v9 holdout can
judge it. Only the temperature row is arithmetic and stays closed.
Rows marked "(2.7.6 v9)" were judged on the 653-photo v9 holdout or dropped by the
owner.

| lever | verdict | why |
|---|---|---|
| `CLASS_LOGIT_BIAS` | dead | best bias inside the 0.12 false-fire ceiling gives hibiscus 0.323; the floor needs 0.417 false-fire |
| regime-aware sampling | falsified | hibiscus 3/31 → 4/31, p=1.000 |
| regime-stratified conformal | falsified | dull stratum already better covered (0.972 vs 0.965) |
| margin-preserving preprocessing | not supported | probe +0.013 vs a +0.03 bar; letterboxing made 2.7.2 worse |
| sampler weights generally | falsified | `kaggle_ornamental` 1.0 → 0.35 left scorch flat, cost healthy recall (McNemar p=0.0074) |
| temperature refitting | impossible | `argmax(z/T) == argmax(z)`; moves confidence only |
| SigLIP 2 backbones (2.7.6 v9) | not supported | no better than DINOv2 on the 653-photo holdout (`siglip2-gamma` +1.83 pp, `siglip2-frontier` -1.89 pp, both inconclusive) and dynamic INT8 lost 0.435 / 0.430 disease F1 (fail limit 0.05) |
| `USE_REGISTERS` (2.7.6) | dropped | dropped by the owner; no gain on frozen features |
| cross-source SupCon 0.1 / 0.3 (2.7.6 v9) | not supported | +1.87 and +1.56 pp disease F1 vs gamma, both inconclusive inside the 9.32 pp seed range |

Run-to-run noise is ~2 pp at `SEED=0`; read any single-knob delta inside it as noise.

---

## Decisions

- **Reliability and safety first.** Precision, honest uncertainty and OOD/blur
  refusal over headline recall/F1.
- **Data over architecture.** The ceiling is data and precision.
- **One species surface.** `SpeciesDetailActivity` only; everything else embeds
  `ui/common/SpeciesInfoCardView`.
- **Knowledge cards are best-effort**, never blocking (LLM + cache, graceful `available:false`).
- **No new disease classes** until the scorch/nutrient boundary is stable.
- **Target store: RuStore.** No Google Play.
- **The app stays at 1.9 for now** (owner's decision, 2026-11-24). No release is
  planned; later app work waits on the branch for the next one.
- **No backups of production data** (owner's decision, 2026-11-14). A lost VDS
  loses the accounts and the community store; there is nothing to restore from.
- **Cost cap is the LLM gateway's own limit** (codex-lb's per-key token/cost
  limits and the pooled accounts' usage limits; OpenRouter is gone since
  2026-11-27); no in-server price ceiling and no dependency lockfile are planned.
- **No retention or training terms are required of the LLM backend** (owner's
  decision, 2026-11-27): the privacy policy says OpenAI processes the requests
  under its own terms.
- **Consented error reports are recorded in production** (2026-11-26); staging
  keeps them off.
- **Release signing runs in CI** (owner's decision, 2026-11-14): the android job
  signs with the permanent key from repository secrets.
- **Yandex is the only external sign-in** (owner's decision, 2026-11-28).
  Email/password is the next auth item (P4).
- **Yandex verification is not pursued** (owner's decision, 2026-11-28): the app
  works unverified.
- **VK ID and subscriptions wait in "Later"**, blocked on an owner with a
  confirmed Gosuslugi account (2026-11-28). VK ID stays switched off.
- **Plus and Pro are shown, not yet sold** (owner's decision, 2026-11-30,
  replacing "PRO is a distant-future idea" of 2026-11-16). The app lists Free,
  Plus and Pro, and the lunar calendar sits behind a glass overlay whose button
  opens the plans; payment stays off (`ProUi.PAYMENTS_OPEN = false`) until
  checkout is live. Daily limits (analyses, larger-model analyses,
  identifications, Plant Doctor messages, care plans): guests 5, 1, 10, 5, 10;
  Free 15, 5, 30, 15, 30; Plus 30, 10, 60, 30, 60; Pro 60, 20, 120, 60, 120.
  Plus and Pro questions rank higher in Community (`forum_posts.priority`).
  Only uncached work counts against the limits.
- **Account data stays on the German VDS** (owner's decision, 2026-11-13).
- **Scans by area are for community members** (owner's decision, 2026-11-22).
  Joining means location access plus sharing; there is no separate sharing switch.
  Worldwide popular counts everyone with consent, anonymously, location or not.
- **Shared scans carry no identity** (2026-11-23): a shared scan opens as a photo
  with its diagnosis, distance and time; no likes, author, profile, report or block.
  Forum blocks keep the blocked-authors list. New posts and answers with photos
  always send training consent; there is no switch.
- **Bilingual data stays in Kotlin where both languages are needed at once**
  (2026-11-24): offline scan cards, disease names and the species catalog are
  saved with each scan in EN and RU from plain-JVM code. `BilingualTablesTest`
  guards them; on-screen text goes to string resources (`StringParityTest`).
  The remaining `isRussian(` calls pick server or stored EN/RU fields.
- **SQLite stores share `server/sqlite_store.py`** (2026-11-24): connection
  setup and `add_column_if_missing`; schema, migrations and pruning stay per
  store. No `PRAGMA user_version`: each store's idempotent checks run once per
  process and are cheap. Telemetry keeps day granularity (it stores only the
  error's day, by design), so it has no rolling-24 h counter to align.
- **Responses are checked against the app, not described in OpenAPI**
  (2026-11-24): `server/tests/app_contract.py` reads the Android DTOs and the
  test client fails any 2xx JSON response from an app route that would not
  decode in the app (49 routes). No `response_model`:
  FastAPI would validate and filter live responses, so a wrong model becomes a
  production 500 or a silently dropped field.
- **One JSON library on Android: kotlinx.serialization** (2026-11-24). Gson is
  gone; `@SerialName` names are unchanged, so rows and cache files written by the
  Gson-era app keep decoding.
- **No Compose migration, single `:app` module.**
- **Stay free and honest.** Calibrated, OOD-aware, offline-capable, privacy-first.
  Diagnosis and Community reading need no account; Community writes need a verified
  Yandex sign-in (email/password is in no released app yet). Posts stay linked to
  the pseudonymous actor until the account is deleted.
- **Not planned:** a first-launch intro video; room-level care defaults
  (`RoomEntity.baselineLux` stays unused).
- **The data loop is local.** Collect and judge offline → Kaggle supplement → notebook pulls it.
  Production data enters it only through a server export bundle that the owner
  processes and labels offline (2026-11-24); no notebook cell reads a server export.

---

## Working agreements

- **Training runs on a rented GPU machine, never locally** (vast.ai, RTX 4090 or 5090,
  about 32 GB RAM and 100 GB disk; a run took ≈20–35 min on the Colab A100 used
  before and is not timed on the new machine yet) via `server/train_notebook.ipynb`. Edit the notebook or pipeline code and hand the
  maintainer the cells.
- **Model choice for delegated work.** Pattern already in the repo → Sonnet 5 (spell
  out scope). New architecture across many files → Opus 5 (`effort: xhigh`; state the
  boundary, don't ask it to double-check). Undecided design → Fable 5, once. Omit
  `thinking`; give intent and constraints.
- **RU string review is a standing gate.** Review the `values-ru/strings.xml` diff on every merge.
- **CI:** see `CLAUDE.md` and the `.github/workflows/ci.yml` header. A branch matching
  no push glob gets no CI (that is how #158–#167 merged unbuilt); any new branch
  automation adds its prefix to the trigger list in the same commit.
