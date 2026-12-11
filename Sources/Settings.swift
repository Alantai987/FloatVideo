import Foundation

enum DisplayScaleTier: String, CaseIterable {
    case compact = "compact"
    case standard = "standard"
    case large = "large"
    case xlarge = "xlarge"

    var label: String {
        switch self {
        case .compact: return "紧凑"
        case .standard: return "标准"
        case .large: return "大字"
        case .xlarge: return "超大"
        }
    }

    var fullLabel: String {
        switch self {
        case .compact: return "紧凑 (52%)"
        case .standard: return "标准 (65% · 默认)"
        case .large: return "舒适大字 (78%)"
        case .xlarge: return "超大 (92%)"
        }
    }

    var zoomFactor: Double {
        switch self {
        case .compact: return 0.52
        case .standard: return 0.65
        case .large: return 0.78
        case .xlarge: return 0.92
        }
    }

    var next: DisplayScaleTier {
        let all = DisplayScaleTier.allCases
        let idx = all.firstIndex(of: self) ?? 1
        return all[(idx + 1) % all.count]
    }

    static func matching(zoom: Double) -> DisplayScaleTier? {
        allCases.first { abs($0.zoomFactor - zoom) < 0.015 }
    }
}

struct CustomSite: Codable, Equatable {
    var id: String
    var label: String
    var shortLabel: String
    var url: String
    var fallbackURLs: [String] = []
    var colorHex: String = "#FF9500"
    var preferIPadUA: Bool = false

    init(
        id: String,
        label: String,
        shortLabel: String,
        url: String,
        fallbackURLs: [String] = [],
        colorHex: String = "#FF9500",
        preferIPadUA: Bool = false
    ) {
        self.id = id
        self.label = label
        self.shortLabel = shortLabel
        self.url = url
        self.fallbackURLs = fallbackURLs
        self.colorHex = colorHex
        self.preferIPadUA = preferIPadUA
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        label = try c.decode(String.self, forKey: .label)
        shortLabel = try c.decodeIfPresent(String.self, forKey: .shortLabel) ?? label
        url = try c.decode(String.self, forKey: .url)
        fallbackURLs = try c.decodeIfPresent([String].self, forKey: .fallbackURLs) ?? []
        colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex) ?? "#FF9500"
        preferIPadUA = try c.decodeIfPresent(Bool.self, forKey: .preferIPadUA) ?? false
    }
}

struct WindowSize: Codable, Equatable {
    var width: Double
    var height: Double
}

struct WindowPosition: Codable, Equatable {
    var x: Double
    var y: Double
}

struct AppSettings: Codable {
    var platform: String = "bilibili"
    var orientation: String = "landscape"
    var opacity: Double = 1.0
    var autoHideTopBar: Bool = false
    var showEdgePillWhenHidden: Bool = true
    var compactWebLayout: Bool = true
    var optionArrowHideEnabled: Bool = true
    var customSites: [CustomSite] = []
    var platformScales: [String: Double] = [
        "bilibili": DisplayScaleTier.standard.zoomFactor,
        "youtube": DisplayScaleTier.standard.zoomFactor,
        "douyin": DisplayScaleTier.standard.zoomFactor,
    ]
    var landscapeSize: WindowSize = WindowSize(width: 480, height: 300)
    var portraitSize: WindowSize = WindowSize(width: 360, height: 640)
    var position: WindowPosition? = nil

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        platform = try c.decodeIfPresent(String.self, forKey: .platform) ?? "bilibili"
        orientation = try c.decodeIfPresent(String.self, forKey: .orientation) ?? "landscape"
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 1.0
        autoHideTopBar = try c.decodeIfPresent(Bool.self, forKey: .autoHideTopBar) ?? false
        showEdgePillWhenHidden = try c.decodeIfPresent(Bool.self, forKey: .showEdgePillWhenHidden) ?? true
        compactWebLayout = try c.decodeIfPresent(Bool.self, forKey: .compactWebLayout) ?? true
        optionArrowHideEnabled = try c.decodeIfPresent(Bool.self, forKey: .optionArrowHideEnabled) ?? true
        customSites = try c.decodeIfPresent([CustomSite].self, forKey: .customSites) ?? []
        platformScales = try c.decodeIfPresent([String: Double].self, forKey: .platformScales) ?? [
            "bilibili": DisplayScaleTier.standard.zoomFactor,
            "youtube": DisplayScaleTier.standard.zoomFactor,
            "douyin": DisplayScaleTier.standard.zoomFactor,
        ]
        landscapeSize = try c.decodeIfPresent(WindowSize.self, forKey: .landscapeSize) ?? WindowSize(width: 480, height: 300)
        portraitSize = try c.decodeIfPresent(WindowSize.self, forKey: .portraitSize) ?? WindowSize(width: 360, height: 640)
        position = try c.decodeIfPresent(WindowPosition.self, forKey: .position)
    }

    func scale(for siteId: String) -> Double {
        let val = platformScales[siteId] ?? DisplayScaleTier.standard.zoomFactor
        return min(max(val, 0.35), 1.25)
    }

    mutating func setScale(_ scale: Double, for siteId: String) {
        let clamped = (min(max(scale, 0.35), 1.25) * 100).rounded() / 100
        platformScales[siteId] = clamped
    }

    static var defaultSettings: AppSettings { AppSettings() }
}

final class SettingsStore {
    static let shared = SettingsStore()
    let fileURL: URL
    private var saveWorkItem: DispatchWorkItem?

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("FloatVideo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("native-settings-v2.json")
    }

    func load() -> AppSettings {
        guard let data = try? Data(contentsOf: fileURL),
              var decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return .defaultSettings
        }
        let validIds = Set(["bilibili", "youtube", "douyin"] + decoded.customSites.map { $0.id })
        if !validIds.contains(decoded.platform) {
            decoded.platform = "bilibili"
        }
        if decoded.orientation != "portrait" {
            decoded.orientation = "landscape"
        }
        decoded.opacity = min(max(decoded.opacity, 0.4), 1.0)
        for id in validIds {
            decoded.setScale(decoded.scale(for: id), for: id)
        }
        decoded.landscapeSize.width = min(max(decoded.landscapeSize.width, 300), 1920)
        decoded.landscapeSize.height = min(max(decoded.landscapeSize.height, 200), 1200)
        decoded.portraitSize.width = min(max(decoded.portraitSize.width, 260), 1200)
        decoded.portraitSize.height = min(max(decoded.portraitSize.height, 320), 1600)
        return decoded
    }

    func save(_ settings: AppSettings, immediate: Bool = false) {
        saveWorkItem?.cancel()
        let writeBlock = { [fileURL] in
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(settings) {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
        if immediate {
            writeBlock()
        } else {
            let item = DispatchWorkItem(block: writeBlock)
            saveWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: item)
        }
    }
}
