import Foundation
import UIKit

enum FreeMotionError: LocalizedError {
    case invalidServer, invalidResponse, http(Int, String), missingPromptID
    case generationFailed(String), videoNotFound, cancelled

    var errorDescription: String? {
        switch self {
        case .invalidServer: return "Geçerli bir ComfyUI sunucu adresi gir."
        case .invalidResponse: return "Sunucudan beklenmeyen yanıt alındı."
        case .http(let code, let message): return "HTTP \(code): \(message)"
        case .missingPromptID: return "ComfyUI iş kimliği döndürmedi."
        case .generationFailed(let message): return "Üretim başarısız: \(message)"
        case .videoNotFound: return "İş tamamlandı ancak video çıktısı bulunamadı."
        case .cancelled: return "Üretim iptal edildi."
        }
    }
}

struct MotionSettings {
    var width: Int = 544
    var height: Int = 304
    var frames: Int = 17
    var fps: Double = 6
    var steps: Int = 20
    var cfg: Double = 5
    var seed: Int = -1
    var negativePrompt: String = "different person, different scene, scene replacement, identity change, altered face, altered clothing, changed background, low quality, blurry, distorted, deformed, flicker, extra limbs, malformed hands, text, watermark"
}

struct GenerationProgress {
    let message: String
    let fraction: Double?
}

struct ComfyUIClient {
    let baseURL: URL
    let bearerToken: String?

