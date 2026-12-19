//
//  Utils.swift
//  Mos
//  实用方法
//  Created by Caldis on 2017/3/24.
//  Copyright © 2017年 Caldis. All rights reserved.
//

import Cocoa

// 实用方法
public class Utils {


    class func extractRegexMatches(target: String = "", pattern: String) -> String {
        do {
            let regex = try NSRegularExpression(pattern: pattern, options: .caseInsensitive)
            let range = NSRange(location: 0, length: target.count)
            let result = regex.firstMatch(in: target, options: [], range: range)
            if let validResult = result {
                return NSString(string: target).substring(with: validResult.range) as String
            } else {
                return target
            }
        } catch {
            return target
        }
    }
    // 移除字符
    class func removingRegexMatches(target: String = "", pattern: String, replaceWith: String = "") -> String {
        do {
            let regex = try NSRegularExpression(pattern: pattern, options: .caseInsensitive)
            // NSRegularExpression operates on the UTF-16 view, so the range length must be the
            // UTF-16 unit count, not String.count (grapheme clusters). For strings containing
            // astral-plane characters (e.g. emoji in an app display name) the two differ and
            // grapheme-cluster length clips the trailing units, so the suffix fails to match.
            let range = NSRange(location: 0, length: target.utf16.count)
            return regex.stringByReplacingMatches(in: target, options: [], range: range, withTemplate: replaceWith)
        } catch {
            return target
        }
    }
    
    // 从路径获取应用图标
    class func getApplicationIcon(fromPath path: String?) -> NSImage {
        guard let validPath = path else {
            return NSWorkspace.shared.icon(forFile: "")
        }
        // 尝试完整路径对应的 Bundle 获取
        if let validBundle = Bundle.init(url: URL.init(fileURLWithPath: validPath)) {
            return NSWorkspace.shared.icon(forFile: validBundle.bundlePath)
        }
        // 尝试从子路径对应的 Bundle 获取
        let subPath = extractRegexMatches(target: validPath, pattern: #"\/?.*\.app"#)
        if let validBundle = Bundle.init(url: URL.init(fileURLWithPath: subPath)) {
            return NSWorkspace.shared.icon(forFile: validBundle.bundlePath)
        }
        // 从 Path 关联的 Bundle 获取
        return NSWorkspace.shared.icon(forFile: validPath)
    }
    // 从路径获取应用名称
    class func getApplicationName(fromPath path: String?) -> String {
        guard let validPath = path else {
            return "Invalid Name"
        }
        // 尝试完整路径对应的 Bundle 获取
        if let validBundle = Bundle.init(url: URL.init(fileURLWithPath: validPath)) {
            return (
                validBundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ??
                validBundle.object(forInfoDictionaryKey: "CFBundleName") as? String ??
                parseName(fromPath: validPath)
            )
        }
        // 尝试从子路径对应的 Bundle 获取
        let subPath = extractRegexMatches(target: validPath, pattern: #"\/?.*\.app"#)
        if let validBundle = Bundle.init(url: URL.init(fileURLWithPath: subPath)) {
            return (
                validBundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ??
                validBundle.object(forInfoDictionaryKey: "CFBundleName") as? String ??
                parseName(fromPath: validPath)
            )
        }
        return parseName(fromPath: validPath)
    }
    class func parseName(fromPath path: String) -> String {
        let applicationRawName = FileManager().displayName(atPath: path).removingPercentEncoding!
        return Utils.removingRegexMatches(target: applicationRawName, pattern: ".app")
    }
    
    static var runningApplicationThreshold = 60.0
    static var runningApplicationCache = [String: NSRunningApplication]()
    static var runningApplicationDetectTime = [String: Double]()
    class func getRunningApplicationProcessIdentifier(withBundleIdentifier bundleIdentifier: String) -> NSRunningApplication? {
        let now = NSDate().timeIntervalSince1970
        if now - (runningApplicationDetectTime[bundleIdentifier] ?? 0.0) > runningApplicationThreshold {
            let runningApplications = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            runningApplicationCache[bundleIdentifier] = runningApplications.count > 0 ? runningApplications[0] : nil
            runningApplicationDetectTime[bundleIdentifier] = now
        }
        return runningApplicationCache[bundleIdentifier] ?? nil
    }
}

/// 核心事件域 (ScrollCore 热键状态 / InputProcessor 绑定表 / ButtonUtils 缓存) 约定主线程 only,
/// 当前所有 CGEventTap 与 IOHIDManager 回调均调度于主 RunLoop。固化该隐式约定 (架构评估 P2-1)。
@inline(__always)
func assertMainThread(_ message: @autoclosure () -> String = "must run on main thread",
                      file: StaticString = #fileID, line: UInt = #line) {
    #if DEBUG
    assert(Thread.isMainThread, message(), file: file, line: line)
    #endif
}