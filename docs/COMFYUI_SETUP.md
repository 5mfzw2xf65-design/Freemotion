# ComfyUI setup

## 1. Install the current 5B profile

Use a recent ComfyUI version with the native Wan 2.2 nodes. Place the following files in the exact directories:

```text
ComfyUI/
  models/
    diffusion_models/
      wan2.2_ti2v_5B_fp16.safetensors
    text_encoders/
      umt5_xxl_fp8_e4m3fn_scaled.safetensors
    vae/
      wan2.2_vae.safetensors
```

The text encoder download should be checked for completeness (for example, by comparing the SHA-256 published by its model host). Do not treat a successful HTTP status alone as proof of a valid model file.

## 2. Start ComfyUI

For a private test environment, start ComfyUI on a reachable interface and port, for example:

```bash
python main.py --listen 0.0.0.0 --port 8188 --lowvram
```

Do not publish port 8188 to the open internet without authentication. Prefer a private VPN/tunnel or an HTTPS reverse proxy that enforces authentication. The iOS app supports an optional Bearer token header; confirm that the chosen proxy accepts that authentication scheme.

## 3. Configure the iOS app

1. Build and install the IPA.
2. Copy the HTTPS base URL of the ComfyUI API (no trailing endpoint path is needed).
3. If your proxy requires a Bearer token, enter it in the API key field.
4. Tap **Bağlantıyı test et**. A successful test means `GET /system_stats` returned a 2xx response.
5. Choose a photo, enter a motion prompt and tap **Video oluştur**.

The app uses these ComfyUI API endpoints:

- `POST /upload/image` — upload the JPEG-converted source photo.
- `POST /prompt` — submit the API-format workflow.
- `GET /history/{prompt_id}` — poll execution status and output metadata.
- `GET /view?filename=...&subfolder=...&type=output` — retrieve the rendered video.

## 4. Hardware and session notes

The 5B workflow is the default because it is substantially more practical on modest GPUs than the 14B two-stage workflow. Actual speed and memory use depend on resolution, frame count, precision, ComfyUI version and other loaded models.

Free hosted notebook sessions can disconnect or expire. Drive can preserve model and output files, but it cannot preserve the active GPU process or guarantee that a generation continues after the runtime stops. For reliable long jobs, use a persistent GPU host with authenticated API access and durable output storage.

## 5. Adding Wan 2.2 I2V A14B later

A14B is a separate profile, not a drop-in replacement for the 5B checkpoint. The official ComfyUI I2V workflow uses both:

- `wan2.2_i2v_high_noise_14B_fp8_scaled.safetensors`
- `wan2.2_i2v_low_noise_14B_fp8_scaled.safetensors`

It also uses the UMT5 text encoder and the Wan 2.1 VAE. Use the official ComfyUI Wan 2.2 I2V workflow and a GPU with sufficient memory. Only then should an A14B profile be added to the app.

## 6. NSFW / custom LoRA support

The app sends the prompt and image to the configured ComfyUI server; it does not itself classify a checkpoint as “uncensored.” A LoRA must be checked for:

- exact base model compatibility (5B vs 14B);
- I2V vs T2V task compatibility;
- High Noise vs Low Noise stage, if applicable;
- required trigger words and strength;
- license and source integrity.

Do not apply an A14B LoRA to the 5B profile or assume a community LoRA works just because its title contains “Wan 2.2.” Add a separate server-side workflow preset after a test render succeeds. Use only lawful, consensual adult material; block sexual content involving minors and non-consensual intimate imagery.
