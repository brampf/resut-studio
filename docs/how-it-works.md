# How Resut Studio works

[Documentation](README.md) · [Install](install.md) · [Use Studio](guide.md)

## Two programs, one job

```mermaid
flowchart LR
  You --> S["<b>Resut Studio</b><br>window, history, saving"]
  S -- "public command line" --> E["<b>Resut Engine</b><br>models, memory, drawing"]
  E -- "progress, then a checked PNG" --> S
  H["Your Hugging Face cache"] --> E
```

Studio is what you see. It calculates nothing itself. Every image comes from
[Resut Engine](https://github.com/brampf/resut-engine), and Studio talks to it through the same
commands that anyone can type in Terminal. It has no private shortcut.

That has a cost and a benefit. You install two things. In return, you can
script everything Studio does, replace either part on its own, and quit Studio without
stopping an image that is being drawn.

## Privacy

- Once Engine and models are in place, creating images works offline.
- Studio sends no usage data and does not look for updates.
- Studio downloads a model only when you ask for it. It never asks for your Hugging Face token.
- Prompts and small previews stay in a private file in Studio's Application Support folder. Saved files stay where you put them.
- Opening the Engine guide or a publisher's terms needs a browser and a connection.

Studio runs the `resut` program you choose, with your account's rights. Choose one you trust.
Studio checks that it is compatible. It cannot check where it came from.

## What Studio checks

Before you see or save an image, Studio compares the PNG with the checksum the Engine reported.
**Details** shows what was used to make it: model version, size, steps, seed and timing.
Studio clears its temporary copies at launch.

## Design choices

- **One window.** A prompt bar, a picture and a history. The Engine and the models are one click away, behind the eye.
- **Full models only.** Studio offers the published precision, no compressed versions.
- **Honest numbers.** Times in the model panel are measurements from a stated Mac, not estimates for yours.
- **Only Apple's frameworks.** SwiftUI, no outside packages, nothing to install beyond Xcode.

## Limits

- Text to image only. No editing, no reference images, no LoRAs.
- Studio keeps up to 200 finished images in its history, and shows one job at a time.
- macOS 27 and Apple silicon are required. [Tested systems](validation/S6-qualification.md#support-matrix)
- English only.
- No ready-made app. You build it with Xcode.
- The Engine decides what fits into memory. Its [limits](https://github.com/brampf/resut-engine/blob/main/docs/limitations.md) apply here too.
