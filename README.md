# FreeMotion iOS

FreeMotion is a native iPhone front end for image-to-video generation through a user-managed ComfyUI server. It is designed around the Wan 2.2 TI2V 5B workflow and does not use paid generation APIs.

## Platform
- iOS 16.0+, iPhone 11 and newer
- Bundle ID: `com.freemotion.app`
- Build: GitHub Actions + XcodeGen
- Video generation runs on the configured ComfyUI server, not on the iPhone.

## Current app features
- Select a source image from Photos (JPG, PNG, HEIC).
- Normalize image orientation and upload a high-quality JPEG.
- Write a motion prompt and choose quick prompt suggestions.
- Choose Quick, Balanced or High output profiles.
- Configure resolution, frame count, FPS, sampling steps, CFG, seed and negative prompt.
- Configure a ComfyUI HTTPS/HTTP base URL and optional Bearer token.
- Test the server through `/system_stats`.
- Submit the Wan 2.2 TI2V 5B API workflow.
- Receive live sampler progress over the ComfyUI WebSocket API when supported by the server.
- Poll job history as a fallback, interrupt an active server job, download and validate MP4 output.
- Preview the result and share/save it through the iOS share sheet.
- Remember server URL and generation profile settings on device. The Bearer token is kept in memory only.

## Built-in model profile
The app targets these ComfyUI model files:
- `wan2.2_ti2v_5B_fp16.safetensors`
- `umt5_xxl_fp8_e4m3fn_scaled.safetensors`
- `wan2.2_vae.safetensors`

Default Balanced profile: 544×304, 17 frames, 6 FPS, 20 sampling steps, CFG 5.0.
Quick profile: 512×288, 17 frames, 6 FPS, 12 steps.
High profile: 640×352, 25 frames, 8 FPS, 24 steps.

The High profile may exceed the VRAM or time budget of free-tier GPUs such as a T4. Start with Quick or Balanced on limited hardware. More steps/resolution do not guarantee better temporal consistency; results depend on model files, ComfyUI version, VRAM and prompt.

## ComfyUI setup
Install a recent ComfyUI version with native Wan 2.2 nodes and place the files in:
```
ComfyUI/models/diffusion_models/wan2.2_ti2v_5B_fp16.safetensors
ComfyUI/models/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors
ComfyUI/models/vae/wan2.2_vae.safetensors
```
Start ComfyUI on a reachable interface, for example:
```bash
python main.py --listen 0.0.0.0 --port 8188 --lowvram
```
Do not expose an unauthenticated ComfyUI port to the public internet. Prefer a private VPN/tunnel or HTTPS reverse proxy with authentication. The app supports a Bearer token header if the proxy accepts it.

In the app, paste the HTTPS base URL (without `/system_stats` or another endpoint), test the connection, choose a photo and generate.

## Important limitations
- The built-in profile is Wan 2.2 TI2V 5B, not the separate Wan 2.2 I2V A14B High/Low Noise model pair.
- A14B requires separate checkpoints, the official two-stage workflow and sufficient high-memory GPU hardware. It is not silently selectable in this app.
- WebSocket progress depends on the configured proxy forwarding WebSocket connections. If not, history polling still reports job state, but cannot show exact sampler percentage.
- The app must remain active while polling. Automatic background job recovery and persistent hosted GPU sessions are not provided.
- Free Colab runtimes and Quick Tunnel URLs are temporary; the app cannot keep them alive after the provider ends the session.
- Only use images you have permission to process. Follow applicable laws and model licenses.

## Build unsigned IPA
1. Open the repository Actions tab.
2. Run **Build unsigned iOS IPA** on `main`, or push a change to the app source.
3. Download the `FreeMotion-unsigned-ipa` artifact.
4. Sign the IPA with AltStore, Sideloadly or another signing workflow before installing it.

GitHub Actions creates an unsigned IPA. It does not create an Apple signing certificate or provisioning profile.


## Kaggle backend notebook

Use the single-cell setup at [`notebooks/FreeMotion_OneClick_Kaggle.ipynb`](notebooks/FreeMotion_OneClick_Kaggle.ipynb). It prepares an isolated ComfyUI + Raylight environment, installs Raylight dependencies while pinning the existing PyTorch/CUDA stack, locates or downloads the three Wan 2.2 TI2V-5B files, starts ComfyUI in low-VRAM mode, verifies the Raylight API nodes, and creates a temporary HTTPS Quick Tunnel. The notebook is designed to be run as one code cell; it checks free disk before downloading weights and prints startup logs automatically on failure.

The iOS client now checks `/object_info`: when Raylight nodes are present, it sends a Raylight `RayInitializer` + `RayUNETLoader` + `XFuserKSamplerAdvanced` workflow with FSDP enabled for two GPUs; otherwise it retains the standard single-GPU Wan 2.2 TI2V-5B workflow. Kaggle Internet and GPU must be enabled. The two T4 VRAM pools are not one unified card; Raylight FSDP shards model weights between workers. Kaggle sessions and Quick Tunnel URLs are temporary. **Important:** the notebook preserves Kaggle's preinstalled PyTorch version; Raylight documents PyTorch 2.8.1 as its recommended FSDP version, so FSDP runtime compatibility with Kaggle's current PyTorch build has not yet been live-validated. The older multi-cell notebook is retained for reference.


## Experimental dual-T4 Raylight notebook

A separate earlier multi-cell Raylight lab notebook is available at [`notebooks/FreeMotion_DualT4_Raylight.ipynb`](notebooks/FreeMotion_DualT4_Raylight.ipynb) for reference. The one-click notebook above is now the intended entry point.
