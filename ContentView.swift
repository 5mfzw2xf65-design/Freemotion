import SwiftUI
import PhotosUI
import UIKit
import AVKit

struct ContentView: View {
    @State private var photoItem: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var prompt = ""
    @State private var serverURL = UserDefaults.standard.string(forKey: "freemotion.serverURL") ?? ""
    @State private var accessToken = ""
    @State private var statusMessage = "ComfyUI sunucu adresini girip bağlantıyı test et."
    @State private var isChecking = false
    @State private var isGenerating = false
    @State private var videoURL: URL?
    @State private var showError = false
    @State private var errorMessage = ""

    private let accent = Color(red: 0.45, green: 0.82, blue: 0.72)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    photoSection
                    promptSection
                    modelSection
                    serverSection
                    generateButton

                    if isGenerating {
                        HStack(spacing: 12) {
                            ProgressView().tint(accent)
                            Text(statusMessage)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
                    } else if !statusMessage.isEmpty {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    if let videoURL {
                        videoSection(videoURL)
                    }

                    footer
                }
                .padding(20)
            }
            .background(Color(red: 0.035, green: 0.045, blue: 0.065).ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .alert("FreeMotion", isPresented: $showError) {
                Button("Tamam", role: .cancel) {}
            } message: {
                Text(errorMessage)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("FREEMOTION")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .tracking(3)
                    .foregroundStyle(accent)
                Spacer()
                Text("BETA")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(accent.opacity(0.15), in: Capsule())
                    .foregroundStyle(accent)
            }
            Text("Fotoğrafını\nhareketlendir.")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .lineSpacing(1)
            Text("Fotoğraftan videoya · Kendi ComfyUI sunucun")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var photoSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("BAŞLANGIÇ FOTOĞRAFI")
            PhotosPicker(selection: $photoItem, matching: .images) {
                ZStack {
                    RoundedRectangle(cornerRadius: 20)
                        .fill(Color.white.opacity(0.055))
                        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.white.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [6, 5])))
                    if let selectedImage {
                        Image(uiImage: selectedImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 280)
                            .clipShape(RoundedRectangle(cornerRadius: 15))
                            .padding(10)
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 32))
                                .foregroundStyle(accent)
                            Text("Fotoğraf seç").fontWeight(.semibold)
                            Text("JPG · PNG · HEIC").font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 35)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 175)
            }
            .onChange(of: photoItem) { item in
                Task { await loadImage(from: item) }
            }
        }
    }

    private var promptSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionLabel("HAREKET AÇIKLAMASI")
            TextField("Örn. Kamera yavaşça yaklaşsın, saçlar hafifçe hareket etsin…", text: $prompt, axis: .vertical)
                .lineLimit(3...6)
                .padding(14)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 15))
        }
    }

    private var modelSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("ÜRETİM MODELİ")
            HStack(spacing: 12) {
                Image(systemName: "video.badge.waveform")
                    .font(.title2)
                    .foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Wan 2.2 TI2V 5B")
                        .fontWeight(.semibold)
                    Text("Fotoğraftan videoya · 512×288 · 17 kare · 6 FPS")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "checkmark.circle.fill").foregroundStyle(accent)
            }
            .padding(14)
            .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 15))
            Text("Bu profil, ComfyUI sunucunda ilgili Wan 2.2 5B model, UMT5 metin kodlayıcı ve Wan 2.2 VAE dosyalarının kurulu olmasını gerektirir.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionLabel("COMFYUI SUNUCU AYARLARI")
            TextField("https://sunucu-adresin", text: $serverURL)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .autocorrectionDisabled()
                .textFieldStyle(.plain)
                .padding(14)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 13))
                .onChange(of: serverURL) { value in
                    UserDefaults.standard.set(value, forKey: "freemotion.serverURL")
                }

            SecureField("API anahtarı (gerekiyorsa)", text: $accessToken)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(14)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 13))

            Button {
                Task { await checkConnection() }
            } label: {
                HStack {
                    if isChecking { ProgressView().tint(accent) }
                    Text(isChecking ? "Kontrol ediliyor…" : "Bağlantıyı test et")
                }
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
                .padding(13)
                .foregroundStyle(accent)
                .background(accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 13))
            }
            .disabled(isChecking || isGenerating || serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private var generateButton: some View {
        Button {
            Task { await generateVideo() }
        } label: {
            HStack(spacing: 10) {
                if isGenerating {
                    ProgressView().tint(.black)
                } else {
                    Image(systemName: "sparkles")
                }
                Text(isGenerating ? "Video hazırlanıyor…" : "Video oluştur")
                    .fontWeight(.bold)
            }
            .frame(maxWidth: .infinity)
            .padding(16)
            .foregroundStyle(.black)
            .background(accent, in: RoundedRectangle(cornerRadius: 16))
        }
        .disabled(isGenerating || selectedImage == nil || serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .opacity((selectedImage == nil || serverURL.isEmpty) ? 0.5 : 1)
    }

    private func videoSection(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("OLUŞTURULAN VİDEO")
            VideoPlayer(player: AVPlayer(url: url))
                .frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            ShareLink(item: url) {
                Label("Videoyu paylaş veya Dosyalar'a kaydet", systemImage: "square.and.arrow.up")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(14)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 13))
            }
        }
    }

    private var footer: some View {
        Text("FreeMotion, ComfyUI API üzerinden kendi sunucuna bağlanır. Üretim sunucuda yapılır; iPhone uygulaması fotoğrafı gönderir ve MP4 sonucunu alır. Sunucu oturumunun ve model dosyalarının hazır olması gerekir.")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.top, 4)
    }

    private func sectionLabel(_ value: String) -> some View {
        Text(value)
            .font(.system(size: 10, weight: .bold))
            .tracking(1.5)
            .foregroundStyle(accent)
    }

    @MainActor
    private func loadImage(from item: PhotosPickerItem?) async {
        guard let item,
              let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else { return }
        selectedImage = image
        videoURL = nil
    }

    @MainActor
    private func checkConnection() async {
        isChecking = true
        defer { isChecking = false }
        do {
            let client = try ComfyUIClient(server: serverURL, bearerToken: accessToken)
            statusMessage = try await client.checkConnection()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    @MainActor
    private func generateVideo() async {
        guard let selectedImage else { return }
        isGenerating = true
        videoURL = nil
        statusMessage = "İş başlatılıyor…"
        defer { isGenerating = false }

        do {
            let client = try ComfyUIClient(server: serverURL, bearerToken: accessToken)
            let result = try await client.generate(image: selectedImage, prompt: prompt) { message in
                Task { @MainActor in statusMessage = message }
            }
            videoURL = result
            statusMessage = "Video başarıyla oluşturuldu."
        } catch {
            statusMessage = "Üretim tamamlanamadı."
            errorMessage = error.localizedDescription
            showError = true
        }
    }
}
