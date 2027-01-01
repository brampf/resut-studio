# The Engine and models panel

[Documentation](README.md) · [Install](install.md) · [Use Studio](guide.md)

Click the eye in the toolbar, choose **Model → Manage Models…** or press
Shift-Command-M. The panel shows whether the Engine is running. Use the
switch to start or stop it. Studio asks before stopping a busy Engine.
Confirming a stop during creation cancels Studio’s current image.

**On this Mac** lists ready models and active downloads. A checkmark marks
the model in use. Open a row to see the latest preview for that revision,
its strengths, prompt limit, image terms and files. **Use This Model** makes
the same selection as the prompt menu. Leaving a model page cancels its
download check. An active transfer continues. Escape returns to the list, then
closes the panel. With the Engine running, **largest here** estimates the
largest preset within its reported memory budget and image limits.
The Engine checks the actual request when you create an image.

**Does my Mac have enough memory?** An orange triangle in the list means that this model may not create every size on your
Mac. The line beside it names the largest one. With Engine 0.7.1 or later you see this before you download a model.
It is an estimate for the longest possible description, so a little more may work.

From fastest to slowest: FLUX.2 klein, Z-Image Turbo, Qwen-Image-2.1 Turbo, FLUX 3 Image Klein, Qwen-Image-2.1.
Studio shows no seconds, because they depend on your Mac.
[Measured times on our test Mac](https://github.com/brampf/resut-engine/blob/main/docs/performance.md)

**How long may a description be?** Models count *tokens*, which are pieces of words. English text has about four tokens
for every three words. This needs Engine 0.7.1 or later.

| Model | Tokens | English words, roughly | Longer descriptions |
| --- | ---: | ---: | --- |
| FLUX.2 klein | 500 | 400 | The end is ignored |
| Z-Image Turbo | 504 | 400 | The end is ignored |
| FLUX 3 Image Klein | 8,184 | 6,000 | Refused |
| Qwen-Image-2.1 and Turbo | 8,183 | 6,000 | Refused |

Both Qwen models are for **research and evaluation only**. The prompt bar
keeps the restriction and terms link visible. If a direction or pose is
wrong, turn off **Keep the same seed** in **More Options** and create again.

The first check reads every model file once and can take a few minutes. Later checks are quick.
You can type your prompt, cancel or retry. Studio checks again when you return
to the app. In the panel, press Command-R to refresh. Loading a model into
memory or unloading it leaves it ready. If the selected model
disappears during creation, Studio waits until the job ends before changing
the selection and telling you what changed.

- **Get** means the full model is missing, even if you have an older 8-bit or 4-bit copy.
- For **Incomplete**, choose **Download Missing Files** if offered. The
  plan shows how much remains. If a file conflicts with the required version,
  the Engine cannot replace it. Review **Move to Trash…** and its warning
  about other apps before downloading the model again.
- For **Can’t be read**, check folder access and the Hub cache location in
  **Settings → Folders**, then choose **Refresh**. Restart the Engine if it
  was started with a different folder.

### Getting models

- For **FLUX.2 klein** and **Z-Image Turbo**, open the model or use
  **Add from Link**, enter a Hugging Face link or `owner/name`, and click
  **Check Link**. Review the license, actual transfer and space needed before
  confirming. The download button shows how much is left to transfer.
  **Cancel** keeps completed work for **Resume**. Closing the panel leaves
  the operation running. The Engine publishes verified files to the shared cache.
- For **FLUX 3 Image Klein**, request access and accept the
  [FLUX Kommunity License v1.0 on Hugging Face](https://huggingface.co/black-forest-labs/flux-3-image-klein).
  In the panel, choose **Copy Command** and run it in Terminal with the
  [Hugging Face CLI](https://huggingface.co/docs/huggingface_hub/en/guides/cli)
  signed in to your authorized account. It downloads the required revision
  to the shared cache and skips optional variants. Resut finds the model
  automatically when you return. Studio never asks for a token or downloads FLUX 3.
- For **Qwen**, read the agreement for your model. If the terms allow
  your use, choose **Copy Command** in the panel and run it in Terminal
  with the Hugging Face CLI. Use the same cache as Studio, then return
  to Studio or press Command-R in the panel.

  Turbo requires 18 files (32.45 GB). The command skips preview images.
  [Turbo research license](https://huggingface.co/Qwen/Qwen-Image-2.1-Turbo/blob/fc13ba1986fcb905854dc8de2f52eee395f49b5b/LICENSE)

  ```sh
  hf download Qwen/Qwen-Image-2.1-Turbo --revision fc13ba1986fcb905854dc8de2f52eee395f49b5b --exclude 'assets/*'
  ```

  Base requires 27 files (33.13 GB). The Engine ignores the QR image.
  [Base research license](https://huggingface.co/Qwen/Qwen-Image-2.1/blob/d26bb61231c349cf6b7896fa83353113880e1ba3/LICENSE)

  ```sh
  hf download Qwen/Qwen-Image-2.1 --revision d26bb61231c349cf6b7896fa83353113880e1ba3
  ```

### Storage and removal

The panel total counts the models in its list. **Settings → Folders** shows
the size of the whole shared cache. Each model page separates shared and private files. **Settings → Folders**
also shows the cache location.
The **More** menu lets you remove a private version. Studio lists 8-bit and
4-bit versions with their sizes so you can reclaim their space. Engine 0.3
and 0.4 can still create these versions through the CLI. Engine 0.5.0
retired their creation and use. Studio generates with full models
across all supported Engine versions.
The **More** menu also offers removal of private originals, partial downloads or
all Resut files for that model. When a change needs a restart, Studio asks
first, checks the Engine is idle and restarts it afterward. Studio checks
whether the model remains ready after removal.

**Move to Trash…** moves the confirmed cache repository, including its
other revisions. Other apps may need those files. Shared blobs outside that
folder stay in place. Space is freed after emptying the Trash. Copies that share data on disk
can take up less space than the listed sizes. Cache cleanup can
also remove snapshots. Studio announces a replacement selection if a model
disappears. Saved history remains available.
