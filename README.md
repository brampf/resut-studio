<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Resut Studio icon, a closed eye in layered paper">
</p>

<h1 align="center">Resut Studio</h1>

<p align="center">
  <b>Describe a picture. Your Mac draws it.</b><br>
  A small, native Mac app for creating images with AI, entirely on your own computer.
</p>

<p align="center">
  <a href="#what-you-can-do">Features</a> ·
  <a href="#get-started">Get started</a> ·
  <a href="docs/README.md">Documentation</a> ·
  <a href="https://github.com/brampf/resut-engine">Engine</a> ·
  <a href="https://github.com/brampf/resut-benchmark">Benchmark</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/studio-dark.png">
    <img src="docs/images/studio-light.png" width="860" alt="Resut Studio showing a picture, its description and a history of earlier pictures">
  </picture>
</p>

No account, no subscription, and no one reading along. Type what you would like to see,
press Return, and a little later the picture is there. Everything happens on your Mac, even
without an internet connection once you have a model.

Studio is the friendly face. The drawing is done by
**[Resut Engine](https://github.com/brampf/resut-engine)**, which we wrote from scratch in Swift and
Metal for Apple silicon.

## What you can do

- **Create.** Choose a shape and size up to 2560 × 1440, watch the progress, cancel at any time. Meanwhile you can look at
  other pictures or write the next description.
- **Look back.** Studio remembers your last 200 pictures with their descriptions. Save the ones you want to keep: after a
  while the Engine deletes its full-size copies, and a small preview remains.
- **Repeat.** Every picture comes with its recipe: model, size, steps and seed. With the same Engine, the same recipe
  gives the same picture. Or change a few words and compare.
- **Share.** Save as PNG, drag it into another app, copy it or use the Share menu.
- **Switch models.** Five models, each with strengths of its own.

## The models, one click away

<p align="center">
  <img src="docs/images/panel-light.png" width="49%" alt="The Engine and models panel in light appearance">
  <img src="docs/images/panel-dark.png" width="49%" alt="A model page in dark appearance">
</p>

Click the eye in the toolbar. You see whether the Engine is running and which models are on
your Mac. Each has a page with what it is good at, how long a description may be and what you may use it
for. Studio tells you if a model may need more memory than your Mac has, before you download it.

| Model | Good at | Speed | You may use it for |
|---|---|---|---|
| FLUX.2 klein | Everyday pictures | Fastest | Anything, Apache 2.0 |
| Z-Image Turbo | Fine surfaces and light | Fast | Anything, Apache 2.0 |
| Qwen-Image-2.1 Turbo | Lettering, portraits, hands | Medium | Research and evaluation only |
| FLUX 3 Image Klein | Lettering, detailed scenes | Slower | Mostly non-commercial |
| Qwen-Image-2.1 | The original 40-step Qwen model | Slowest | Research and evaluation only |

How many seconds that means depends on your Mac.
[Measured times on our test Mac](https://github.com/brampf/resut-engine/blob/main/docs/performance.md)

If you already use Hugging Face models, Studio finds the ones it supports. Nothing is copied.

## Get started

You need an Apple silicon Mac with **macOS 27**, **Xcode 27.3** and room for a model, 16 to 33 GB.
We tested on a Mac with 64 GB of memory. There is no ready-made app to download. You build both parts yourself, which takes a
few commands.

**1. Build the Engine**

```sh
git clone https://github.com/brampf/resut-engine.git
cd resut-engine
mkdir -p build
export RESUT_GPU_LOCK="$PWD/build/engine.lock"
sh swift/build.sh
sh swift/install.sh "$PWD/build/engine-0.7.1"
cd ..
```

**2. Build Studio**

```sh
git clone https://github.com/brampf/resut-studio.git
cd resut-studio
xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -configuration Release -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData build
open 'build/DerivedData/Build/Products/Release/Resut Studio.app'
```

**3. Connect them.** Click **Choose Engine…** and select `resut` in the Engine's `build/engine-0.7.1` folder.

**4. Get a model.** Click the eye, choose **FLUX.2 klein** and download it, about 16 GB.

**5. Describe something** and press Return.

Stuck? [Detailed installation](docs/install.md) · [Getting models and solving problems](docs/models.md)

## The Resut family

| | What it does |
|---|---|
| [**Resut Engine**](https://github.com/brampf/resut-engine) | Draws the pictures. Written from scratch in Swift and Metal. Studio needs it. |
| **Resut Studio** (here) | The Mac app. |
| [**Resut Benchmark**](https://github.com/brampf/resut-benchmark) | Measures how fast the Engine is, compared with earlier versions and other tools. |

Studio uses only the Engine's public command line, so you can script whatever it does.
[How it works](docs/how-it-works.md)

## Good to know

- Studio creates pictures from text. It cannot edit photos.
- Each model has its own license, and two are for research and evaluation only. Studio shows the terms next to the model.
- Studio sends no usage data. It goes online only when you download a model or open a link.
- Large pictures need a lot of memory. If one does not fit, Studio suggests a smaller size.

[Privacy, design choices and limits](docs/how-it-works.md)

## Documentation

| | |
|---|---|
| [Install](docs/install.md) | Build, connect the Engine, update, remove |
| [Use Studio](docs/guide.md) | Create, save and repeat pictures, history, shortcuts |
| [Models](docs/models.md) | Get, check and remove models, and what the messages mean |
| [How it works](docs/how-it-works.md) | Privacy, parts, design choices, limits |

For contributors: [requirements](docs/requirements/Resut_Studio_Requirements.md) ·
[design](DESIGN.md) · [decisions](docs/adr/README.md) · [testing](docs/testing.md) · [plan](PLAN.md) · [agent instructions](AGENTS.md)

AI agents wrote the code, and a person made the decisions. [How Resut was made](https://github.com/brampf/resut-engine/blob/main/docs/development-process.md)

<sub>The pictures in the screenshots were made with Resut Engine, using FLUX.2 klein and Z-Image Turbo.</sub>

[Changes](CHANGELOG.md) · [MIT License](LICENSE) · [Notices](THIRD_PARTY_NOTICES.md)
