# Resut Studio 0.1.0 release notes

Historical draft. This version was never published separately. See the
[0.3.0 release notes](S12-release-notes.md) for current compatibility.

Resut Studio is a native macOS app for generating images locally with Resut Engine.
Create starts the Engine when needed. Search the history sidebar for earlier
images or open Details for reported performance and reproduction. Studio
saves, shares and copies verified PNGs. Models installs and removes the two
supported models in Full quality, 8-bit or 4-bit precision. Engine and Storage
settings manage the selected build, shared cache and local image history.

Build Studio with Xcode 27 on an Apple Silicon Mac with macOS 27 or later. Follow the
[README](../../README.md). You also need a locally built Resut Engine
`>=0.1.0, <0.2.0`. Models come from Hugging Face or its local cache, after you confirm the
download size. This release contains source code only.
Studio has no updater, sends no telemetry and works offline once the Engine and its models
are ready.

The reference results cover Apple M5 Pro, 64 GB, macOS 27.3, with FLUX.2 Klein 4B and
Z-Image-Turbo in BF16. FLUX.2 Klein 4B was also run in 8-bit and 4-bit. Other configurations are unverified. Listening with VoiceOver,
larger text, increased contrast and reduced motion are not checked. See the
[support matrix](S6-qualification.md#support-matrix) and the
[changelog](../../CHANGELOG.md).
