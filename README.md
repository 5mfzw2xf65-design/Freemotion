# FreeMotion iOS

FreeMotion is an iOS front end for image-to-video generation through a user-managed ComfyUI server.

## Platform

- Minimum iOS: **16.0**
- Target: iPhone 11 and newer
- Bundle ID: `com.freemotion.app`
- Build: GitHub Actions + XcodeGen
- Generation happens on the configured ComfyUI server, not on the iPhone.

## Current app features

- Select a starting image from Photos (JPG, PNG, HEIC supported by PhotosPicker).
- Enter an image-to-video motion prompt.
- Configure a ComfyUI base URL and optional Bearer token.
- Test the ComfyUI `/system_stats` endpoint.
- Upload the image through `/upload/image`.
- Submit a Wan 2.2 TI2V 5B API workflow to `/prompt`.
- Poll `/history/{prompt_id}`, download the MP4 from `/view`, preview it and share/save it.
- Remember the server URL on the device. The optional token is not persisted.

## Current generation profile

The built-in API workflow targets the ComfyUI Wan 2.2 TI2V 5B model:

- `wan2.2_ti2v_5B_fp16.safetensors`
- `umt5_xxl_fp8_e4m3fn_scaled.safetensors`
- `wan2.2_vae.safetensors`

Default output profile: 512×288, 17 frames, 6 FPS. These are conservative starter settings and can be adjusted in a later settings panel.

See [ComfyUI setup and deployment](docs/COMFYUI_SETUP.md).

## Important model distinction

The built-in profile is Wan 2.2 **TI2V 5B**, which supports both text-to-video and image-to-video. It is not the separate Wan 2.2 I2V A14B High/Low Noise model pair. A14B support requires the matching model files, the official 14B I2V workflow, and a compatible high-memory GPU server. Do not select A14B in the app unless that backend workflow has been installed and tested.

NSFW/uncensored LoRAs are not bundled or automatically downloaded. LoRA compatibility must be verified against the exact base model, noise stage, license and ComfyUI node workflow before enabling a model preset.

## API and security

- Use HTTPS for remote servers.
- Do not expose an unauthenticated ComfyUI port directly to the public internet.
- Use a private tunnel, authenticated reverse proxy, or VPN. If the proxy uses Bearer authentication, enter its token in the app.
- A Colab runtime and its public proxy are temporary; the app cannot keep a free Colab session alive after the provider disconnects it.
- Uploaded photos are sent to the ComfyUI server you configure. Only use images you have permission to process.

## Build unsigned IPA

1. Open the repository's **Actions** tab.
2. Select **Build unsigned iOS IPA**.
3. Run the workflow on `main`.
4. Download `FreeMotion-unsigned-ipa` from the workflow artifacts.
5. Sign the IPA with AltStore, Sideloadly, or another signing workflow before installing it on an iPhone.

The GitHub Actions workflow creates an unsigned IPA; it does not create an Apple signing certificate or provisioning profile.

## Current limitations / next steps

- The app currently ships one verified workflow profile (Wan 2.2 TI2V 5B).
- A14B I2V High/Low Noise, LoRA selection, job resume/history, cloud storage, and persistent hosted GPU deployment are not yet implemented.
- The app polls while the app remains active. If iOS suspends the app or the server session ends, the generation may continue on the server, but automatic background recovery is not yet implemented.
