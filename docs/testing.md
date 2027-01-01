# Test Studio

[Documentation](README.md) · [Agent instructions](../AGENTS.md)

| Test | Needs | Command |
|---|---|---|
| Core | Nothing. Uses a stand-in for the Engine | [Build and test](install.md#build-and-test) |
| Interface | A logged-in Mac that nobody uses for five minutes | Below |
| Screenshots | The interface build | Below |
| Real Engine | Engine, model files, GPU | Below |

In public repositories, GitHub builds the app and runs core tests on pushes to `main`,
on pull requests and on manual runs.

## Interface

These tests take over mouse and keyboard. Quit open copies of Studio first.

```sh
xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio UI Tests' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/UI \
  test
```

They use their own empty settings, a stand-in for the Engine and temporary files.

## Screenshots

Build once, then open a prepared state in light or dark and in the default or smallest window:

```sh
xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio UI Tests' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/UI build-for-testing
sh tools/review-models.sh panel dark small
```

Useful scenes are `panel`, `panel-off`, `panel-detail`, `panel-attention`, `settings`, `models-missing`, `models-terms`,
`models-downloading`, `qwen-size` and `qwen-slow`. The script lists all of them. It needs no Engine and does not touch your data.

## Real Engine

Both checks draw images. They use the GPU lock differently.

- Hold the shared GPU lock when running `testRealEngineJourney`. It deliberately force-quits
  its own isolated Engine during generation and restarts it to check recovery.
  Set `TEST_RUNNER_RESUT_STUDIO_REAL_ENGINE=1`, `TEST_RUNNER_RESUT_STUDIO_TEST_ROOT` to an empty folder,
  `TEST_RUNNER_RESUT_STUDIO_TEST_CLI` to the absolute path of `resut` and
  `TEST_RUNNER_RESUT_STUDIO_TEST_STORE` to a private model folder. FLUX.2 klein and Z-Image Turbo must both be usable.
- Release the lock before running `sh tools/check-cached-models.sh path/to/resut`. The script takes the lock itself.
  Set `RESUT_GPU_LOCK` to an existing lock file and `HF_HUB_CACHE` to the absolute path of the shared cache.
  Before drawing, the test requires every model expected for that Engine version.
  Every listed model must be complete in the shared cache with no private model files.

## By hand

Tests check labels, whether Tab reaches the prompt and the visual order of model rows.
Check VoiceOver reading order and these other details by hand.

- Listen to first run, prompt, history, the panel and Settings with VoiceOver. Focus returns after each dialog.
- Look at larger text, increased contrast and Reduce Motion, in light and dark and in the smallest window.
- Create, cancel, save and repeat an image with a real Engine.

## Tested so far

| | |
|---|---|
| Tested | Apple M5 Pro, 64 GB, macOS 27.3, Engine 0.7.0 with all five models, 0.7.1 with FLUX.2 klein and Qwen Turbo |
| Not tested | Other chips, less memory, listening with VoiceOver |
| Not supported | Intel, macOS before 27 |