    init(server: String, bearerToken: String? = nil) throws {
        let cleaned = server.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: cleaned), let scheme = url.scheme?.lowercased(),
              ["https", "http"].contains(scheme), url.host != nil else { throw FreeMotionError.invalidServer }
        self.baseURL = url
        self.bearerToken = bearerToken?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true ? nil : bearerToken
    }

    private func endpoint(_ path: String) -> URL { baseURL.appendingPathComponent(path) }

    private func makeRequest(_ url: URL, method: String = "GET", timeout: TimeInterval = 60) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        if let bearerToken { request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization") }
        return request
    }

    func checkConnection() async throws -> String {
        let (data, response) = try await URLSession.shared.data(for: makeRequest(endpoint("system_stats")))
        try validate(response, data: data)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let devices = json?["devices"] as? [[String: Any]]
        let deviceName = devices?.first?["name"] as? String
        return deviceName.map { "Bağlantı başarılı · \($0)" } ?? "ComfyUI bağlantısı başarılı."
    }

    func interrupt() async throws {
        let (data, response) = try await URLSession.shared.data(for: makeRequest(endpoint("interrupt"), method: "POST"))
        try validate(response, data: data)
    }

    func generate(image: UIImage, prompt: String, settings: MotionSettings,
                  progress: @escaping (GenerationProgress) -> Void) async throws -> URL {
        progress(.init(message: "Fotoğraf hazırlanıyor…", fraction: 0.02))
        let normalized = normalize(image)
        guard let imageData = normalized.jpegData(compressionQuality: 0.96) else { throw FreeMotionError.invalidResponse }
        let filename = "freemotion_\(UUID().uuidString).jpg"
        // Match the latent canvas to the source photo's aspect ratio. The stock Wan
        // I2V latent node resizes the start image to this canvas; a fixed 16:9 canvas
        // can crop portrait photos and make the generated scene drift.
        let imageSettings = settingsPreservingAspect(of: normalized, settings: settings)
        let uploadedName = try await uploadImage(imageData, filename: filename)

        let clientID = UUID().uuidString
        let socket = makeWebSocket(clientID: clientID)
        socket?.resume()
        let socketTask = socket.map { task in
            Task {
                while !Task.isCancelled {
                    do {
                        let message = try await task.receive()
                        let data: Data
                        switch message {
                        case .data(let value): data = value
                        case .string(let value): data = Data(value.utf8)
                        @unknown default: continue
                        }
                        guard let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                              let type = event["type"] as? String,
                              let payload = event["data"] as? [String: Any] else { continue }
                        if type == "progress", let value = payload["value"] as? Double,
                           let maximum = payload["max"] as? Double, maximum > 0 {
                            let fraction = min(0.98, max(0.03, value / maximum))
                            progress(.init(message: "Wan 2.2 kareleri işliyor…", fraction: fraction))
                        } else if type == "executing" {
                            progress(.init(message: "Wan 2.2 iş akışı çalışıyor…", fraction: nil))
                        }
                    } catch { break }
                }
            }
        }

        defer {
            socketTask?.cancel()
            socket?.cancel(with: .normalClosure, reason: nil)
        }

        progress(.init(message: "Wan 2.2 iş akışı kuyruğa gönderiliyor…", fraction: 0.03))
        let promptID = try await enqueue(imageName: uploadedName, text: prompt, settings: imageSettings, clientID: clientID)
        progress(.init(message: "Video üretiliyor…", fraction: 0.05))
        let videoInfo = try await waitForVideo(promptID: promptID, progress: progress)
        progress(.init(message: "Video indiriliyor…", fraction: 0.99))
        let url = try await downloadVideo(videoInfo)
        progress(.init(message: "Video hazır.", fraction: 1))
        return url
    }

    private func normalize(_ image: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    private func settingsPreservingAspect(of image: UIImage, settings: MotionSettings) -> MotionSettings {
        let sourceSize = image.size
        guard sourceSize.width > 0, sourceSize.height > 0 else { return settings }
        let aspect = sourceSize.width / sourceSize.height
        let pixelBudget = Double(settings.width * settings.height)
        let rawWidth = sqrt(pixelBudget * aspect)
        let rawHeight = sqrt(pixelBudget / aspect)
        func aligned(_ value: Double) -> Int {
            let rounded = Int((value / 16.0).rounded()) * 16
            return min(1024, max(256, rounded))
        }
        var adjusted = settings
        adjusted.width = aligned(rawWidth)
        adjusted.height = aligned(rawHeight)
        return adjusted
    }

    private func makeWebSocket(clientID: String) -> URLSessionWebSocketTask? {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        components?.scheme = baseURL.scheme == "https" ? "wss" : "ws"
        let basePath = components?.path ?? ""
        components?.path = basePath.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/ws"
        components?.queryItems = [URLQueryItem(name: "clientId", value: clientID)]
        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        if let bearerToken { request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization") }
        return URLSession.shared.webSocketTask(with: request)
    }

    private func uploadImage(_ data: Data, filename: String) async throws -> String {
        let boundary = "Boundary-\(UUID().uuidString)"
        var request = makeRequest(endpoint("upload/image"), method: "POST", timeout: 180)
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"image\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: image/jpeg\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body
        let (responseData, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: responseData)
        guard let json = try JSONSerialization.jsonObject(with: responseData) as? [String: Any],
              let name = json["name"] as? String else { throw FreeMotionError.invalidResponse }
        return name
    }

    private func enqueue(imageName: String, text: String, settings: MotionSettings, clientID: String) async throws -> String {
        // Prefer the distributed Raylight graph when the connected ComfyUI exposes its nodes.
        // Keep the stock Wan 2.2 graph as a backwards-compatible fallback.
        let raylightAvailable = await supportsRaylight()
        let graph = makeWorkflow(imageName: imageName, prompt: text, settings: settings, useRaylight: raylightAvailable)
        let body: [String: Any] = ["prompt": graph, "client_id": clientID]
        var request = makeRequest(endpoint("prompt"), method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let id = json?["prompt_id"] as? String else {
            throw FreeMotionError.generationFailed(String(data: data, encoding: .utf8) ?? "Bilinmeyen yanıt")
        }
        return id
    }

    private func waitForVideo(promptID: String, progress: @escaping (GenerationProgress) -> Void) async throws -> [String: String] {
        let deadline = Date().addingTimeInterval(60 * 60)
        while Date() < deadline {
            try Task.checkCancellation()
            try await Task.sleep(nanoseconds: 2_000_000_000)
            let (data, response) = try await URLSession.shared.data(for: makeRequest(endpoint("history/\(promptID)")))
            try validate(response, data: data)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let job = root[promptID] as? [String: Any] else { continue }
            if let status = job["status"] as? [String: Any] {
                let state = status["status_str"] as? String ?? ""
                if state == "error" {
                    throw FreeMotionError.generationFailed(status["messages"].map { String(describing: $0) } ?? "ComfyUI hata bildirdi.")
                }
                if state == "success" || status["completed"] as? Bool == true {
                    if let info = findVideo(in: job["outputs"]) { return info }
                    throw FreeMotionError.videoNotFound
                }
            }
            if let info = findVideo(in: job["outputs"]) { return info }
            progress(.init(message: "Sunucu işi yürütüyor…", fraction: nil))
        }
        throw FreeMotionError.generationFailed("Sunucudan 60 dakika içinde tamamlanma yanıtı gelmedi.")
    }

    private func findVideo(in value: Any?) -> [String: String]? {
        guard let dictionary = value as? [String: Any] else { return nil }
        for nodeValue in dictionary.values {
            guard let node = nodeValue as? [String: Any] else { continue }
            for key in ["videos", "gifs", "images"] {
                guard let files = node[key] as? [[String: Any]] else { continue }
                for file in files {
                    guard let filename = file["filename"] as? String else { continue }
                    let lower = filename.lowercased()
                    let isVideo = key == "videos" || key == "gifs"
                        || (file["metadata"] as? [String: Any])?["kind"] as? String == "video"
                        || lower.hasSuffix(".mp4") || lower.hasSuffix(".webm") || lower.hasSuffix(".mov")
                    if isVideo {
                        return ["filename": filename, "subfolder": file["subfolder"] as? String ?? "",
                                "type": file["type"] as? String ?? "output"]
                    }
                }
            }
        }
        return nil
    }

    private func downloadVideo(_ info: [String: String]) async throws -> URL {
        var components = URLComponents(url: endpoint("view"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "filename", value: info["filename"]),
            URLQueryItem(name: "subfolder", value: info["subfolder"] ?? ""),
            URLQueryItem(name: "type", value: info["type"] ?? "output")
        ]
        let request = makeRequest(components.url!, timeout: 600)
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        guard data.count > 1024, String(data: data[4..<8], encoding: .ascii) == "ftyp" else {
            throw FreeMotionError.invalidResponse
        }
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("FreeMotion-\(UUID().uuidString).mp4")
        try data.write(to: destination, options: .atomic)
        return destination
    }

    private func validate(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw FreeMotionError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw FreeMotionError.http(http.statusCode, String(data: data.prefix(1200), encoding: .utf8) ?? "Sunucu hatası")
        }
    }

    private func supportsRaylight() async -> Bool {
        do {
            let (data, response) = try await URLSession.shared.data(for: makeRequest(endpoint("object_info"), timeout: 20))
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
            return object["RayInitializer"] != nil && object["RayUNETLoader"] != nil
                && object["XFuserKSamplerAdvanced"] != nil && object["RayModelSamplingSD3"] != nil
        } catch {
            return false
        }
    }

    private func makeWorkflow(imageName: String, prompt: String, settings: MotionSettings,
                              useRaylight: Bool = false) -> [String: Any] {
        let userMotion = prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Subtle natural movement and a gentle camera motion."
            : prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let positive = "Animate the uploaded photograph itself. Use it as the exact first-frame composition and visual reference. Preserve the same subject identity, face, body proportions, clothing, pose, objects, lighting and background. Do not replace, redesign, or reinterpret the scene. Only apply this requested motion: \(userMotion)"
        let seed = settings.seed < 0 ? Int.random(in: 0...Int.max) : settings.seed

        let shared: [String: Any] = [
            "3": ["class_type": "CLIPLoader", "inputs": ["clip_name": "umt5_xxl_fp8_e4m3fn_scaled.safetensors", "type": "wan", "device": "cpu"]],
            "4": ["class_type": "CLIPTextEncode", "inputs": ["text": positive, "clip": ["3", 0]]],
            "5": ["class_type": "CLIPTextEncode", "inputs": ["text": settings.negativePrompt, "clip": ["3", 0]]],
            "6": ["class_type": "VAELoader", "inputs": ["vae_name": "wan2.2_vae.safetensors"]],
            "7": ["class_type": "LoadImage", "inputs": ["image": imageName]],
            "8": ["class_type": "Wan22ImageToVideoLatent", "inputs": ["vae": ["6", 0], "width": settings.width, "height": settings.height, "length": settings.frames, "batch_size": 1, "start_image": ["7", 0]]],
            "10": ["class_type": "VAEDecode", "inputs": ["samples": ["9", 0], "vae": ["6", 0]]],
            "11": ["class_type": "CreateVideo", "inputs": ["images": ["10", 0], "fps": settings.fps, "codec": "h264"]],
            "12": ["class_type": "SaveVideo", "inputs": ["video": ["11", 0], "filename_prefix": "FreeMotion/Wan22", "format": "mp4", "codec": "h264"]]
        ]

        if useRaylight {
            var graph = shared
            graph["1"] = ["class_type": "RayInitializer", "inputs": [
                "ray_cluster_address": "local", "ray_cluster_namespace": "freemotion",
                "GPU": 2, "ulysses_degree": 1, "ring_degree": 1, "cfg_degree": 1, "dp_degree": 2,
                "sync_ulysses": false, "clear_vram_after_sampling": true,
                "FSDP": true, "FSDP_CPU_OFFLOAD": false, "XFuser_attention": "TORCH_MATH",
                "skip_comm_test": false, "use_mmap": true
            ]]
            graph["2"] = ["class_type": "RayUNETLoader", "inputs": [
                "unet_name": "wan2.2_ti2v_5B_fp16.safetensors",
                "weight_dtype": "default", "ray_actors_init": ["1", 0]
            ]]
            graph["13"] = ["class_type": "RayModelSamplingSD3", "inputs": ["ray_actors": ["2", 0], "shift": 8.0]]
            graph["9"] = ["class_type": "XFuserKSamplerAdvanced", "inputs": [
                "add_noise": "enable", "noise_seed": seed, "steps": settings.steps, "cfg": settings.cfg,
                "sampler_name": "uni_pc", "scheduler": "simple", "ray_actors": ["13", 0],
                "positive": ["4", 0], "negative": ["5", 0], "latent_image": ["8", 0],
                "start_at_step": 0, "end_at_step": 10000,
                "return_with_leftover_noise": "disable", "denoise": 1.0
            ]]
            return graph
        }

        var graph = shared
        graph["1"] = ["class_type": "UNETLoader", "inputs": ["unet_name": "wan2.2_ti2v_5B_fp16.safetensors", "weight_dtype": "default"]]
        graph["2"] = ["class_type": "ModelSamplingSD3", "inputs": ["model": ["1", 0], "shift": 8.0]]
        graph["9"] = ["class_type": "KSampler", "inputs": ["model": ["2", 0], "seed": seed, "steps": settings.steps, "cfg": settings.cfg, "sampler_name": "uni_pc", "scheduler": "simple", "positive": ["4", 0], "negative": ["5", 0], "latent_image": ["8", 0], "denoise": 1.0]]
        return graph
    }
}
