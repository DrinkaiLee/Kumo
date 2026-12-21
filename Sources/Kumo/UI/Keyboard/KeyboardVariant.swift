import AtlasHardware
import Foundation

/// Enclosure dimensions in mm. Key pitch stays constant across laptop sizes.
enum KeyboardVariant: String, CaseIterable, Hashable {
    case air13, air15, pro14, pro16, airM1, pro13, neo
    case mechanical, magic, magicTouch, numeric, numericTouch

    var title: String {
        switch self {
        case .air13: return "MacBook Air 13 英寸"
        case .air15: return "MacBook Air 15 英寸"
        case .pro14: return "MacBook Pro 14 英寸"
        case .pro16: return "MacBook Pro 16 英寸"
        case .airM1: return "MacBook Air 13 英寸 · M1"
        case .pro13: return "MacBook Pro 13 英寸"
        case .neo: return "MacBook Neo 13 英寸"
        case .mechanical: return "全尺寸机械键盘"
        case .magic, .magicTouch: return "妙控键盘"
        case .numeric, .numericTouch: return "妙控键盘 · 数字小键盘"
        }
    }
    var menuTitle: String {
        if self == .pro13 { return title + " · Touch Bar" }
        return title + (magicModel != nil && touchID ? " · 触控 ID" : "")
    }
    var magicModel: MagicKeyboardModel? {
        switch self {
        case .magic: return .compact
        case .magicTouch: return .compactTouch
        case .numeric: return .numeric
        case .numericTouch: return .numericTouch
        default: return nil
        }
    }
    var laptop: Bool { self != .mechanical && magicModel == nil }
    var fullSize: Bool { self == .numeric || self == .numericTouch }
    var touchID: Bool { ![.magic, .numeric, .mechanical, .neo].contains(self) }
    var shortRow: Bool { magicModel != nil || self == .airM1 || self == .pro13 }
    var dimensions: CGSize {
        switch self {
        case .air13: return CGSize(width: 304.1, height: 215)
        case .air15: return CGSize(width: 340.4, height: 237.6)
        case .airM1, .pro13: return CGSize(width: 304.1, height: 212.4)
        case .pro14: return CGSize(width: 312.6, height: 221.2)
        case .pro16: return CGSize(width: 355.7, height: 248.1)
        case .neo: return CGSize(width: 297.5, height: 206.4)
        case .magic, .magicTouch: return CGSize(width: 278.9, height: 114.9)
        case .numeric, .numericTouch: return CGSize(width: 418.7, height: 114.9)
        case .mechanical: return CGSize(width: 448.625, height: 144.825)
        }
    }
    static func builtIn(model: String) -> Self? {
        switch model {
        case "Mac14,2", "Mac15,12", "Mac16,12", "Mac17,3": return .air13
        case "Mac14,15", "Mac15,13", "Mac16,13", "Mac17,4": return .air15
        case "MacBookAir10,1": return .airM1
        case "MacBookPro17,1", "Mac14,7": return .pro13
        case "MacBookPro18,3", "MacBookPro18,4", "Mac14,5", "Mac14,9", "Mac15,3", "Mac15,6", "Mac15,8",
            "Mac15,10", "Mac16,1", "Mac16,6", "Mac16,8", "Mac17,2", "Mac17,7", "Mac17,9", "Mac17,11",
            "Mac17,13", "Mac18,1":
            return .pro14
        case "MacBookPro18,1", "MacBookPro18,2", "Mac14,6", "Mac14,10", "Mac15,7", "Mac15,9", "Mac15,11",
            "Mac16,5", "Mac16,7", "Mac17,6", "Mac17,8", "Mac17,10", "Mac17,12":
            return .pro16
        case "Mac17,5": return .neo
        default: return nil
        }
    }
    static let local: Self? = {
        var buffer = [CChar](repeating: 0, count: 128)
        var length = buffer.count
        guard sysctlbyname("hw.model", &buffer, &length, nil, 0) == 0 else { return nil }
        return builtIn(model: String(cString: buffer))
    }()

    func size(for camera: Orbit, palmRest: Bool) -> CGSize {
        guard self != .mechanical else { return camera.keyboardSize }
        let height = laptop && palmRest ? 1250.0 : (fullSize ? 540.0 : 750.0)
        return CGSize(width: 1720, height: height + (camera.keyboardSize.height - 600) * 0.74)
    }
}
