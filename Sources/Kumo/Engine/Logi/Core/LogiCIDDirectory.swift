//
//  LogiCIDDirectory.swift
//  Mos
//  Kumo uses localized labels for the mouse controls mapped by this engine.
//
//  Created by Mos on 2026/3/21.
//  Copyright © 2026 Caldis. All rights reserved.
//

import Foundation

/// HID++ control IDs and the stable event codes stored in mouse bindings.
struct LogiCIDDirectory {

    // MARK: - CID → MosCode 特殊映射 (Mos 自有逻辑)

    static let primaryMouseButtonCIDs: Set<UInt16> = [0x0050, 0x0051]

    /// 为常见鼠标按钮保留固定 MosCode (1000~1007)
    /// 其余 CID 使用公式: 2000 + CID
    private static let cidToCode: [UInt16: UInt16] = [
        0x0050: 1003,  // Left (diverted)
        0x0051: 1004,  // Right (diverted)
        0x0052: 1005,  // Middle (diverted)
        0x0053: 1006,  // Back (diverted)
        0x0056: 1007,  // Forward (diverted)
        0x00C3: 1000,  // Gesture
        0x00C4: 1001,  // Smart Shift
        0x00D7: 1002,  // Virtual Gesture
    ]

    /// HID++ controls that also surface as stable macOS mouse button numbers.
    /// These can fall back to the CGEvent path when BLE divert ownership is contested.
    private static let cidToNativeMouseButton: [UInt16: UInt16] = [
        0x0052: 2,  // Middle
        0x0053: 3,  // Back
        0x0056: 4,  // Forward
    ]

    private static let nativeMouseButtonToCID: [UInt16: UInt16] = {
        var reversed: [UInt16: UInt16] = [:]
        for (cid, button) in cidToNativeMouseButton { reversed[button] = cid }
        return reversed
    }()

    // MARK: - 反向映射缓存 (预计算)

    private static let codeToCID: [UInt16: UInt16] = {
        var reversed: [UInt16: UInt16] = [:]
        for (cid, code) in cidToCode { reversed[code] = cid }
        return reversed
    }()

    // MARK: - 名称查询

    /// 只显示有明确映射的鼠标功能。其他控件保留设备报告的编号，避免猜测实体键位。
    static func name(forCID cid: UInt16) -> String {
        switch cidToCode[cid] {
        case 1000: return "手势键"
        case 1001: return "SmartShift"
        case 1002: return "虚拟手势键"
        case 1003: return NSLocalizedString("mouseLeftClick", value: "左键", comment: "")
        case 1004: return NSLocalizedString("mouseRightClick", value: "右键", comment: "")
        case 1005: return NSLocalizedString("mouseMiddleClick", value: "中键", comment: "")
        case 1006: return NSLocalizedString("mouseBackClick", value: "后退", comment: "")
        case 1007: return NSLocalizedString("mouseForwardClick", value: "前进", comment: "")
        default: return String(format: "CID 0x%04X", UInt32(cid))
        }
    }

    /// 通过 MosCode 查询名称 (按键面板使用)
    static func name(forMosCode code: UInt16) -> String {
        guard let cid = toCID(code) else { return "Logi(\(code))" }
        return name(forCID: cid)
    }

    // MARK: - Code 转换

    /// CID → MosCode
    /// 已知 CID 最大值约 0x1200, 加 2000 后远小于 UInt16.max
    static func toMosCode(_ cid: UInt16) -> UInt16 {
        if let known = cidToCode[cid] { return known }
        let mapped = UInt32(2000) + UInt32(cid)
        return mapped <= UInt32(UInt16.max) ? UInt16(mapped) : UInt16(cid & 0x0FFF) + 2000
    }

    /// MosCode → CID (反向映射, O(1))
    static func toCID(_ mosCode: UInt16) -> UInt16? {
        if let cid = codeToCID[mosCode] { return cid }
        if mosCode >= 2000 { return mosCode - 2000 }
        return nil
    }

    /// Native macOS mouse button number for a HID++ CID, if Mos can safely alias it.
    static func nativeMouseButton(forCID cid: UInt16) -> UInt16? {
        return cidToNativeMouseButton[cid]
    }

    /// Native macOS mouse button number for a Logi MosCode, if Mos can safely alias it.
    static func nativeMouseButton(forMosCode mosCode: UInt16) -> UInt16? {
        guard let cid = toCID(mosCode) else { return nil }
        return nativeMouseButton(forCID: cid)
    }

    /// HID++ CID for a native macOS mouse button number, when Mos knows a stable alias.
    static func cid(forNativeMouseButton button: UInt16) -> UInt16? {
        return nativeMouseButtonToCID[button]
    }

    /// 判断按钮码是否属于 Logitech HID++ 专有范围
    static func isLogitechCode(_ code: UInt16) -> Bool {
        return code >= 1000
    }
}
