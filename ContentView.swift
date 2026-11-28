import SwiftUI
import PhotosUI
import UIKit
import AVKit

struct ContentView: View {
    @AppStorage("freemotion.serverURL") private var serverURL = ""
    @AppStorage("freemotion.width") private var width = 544
    @AppStorage("freemotion.height") private var height = 304
    @AppStorage("freemotion.frames") private var frames = 17
    @AppStorage("freemotion.steps") private var steps = 20
    @AppStorage("freemotion.cfg") private var cfg = 5.0
    @AppStorage("freemotion.fps") private var fps = 6.0
    @State private var photoItem: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var prompt = "Subtle natural movement, gentle camera push-in, preserve the subject's face, identity, clothing and background."
    @State private var negativePrompt = "blurry, distorted, flicker, deformed anatomy, changing identity, extra limbs, malformed hands, text, watermark"
    @State private var accessToken = ""
    @State private var statusMessage = "ComfyUI sunucu adresini gir ve bağlantıyı test et."
    @State private var progress: Double?
    @State private var isChecking = false
    @State private var isGenerating = false
    @State private var videoURL: URL?
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var showAdvanced = false
    @State private var selectedPreset = "Dengeli"
    @State private var seedText = ""
    @State private var showSplash = true

    private let accent = Color(red: 0.43, green: 0.88, blue: 0.72)
    private let panel = Color(red: 0.075, green: 0.09, blue: 0.115)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    photoSection
                    promptSection
                    qualitySection
                    serverSection
                    generateButton
                    if isGenerating { progressSection }
                    if let videoURL { videoSection(videoURL) }
                    footer
                }
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 32)
            }
            .background(
                LinearGradient(colors: [Color(red: 0.025, green: 0.04, blue: 0.055), Color(red: 0.045, green: 0.065, blue: 0.075)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()
            )
            .toolbar(.hidden, for: .navigationBar)
            .overlay { if showSplash { splashScreen.transition(.opacity).zIndex(10) } }
            .onAppear { Task { try? await Task.sleep(nanoseconds: 1_500_000_000); withAnimation(.easeOut(duration: 0.35)) { showSplash = false } } }
            .alert("FreeMotion", isPresented: $showError) {
                Button("Tamam", role: .cancel) {}
            } message: { Text(errorMessage) }
        }
        .preferredColorScheme(.dark)
    }

    private var splashScreen: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.015, green: 0.035, blue: 0.05), Color(red: 0.005, green: 0.012, blue: 0.02)], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            VStack(spacing: 16) {
                Image("FreeMotionLogo").resizable().scaledToFit().frame(width: 154, height: 154).shadow(color: accent.opacity(0.4), radius: 24)
                Text("FreeMotion").font(.system(size: 32, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Text("TURN YOUR PHOTOS INTO MOTION").font(.system(size: 10, weight: .bold, design: .rounded)).tracking(2.4).foregroundStyle(accent)
                ProgressView().tint(accent).padding(.top, 18)
                Text("Hazırlanıyor…").font(.caption).foregroundStyle(.white.opacity(0.48))
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 9) {
                    Image("FreeMotionLogo").resizable().scaledToFit().frame(width: 36, height: 36)
                    Text("FREEMOTION")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .tracking(2.8)
                }
                .foregroundStyle(accent)
                Spacer()
                Text("WAN 2.2 · 5B")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(accent.opacity(0.12), in: Capsule())
                    .foregroundStyle(accent)
            }
            Text("Bir fotoğraf.\nYeni bir hareket.")
                .font(.system(size: 35, weight: .bold, design: .rounded))
                .tracking(-1.2)
                .lineSpacing(-1)
            Text("Yerel ComfyUI sunucunla ücretsiz görselden video üret.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.55))
        }
        .padding(.bottom, 2)
    }

    private var photoSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("01", "BAŞLANGIÇ FOTOĞRAFI")
            PhotosPicker(selection: $photoItem, matching: .images) {
                ZStack {
                    RoundedRectangle(cornerRadius: 20).fill(panel)
                    RoundedRectangle(cornerRadius: 20)
                        .strokeBorder(accent.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                    if let selectedImage {
                        Image(uiImage: selectedImage)
                            .resizable().scaledToFit()
                            .frame(maxWidth: .infinity).frame(maxHeight: 300)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .padding(10)
                            .overlay(alignment: .bottomTrailing) {
                                Label("Değiştir", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 11).padding(.vertical, 8)
                                    .background(.black.opacity(0.72), in: Capsule())
                                    .padding(18)
                            }
                    } else {
                        VStack(spacing: 11) {
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 34, weight: .light)).foregroundStyle(accent)
                            Text("Fotoğraf seç").font(.headline)
                            Text("JPG · PNG · HEIC").font(.caption).foregroundStyle(.white.opacity(0.4))
                        }.padding(.vertical, 38)
                    }
                }
                .frame(maxWidth: .infinity).frame(minHeight: 190)
            }
            .onChange(of: photoItem) { item in Task { await loadImage(from: item) } }
        }
    }

    private var promptSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("02", "HAREKETİ TARİF ET")
            VStack(alignment: .leading, spacing: 8) {
                TextEditor(text: $prompt)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 94, maxHeight: 140)
                    .padding(9)
                    .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .topLeading) {
                        if prompt.isEmpty {
                            Text("Kameranın yaklaşması, saçların rüzgârda hareket etmesi…")
                                .font(.subheadline).foregroundStyle(.white.opacity(0.3))
                                .padding(.horizontal, 14).padding(.vertical, 17)
                                .allowsHitTesting(false)
                        }
                    }
                HStack(spacing: 8) {
                    promptChip("Hafif kamera hareketi", text: "Gentle camera push-in, subtle natural movement.")
                    promptChip("Doğal hareket", text: "Natural lifelike motion, preserve identity and scene.")
                }
            }
            .padding(12)
            .background(panel, in: RoundedRectangle(cornerRadius: 17))
        }
    }

    private var qualitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("03", "ÜRETİM KALİTESİ")
            VStack(alignment: .leading, spacing: 13) {
                Picker("Profil", selection: $selectedPreset) {
                    Text("Hızlı").tag("Hızlı")
                    Text("Dengeli").tag("Dengeli")
                    Text("Yüksek").tag("Yüksek")
                }
                .pickerStyle(.segmented)
                .onChange(of: selectedPreset) { applyPreset($0) }

                HStack {
                    Label("\(width) × \(height)", systemImage: "aspectratio")
                    Spacer()
                    Text("\(frames) kare · \(Int(fps)) FPS")
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.65))

                DisclosureGroup(isExpanded: $showAdvanced) {
                    VStack(alignment: .leading, spacing: 13) {
                        settingRow("Kare sayısı", value: "\(frames)") {
                            Picker("Kare sayısı", selection: $frames) {
                                Text("17").tag(17); Text("25").tag(25); Text("33").tag(33)
                            }.pickerStyle(.segmented)
                        }
                        settingRow("Adım sayısı", value: "\(steps)") {
                            Slider(value: Binding(get: { Double(steps) }, set: { steps = Int($0) }), in: 12...24, step: 2).tint(accent)
                        }
                        settingRow("CFG", value: String(format: "%.1f", cfg)) {
                            Slider(value: $cfg, in: 3...7, step: 0.5).tint(accent)
                        }
                        settingRow("Kare hızı", value: "\(Int(fps)) FPS") {
                            Picker("FPS", selection: $fps) {
                                Text("6").tag(6.0); Text("8").tag(8.0); Text("12").tag(12.0)
                            }.pickerStyle(.segmented)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Negatif prompt").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.65))
                            TextField("İstenmeyen görüntü özellikleri", text: $negativePrompt, axis: .vertical)
                                .lineLimit(2...4).font(.caption)
                                .padding(10).background(Color.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 10))
                        }
                        HStack {
                            Text("Seed").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.65))
                            TextField("Rastgele", text: $seedText).keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing).font(.caption)
                            Button("Sıfırla") { seedText = "" }.font(.caption).foregroundStyle(accent)
                        }
                    }.padding(.top, 12)
                } label: {
                    Text("Gelişmiş ayarlar").font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                }
                .tint(accent)
            }
            .padding(15)
            .background(panel, in: RoundedRectangle(cornerRadius: 17))
            Text("T4 / 15 GB gibi sınırlı GPU'lar için Hızlı veya Dengeli profil önerilir. Daha yüksek ayarlar daha fazla VRAM ve süre gerektirir.")
                .font(.caption2).foregroundStyle(.white.opacity(0.4))
        }
    }

    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("04", "SUNUCU BAĞLANTISI")
            VStack(spacing: 10) {
                HStack(spacing: 9) {
                    Image(systemName: "network").foregroundStyle(accent)
                    TextField("https://senin-tunel-adresin", text: $serverURL)
                        .textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
                        .font(.subheadline)
                }
                .padding(13).background(Color.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 11))
                SecureField("Bearer token (isteğe bağlı)", text: $accessToken)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(13).background(Color.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 11))
                Button {
                    Task { await checkConnection() }
                } label: {
                    HStack {
                        if isChecking { ProgressView().tint(accent) }
                        Image(systemName: "bolt.horizontal.circle")
                        Text(isChecking ? "Kontrol ediliyor…" : "Bağlantıyı test et")
                        Spacer()
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                    .padding(12).background(accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 11))
                }
                .disabled(isChecking || isGenerating || serverURL.isEmpty)
            }
            .padding(13).background(panel, in: RoundedRectangle(cornerRadius: 17))
        }
    }

    private var generateButton: some View {
        Button {
            Task { await generateVideo() }
        } label: {
            HStack(spacing: 10) {
                if isGenerating { ProgressView().tint(.black) }
                else { Image(systemName: "sparkles") }
                Text(isGenerating ? "Üretim devam ediyor…" : "VİDEO OLUŞTUR")
                    .font(.system(size: 14, weight: .heavy, design: .rounded)).tracking(1)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 18)
            .foregroundStyle(.black)
            .background(accent, in: RoundedRectangle(cornerRadius: 15))
        }
        .disabled(isGenerating || selectedImage == nil || serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .opacity((selectedImage == nil || serverURL.isEmpty) ? 0.45 : 1)
    }

    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ProgressView().tint(accent)
                Text(statusMessage).font(.subheadline.weight(.medium))
                Spacer()
                if let progress { Text("\(Int(progress * 100))%").font(.system(.caption, design: .monospaced).weight(.bold)).foregroundStyle(accent) }
            }
            if let progress {
                ProgressView(value: progress).tint(accent)
            } else {
                ProgressView().tint(accent)
            }
            Button(role: .destructive) {
                Task { await cancelGeneration() }
            } label: {
                Label("Üretimi durdur", systemImage: "stop.circle")
                    .font(.caption.weight(.semibold)).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(15).background(panel, in: RoundedRectangle(cornerRadius: 15))
    }

    private func videoSection(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("05", "VİDEO HAZIR")
            VideoPlayer(player: AVPlayer(url: url))
                .frame(height: 245).clipShape(RoundedRectangle(cornerRadius: 15))
            ShareLink(item: url) {
                Label("Videoyu paylaş veya Dosyalar'a kaydet", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                    .padding(14).background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(accent)
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 6) {
            Text(statusMessage).font(.caption).foregroundStyle(.white.opacity(0.5)).frame(maxWidth: .infinity, alignment: .leading)
            Text("Üretim kendi ComfyUI sunucunda yapılır. Colab ve geçici tünellerin oturumu uygulamadan bağımsızdır.")
                .font(.caption2).foregroundStyle(.white.opacity(0.32))
                .frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.top, 2)
    }

    private func sectionLabel(_ number: String, _ title: String) -> some View {
        HStack(spacing: 8) {
            Text(number).font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(accent)
            Text(title).font(.system(size: 10, weight: .bold)).tracking(1.5).foregroundStyle(.white.opacity(0.7))
        }
    }

    private func settingRow<Content: View>(_ title: String, value: String, @ViewBuilder control: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Text(title).font(.caption); Spacer(); Text(value).font(.caption.monospaced()).foregroundStyle(accent) }
            control()
        }
    }

    private func promptChip(_ title: String, text: String) -> some View {
        Button(title) { prompt = text }
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 9).padding(.vertical, 7)
            .background(accent.opacity(0.1), in: Capsule()).foregroundStyle(accent)
    }

    private func applyPreset(_ preset: String) {
        switch preset {
        case "Hızlı": width = 512; height = 288; frames = 17; steps = 12; cfg = 4.5; fps = 6
        case "Yüksek": width = 640; height = 352; frames = 25; steps = 24; cfg = 5; fps = 8
        default: width = 544; height = 304; frames = 17; steps = 20; cfg = 5; fps = 6
        }
    }

    @MainActor
    private func loadImage(from item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self),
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
        } catch { statusMessage = error.localizedDescription }
    }

    @MainActor
    private func generateVideo() async {
        guard let selectedImage else { return }
        isGenerating = true
        videoURL = nil
        progress = 0
        statusMessage = "İş başlatılıyor…"
        defer { isGenerating = false }
        do {
            let client = try ComfyUIClient(server: serverURL, bearerToken: accessToken)
            let settings = MotionSettings(width: width, height: height, frames: frames, fps: fps,
                                          steps: steps, cfg: cfg,
                                          seed: Int(seedText) ?? -1, negativePrompt: negativePrompt)
            let result = try await client.generate(image: selectedImage, prompt: prompt, settings: settings) { update in
                Task { @MainActor in
                    statusMessage = update.message
                    if let fraction = update.fraction { progress = fraction }
                }
            }
            videoURL = result
            statusMessage = "Video başarıyla oluşturuldu."
            progress = 1
        } catch {
            statusMessage = "Üretim tamamlanamadı."
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    @MainActor
    private func cancelGeneration() async {
        do {
            let client = try ComfyUIClient(server: serverURL, bearerToken: accessToken)
            try await client.interrupt()
            statusMessage = "Durdurma isteği sunucuya gönderildi."
        } catch { errorMessage = error.localizedDescription; showError = true }
    }
}
