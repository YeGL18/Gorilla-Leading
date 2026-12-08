import Foundation
import SwiftUI

enum ParkingPhotoLayout {
    static let previewSize = CGSize(width: 46, height: 32)
    static var previewAspectRatio: CGFloat { previewSize.width / previewSize.height }

    static func selectedSize(cameraHeight: CGFloat) -> CGSize {
        let height = cameraHeight - 24
        return CGSize(width: height * previewAspectRatio, height: height)
    }
}

enum ParkingPhotoRecognitionStatus: Equatable {
    case queued
    case ready
    case recognizing
    case awaitingOverwriteConfirmation
    case complete
    case failed(String)
    case cancelled

    var isBusy: Bool {
        self == .queued || self == .ready || self == .recognizing || self == .awaitingOverwriteConfirmation
    }

    var title: String {
        switch self {
        case .queued: String(localized: "等候快捷指令")
        case .ready: String(localized: "等候啟動快捷指令")
        case .recognizing: String(localized: "識別中")
        case .awaitingOverwriteConfirmation: String(localized: "等候確認覆蓋")
        case .complete: String(localized: "識別完成")
        case .failed: String(localized: "車位識別未完成")
        case .cancelled: String(localized: "已取消識別")
        }
    }
}

struct ParkingPhotoRecognitionResult {
    let photoID: UUID
    let parkingPointID: UUID?
    let method: ParkingRecognitionMethod
    let fields: [String: String]

    static func areaLabel(_ label: String, spot: String?) -> String? {
        if let spot, label.caseInsensitiveCompare(spot) == .orderedSame { return nil }
        let colors: Set<String> = [
            "紅", "红", "橙", "橘", "黃", "黄", "綠", "绿", "青", "藍", "蓝", "紫",
            "粉紅", "粉红", "灰", "白", "黑", "啡", "棕", "褐",
            "red", "orange", "yellow", "green", "blue", "purple", "pink", "grey", "gray", "white", "black", "brown"
        ]
        let shade = label.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        let words = shade.split { " /／-、".contains($0) }
        let isOnlyColor = !words.isEmpty && words.allSatisfy { word in
            colors.contains(String(word.hasSuffix("色") ? word.dropLast() : word))
        }
        return isOnlyColor ? nil : label
    }
}

struct ParkingPhotoOverwrite {
    struct Change: Equatable {
        let field: String
        let previous: String
        let replacement: String
    }

    let result: ParkingPhotoRecognitionResult
    let changes: [Change]

    var message: String {
        changes.map { change in
            let label = switch change.field {
            case "spot": String(localized: "車位")
            case "area": String(localized: "區域")
            default: String(localized: "樓層")
            }
            let previous = change.previous.isEmpty ? "—" : change.previous
            return "\(label)  \(previous) → \(change.replacement)"
        }.joined(separator: "\n")
    }
}

struct ParkingPhoto: Identifiable, Codable {
    let id: UUID
    let fileName: String
    let createdAt: Date
    let rotation: Double
    let offsetX: Double
    let offsetY: Double
    var recognizedInfo: ParkingRecognizedInfo?

    // In-memory image cache — avoids disk reads on every SwiftUI body pass
    private static var imageCache: [String: UIImage] = [:]

    var image: UIImage? {
        if let cached = Self.imageCache[fileName] {
            return cached
        }
        guard let loaded = UIImage(contentsOfFile: PhotoStorage.fileURL(for: fileName).path) else {
            return nil
        }
        Self.imageCache[fileName] = loaded
        return loaded
    }

    static func evictCache(for fileName: String) {
        imageCache.removeValue(forKey: fileName)
    }

    static func evictAllCache() {
        imageCache.removeAll()
    }

    init(fileName: String, rotation: Double, offsetX: Double, offsetY: Double) {
        self.id = UUID()
        self.fileName = fileName
        self.createdAt = Date()
        self.rotation = rotation
        self.offsetX = offsetX
        self.offsetY = offsetY
    }
}

class PhotoStorage: ObservableObject {
    static let maxPhotos = 3
    private static let folderName = "parking_photos"
    private static let photosKey = "parking_photos_list"
    private static let previewFilePrefix = "parking-preview-"

    @Published var photos: [ParkingPhoto] = []
    private var hasLoaded = false
    private let isPreview: Bool

    static var directoryURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent(folderName)
    }

    static func fileURL(for fileName: String) -> URL {
        let folder = fileName.hasPrefix(previewFilePrefix) ? FileManager.default.temporaryDirectory : directoryURL
        return folder.appendingPathComponent(fileName)
    }

    init(isPreview: Bool = false) {
        self.isPreview = isPreview
    }

    func prepare() {
        guard !isPreview, !hasLoaded, UIApplication.shared.isProtectedDataAvailable else { return }
        Self.ensureDirectoryExists()
        load()
        hasLoaded = true
    }

    static func ensureDirectoryExists() {
        let fm = FileManager.default
        if !fm.fileExists(atPath: directoryURL.path) {
            try? fm.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        }
    }

    func savePhoto(_ image: UIImage) -> ParkingPhoto? {
        guard photos.count < Self.maxPhotos else { return nil }
        if !isPreview { Self.ensureDirectoryExists() }

        let prefix = isPreview ? Self.previewFilePrefix : ""
        let fileName = "\(prefix)\(UUID().uuidString).jpg"
        let fileURL = Self.fileURL(for: fileName)
        if let data = image.jpegData(compressionQuality: 0.85) {
            try? data.write(to: fileURL)
        }

        let rotation = Double.random(in: -10...10)
        let offsetX = Double.random(in: -6...6)
        let offsetY = Double.random(in: -4...4)
        let photo = ParkingPhoto(fileName: fileName, rotation: rotation, offsetX: offsetX, offsetY: offsetY)
        photos.append(photo)
        saveToDefaults()
        return photo
    }

    func deleteAll() {
        let fm = FileManager.default
        for photo in photos {
            let url = Self.fileURL(for: photo.fileName)
            try? fm.removeItem(at: url)
            ParkingPhoto.evictCache(for: photo.fileName)
        }
        photos = []
        saveToDefaults()
    }

    func deletePhoto(_ photo: ParkingPhoto) {
        let fm = FileManager.default
        let url = Self.fileURL(for: photo.fileName)
        try? fm.removeItem(at: url)
        ParkingPhoto.evictCache(for: photo.fileName)
        photos.removeAll { $0.id == photo.id }
        saveToDefaults()
    }

    func updateRecognizedInfo(for photoID: UUID, info: ParkingRecognizedInfo) {
        guard let index = photos.firstIndex(where: { $0.id == photoID }) else { return }
        photos[index].recognizedInfo = info
        saveToDefaults()
    }

    private func saveToDefaults() {
        guard !isPreview else { return }
        if let data = try? JSONEncoder().encode(photos) {
            UserDefaults.standard.set(data, forKey: Self.photosKey)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.photosKey),
              let decoded = try? JSONDecoder().decode([ParkingPhoto].self, from: data) else { return }
        photos = decoded
    }
}
