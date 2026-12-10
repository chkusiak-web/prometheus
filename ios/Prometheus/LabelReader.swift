import SwiftUI
import PhotosUI
import Vision
import VisionKit

/// Reads a nutrition panel, a screenshot of a food page or app, or any photo with nutrition on it:
/// on-device OCR (Vision), rows joined left to right, then NutritionParser. Works offline.
enum LabelReader {
    static func read(_ image: UIImage) async -> NutritionFacts {
        guard let cgImage = image.cgImage else { return NutritionFacts() }
        let boxes: [NutritionParser.TextBox] = await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false   // keeps "8g" from being "corrected"
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: image.imageOrientation.cgOrientation)
            try? handler.perform([request])
            return (request.results ?? []).compactMap { observation in
                guard let text = observation.topCandidates(1).first?.string else { return nil }
                let box = observation.boundingBox   // normalised, origin bottom-left
                return .init(text: text, x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
            }
        }.value
        return NutritionParser.parse(lines: NutritionParser.lines(from: boxes))
    }
}

private extension UIImage.Orientation {
    var cgOrientation: CGImagePropertyOrientation {
        switch self {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}

/// The ways to fill Create food from a picture: scan a label with the camera, or pick a screenshot or photo.
struct NutritionImageSources: View {
    /// Called with what was read, or with nothing found.
    let onRead: (NutritionFacts) -> Void
    @State private var scanning = false
    @State private var picked: PhotosPickerItem?
    @State private var reading = false

    private var cameraReady: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if cameraReady {
                    Button { scanning = true } label: { Label("Scan label", systemImage: "camera.viewfinder") }
                }
                PhotosPicker(selection: $picked, matching: .any(of: [.screenshots, .images]), photoLibrary: .shared()) {
                    Label("From screenshot or photo", systemImage: "photo.on.rectangle")
                }
            }
            .buttonStyle(PrometheusPill(fill: Palette.charcoal, ink: .white)).font(.prometheusSmallBold)
            if reading { ProgressView("Reading nutrition…").font(.prometheusCaption) }
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            reading = true
            Task {
                defer { reading = false; picked = nil }
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                    onRead(NutritionFacts()); return
                }
                onRead(await LabelReader.read(image))
            }
        }
        .fullScreenCover(isPresented: $scanning) {
            LabelCameraSheet { image in
                scanning = false
                reading = true
                Task { onRead(await LabelReader.read(image)); reading = false }
            }
        }
    }
}

/// Live camera (VisionKit) with a shutter: frame the Nutrition Facts panel and capture it.
private struct LabelCameraSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onCapture: (UIImage) -> Void
    @State private var scanner: DataScannerViewController?

    var body: some View {
        ZStack(alignment: .bottom) {
            LabelCamera(scanner: $scanner).ignoresSafeArea()
            VStack(spacing: 12) {
                Text("Fit the Nutrition Facts panel in the frame").font(.prometheusSmallBold)
                    .padding(.horizontal, 14).padding(.vertical, 8).background(.black.opacity(0.6), in: Capsule())
                HStack {
                    Button("Cancel") { dismiss() }.frame(width: 80)
                    Spacer()
                    Button {
                        Task {
                            guard let image = try? await scanner?.capturePhoto() else { return }
                            onCapture(image)
                        }
                    } label: {
                        Circle().strokeBorder(.white, lineWidth: 4).frame(width: 72, height: 72)
                            .overlay(Circle().fill(.white).padding(8))
                    }.accessibilityLabel("Capture label")
                    Spacer()
                    Color.clear.frame(width: 80, height: 1)
                }.padding(.horizontal, 20)
            }.padding(.bottom, 30).foregroundStyle(.white)
        }
    }
}

private struct LabelCamera: UIViewControllerRepresentable {
    @Binding var scanner: DataScannerViewController?

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let view = DataScannerViewController(recognizedDataTypes: [.text()], qualityLevel: .accurate,
                                             isHighlightingEnabled: false)
        DispatchQueue.main.async { scanner = view }
        return view
    }

    func updateUIViewController(_ view: DataScannerViewController, context: Context) {
        if !view.isScanning { try? view.startScanning() }
    }

    static func dismantleUIViewController(_ view: DataScannerViewController, coordinator: ()) { view.stopScanning() }
}
