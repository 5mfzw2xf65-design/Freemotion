import Foundation
import UIKit

enum FreeMotionError: LocalizedError {
    case invalidServer
    case invalidResponse
    case http(Int, String)
    case missingPromptID
    case generationFailed(String)
    case videoNotFound

    var errorDescription: String? {
        switch self {
        case .invalidServer: return "Geçerli bir ComfyUI sunucu adresi gir."
        case .invalidResponse: return "Sunucudan beklenmeyen yanıt alındı."
        case .http(let code, let message): return "HTTP \(code): \(message)"
        case .missingPromptID: return "ComfyUI iş kimliği döndürmedi."
        case .generationFailed(let message): return "Üretim başarısız: \(message)"
        case .videoNotFound: return "İş tamamlandı ancak video çıktısı bulunamadı."
        }
    }
}

struct ComfyUIClient {
    let baseURL: URL
    let bearerToken: String?

    init(server: String, bearerToken: String? = nil) throws {
        let cleaned = server.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: cleaned),
              let scheme = url.scheme?.lowercased(),
              ["https", "http"].contains(scheme),
              url.host != nil else { throw FreeMotionError.invalidServer }
        self.baseURL = url
        self.bearerToken = bearerToken?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true ? nil : bearerToken
    }

    private func endpoint(_ path: String) -> URL {
        baseURL.appendingPathComponent(path)
    }

    private func makeRequest(_ url: URL, method: String = "GET") -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 60
        if let bearerToken {
            request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    func checkConnection() async throws -> String {
        let (data, response) = try await URLSession.shared.data(for: makeRequest(endpoint("system_stats")))
        try validate(response, data: data)
        return "ComfyUI bağlantısı başarılı."
    }

    func generate(image: UIImage, prompt: String, progress: @escaping (String) -> Void) async throws -> URL {
        progress("Fotoğraf hazırlanıyor…")
        guard let imageData = image.jpegData(compressionQuality: 0.92) else {
            throw FreeMotionError.invalidResponse
        }

        let filename = "freemotion_\(UUID().uuidString).jpg"
        let uploadedName = try await uploadImage(imageData, filename: filename)

        progress("Wan 2.2 iş akışı kuyruğa gönderiliyor…")
        let promptID = try await enqueue(imageName: uploadedName, text: prompt)

        progress("Video üretiliyor…")
        let videoInfo = try await waitForVideo(promptID: promptID, progress: progress)

        progress("Video indiriliyor…")
        return try await downloadVideo(videoInfo)
    }

    private func uploadImage(_ data: Data, filename: String) async throws -> String {
        let boundary = "Boundary-\(UUID().uuidString)"
        var request = makeRequest(endpoint("upload/image"), method: "POST")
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
        let json = try JSONSerialization.jsonObject(with: responseData) as? [String: Any]
        guard let name = json?["name"] as? String else { throw FreeMotionError.invalidResponse }
        return name
    }

    private func enqueue(imageName: String, text: String) async throws -> String {
        let graph = makeWorkflow(imageName: imageName, prompt: text)
        let body: [String: Any] = ["prompt": graph, "client_id": UUID().uuidString]
        var request = makeRequest(endpoint("prompt"), method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let id = json?["prompt_id"] as? String else {
            let message = String(data: data, encoding: .utf8) ?? "Bilinmeyen yanıt"
            throw FreeMotionError.generationFailed(message)
        }
        return id
    }

    private func waitForVideo(promptID: String, progress: @escaping (String) -> Void) async throws -> [String: String] {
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
                    let messages = status["messages"].map { String(describing: $0) } ?? "ComfyUI hata bildirdi."
                    throw FreeMotionError.generationFailed(messages)
                }
                if state == "success" || (status["completed"] as? Bool == true) {
                    if let info = findVideo(in: job["outputs"]) { return info }
                    throw FreeMotionError.videoNotFound
                }
            }

            if let outputs = job["outputs"], let info = findVideo(in: outputs) {
                return info
            }
            progress("Video üretiliyor… Kuyruk ve çıktı kontrol ediliyor.")
        }
        throw FreeMotionError.generationFailed("Sunucudan 60 dakika içinde tamamlanma yanıtı gelmedi.")
    }

    private func findVideo(in value: Any?) -> [String: String]? {
        guard let dictionary = value as? [String: Any] else { return nil }
        for (_, nodeValue) in dictionary {
            guard let node = nodeValue as? [String: Any] else { continue }

            // ComfyUI sürümleri video dosyalarını "videos", "gifs"
            // veya metadata.kind == "video" olan "images" alanında döndürebilir.
            for key in ["videos", "gifs", "images"] {
                guard let files = node[key] as? [[String: Any]] else { continue }
                for file in files {
                    guard let filename = file["filename"] as? String else { continue }
                    let lower = filename.lowercased()
                    let isVideo = key == "videos" || key == "gifs"
                        || (file["metadata"] as? [String: Any])?["kind"] as? String == "video"
                        || lower.hasSuffix(".mp4")
                        || lower.hasSuffix(".webm")
                        || lower.hasSuffix(".mov")
                    if isVideo {
                        return [
                            "filename": filename,
                            "subfolder": file["subfolder"] as? String ?? "",
                            "type": file["type"] as? String ?? "output"
                        ]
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
        var request = makeRequest(components.url!)
        request.timeoutInterval = 600
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("FreeMotion-\(UUID().uuidString).mp4")
        try data.write(to: destination, options: .atomic)
        return destination
    }

    private func validate(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw FreeMotionError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data.prefix(1200), encoding: .utf8) ?? "Sunucu hatası"
            throw FreeMotionError.http(http.statusCode, message)
        }
    }

    private func makeWorkflow(imageName: String, prompt: String) -> [String: Any] {
        let positive = prompt.isEmpty
            ? "A natural, realistic image-to-video animation. Preserve the subject's identity and appearance. Subtle lifelike motion, stable anatomy, smooth camera movement."
            : prompt
        let negative = "low quality, blurry, distorted, deformed, flicker, unstable identity, extra limbs, malformed hands, text, watermark"

        return [
            "1": ["class_type": "UNETLoader", "inputs": ["unet_name": "wan2.2_ti2v_5B_fp16.safetensors", "weight_dtype": "default"]],
            "2": ["class_type": "ModelSamplingSD3", "inputs": ["model": ["1", 0], "shift": 5.0]],
            "3": ["class_type": "CLIPLoader", "inputs": ["clip_name": "umt5_xxl_fp8_e4m3fn_scaled.safetensors", "type": "wan", "device": "cpu"]],
            "4": ["class_type": "CLIPTextEncode", "inputs": ["text": positive, "clip": ["3", 0]]],
            "5": ["class_type": "CLIPTextEncode", "inputs": ["text": negative, "clip": ["3", 0]]],
            "6": ["class_type": "VAELoader", "inputs": ["vae_name": "wan2.2_vae.safetensors"]],
            "7": ["class_type": "LoadImage", "inputs": ["image": imageName]],
            "8": ["class_type": "Wan22ImageToVideoLatent", "inputs": ["vae": ["6", 0], "width": 544, "height": 304, "length": 17, "batch_size": 1, "start_image": ["7", 0]]],
            "9": ["class_type": "KSampler", "inputs": ["model": ["2", 0], "seed": Int.random(in: 0...Int.max), "steps": 20, "cfg": 5.0, "sampler_name": "euler", "scheduler": "simple", "positive": ["4", 0], "negative": ["5", 0], "latent_image": ["8", 0], "denoise": 1.0]],
            "10": ["class_type": "VAEDecode", "inputs": ["samples": ["9", 0], "vae": ["6", 0]]],
            "11": ["class_type": "CreateVideo", "inputs": ["images": ["10", 0], "fps": 6.0, "codec": "h264"]],
            "12": ["class_type": "SaveVideo", "inputs": ["video": ["11", 0], "filename_prefix": "FreeMotion/Wan22", "format": "mp4", "codec": "h264"]]
        ]
    }
}
