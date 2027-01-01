# Resut Studio 0.3.0 release notes

**2026-12-29 · Source only.** First tagged version, `v0.3.0`. The earlier
0.1.0 work is included.

Resut Studio is a native macOS app for generating images locally with
Resut Engine. Choose a model, describe an image and click **Create**.
Studio shows elapsed time and progress, keeps a searchable history and
lets you save, copy or share verified PNGs.

Build Studio with Xcode 27 on an Apple Silicon Mac running macOS 27 or
later. Follow the [README](../../README.md). Build Resut Engine
`>=0.3.0, <0.4.0` separately and select its `resut` executable in Studio.
If you used an earlier build, your settings and history remain in place.
Studio ships as source only, sends no telemetry and works offline once
the Engine and models are ready.

The S12 Models window listed the Engine's supported models, including FLUX.2 klein,
Z-Image Turbo and FLUX 3 Image Klein. For FLUX 3, first accept the
[publisher's terms](https://huggingface.co/black-forest-labs/flux-3-image-klein)
and download the pinned snapshot to the shared Hugging Face cache. Studio
never asks for a token. With a cache-aware Engine build, all three models
can run directly from verified snapshots. Models offers downloads and
optional smaller versions for FLUX.2 and Z-Image.

FLUX 3 uses 16 fixed steps and works best with full scene descriptions.
Engine 0.3.0 accepts up to 8,192 rendered tokens. All three models offer
QHD. Larger FLUX 3 images can take considerably longer than the default
1024 × 1024 image. See the [measured times](S12-new-models.md#flux-3-cold-runs).

Earlier [hardware checks](S6-qualification.md#support-matrix) covered
FLUX.2 klein and Z-Image Turbo on an Apple M5 Pro with 64 GB and macOS
27.3. The [0.3.0 validation record](S12-new-models.md) distinguishes mock
checks from live runs. Those runs predate the [direct cache changes](S13-cached-models.md).
A live run then used all three models directly from the shared cache, and
all 14 mock UI journeys passed. Spoken VoiceOver, larger text,
increased contrast and reduced motion remain unverified.
See the [changelog](../../CHANGELOG.md).
