//
//  DeviceIdentity.swift
//  设备身份链（buvid / fp_local / devicefingerprint / guestid / session_id / protobuf 头）
//  与 Android 版 bili_local/device.py 一一对应：同一 seed 得同一套值，跨请求恒定。
//
//  devicefingerprint 是 com.bilibili.lib.biliid.utils.Md5Utils#getDeviceFingerprint 的逐位移植。
//

import Foundation
import CryptoKit

struct DeviceProfile {
    var model = "PHK110"
    var brand = "OnePlus"
    var osVersion = "15"
    var osBuild = "AP3A.240617.008"
    var appVer = "9.9.0"
    var build = "9090300"
    var innerVer = "9090310"
    var mallVersion = "9090300"
    var channel = "alifenfa"
    var network = 2
    var carrier = "46001"
    var tz = "Asia/Shanghai"
    var tzOffset = "+08:00"
    var lang = "zh"
    var script = "Hans"
    var region = "CN"
    var locale = "zh-Hans_CN"
    var seed: String = "PHK110|OnePlus|9090300|alifenfa"

    var fingerprintRaw: String {
        let blob = [brand, model, osVersion, osBuild, appVer, build, channel, seed].joined(separator: ";")
        let d = SHA256.hash(data: Data(blob.utf8))
        return d.map { String(format: "%02x", $0) }.joined()
    }
}

enum DeviceIdentity {

    static func md5(_ s: String) -> String { Signer.md5(s) }
    static func dig(_ seed: String, _ tag: String) -> String { md5("\(seed)|\(tag)") }

    static func tail5(_ seed: String, _ tag: String) -> String {
        let h = dig(seed, "\(tag)|tail")
        let prefix = String(h.prefix(10))
        let v = UInt64(prefix, radix: 16) ?? 0
        return String(format: "%05llu", v % 100000)
    }

    static func buvid(_ p: DeviceProfile, prefix: String = "XX") -> String {
        prefix + String(dig(p.seed, "buvid").prefix(30)).uppercased() + tail5(p.seed, "buvid")
    }

    static func localBuvid(_ p: DeviceProfile, prefix: String = "XU") -> String {
        prefix + String(dig(p.seed, "local_buvid").prefix(30)).uppercased() + tail5(p.seed, "local_buvid")
    }

    static func uuidForm(_ h32: String) -> String {
        let h = h32.uppercased()
        func seg(_ a: Int, _ b: Int) -> String { String(h[h.index(h.startIndex, offsetBy: a)..<h.index(h.startIndex, offsetBy: b)]) }
        return "\(seg(0,8))-\(seg(8,12))-\(seg(12,16))-\(seg(16,20))-\(seg(20,32))"
    }

    static func buvid3(_ p: DeviceProfile) -> String {
        uuidForm(dig(p.seed, "buvid3")) + tail5(p.seed, "buvid3") + "infoc"
    }

    static func buvid4(_ p: DeviceProfile) -> String {
        uuidForm(dig(p.seed, "buvid4")) + "-" + tail5(p.seed, "buvid4") + "infoc"
    }

    static func buvidFp(_ p: DeviceProfile) -> String { dig(p.seed, "buvid_fp") }

    static func guestId(_ p: DeviceProfile) -> String {
        let h = dig(p.seed, "guestid")
        let sub = String(h.prefix(12))
        let v = UInt64(sub, radix: 16) ?? 0
        return "2" + String(format: "%013llu", v % 1_000_000_000_0000)
    }

    static func sessionId(_ p: DeviceProfile) -> String { String(dig(p.seed, "session").prefix(8)) }

    static func fp(_ p: DeviceProfile, ts: TimeInterval = Date().timeIntervalSince1970, salt: String) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMddHHmmss"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        let stamp = f.string(from: Date(timeIntervalSince1970: ts))
        let head = dig(p.seed, "fp_digest")
        let tail = md5("\(head)|\(stamp)|\(salt)").prefix(18)
        return head + stamp + String(tail)
    }

    static func auroraEid(_ p: DeviceProfile) -> String {
        let hex = String(dig(p.seed, "aurora").prefix(18))
        var data = Data()
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2)
            if let b = UInt8(hex[idx..<next], radix: 16) { data.append(b) }
            idx = next
        }
        return data.base64EncodedString()
    }

    // ---- Md5Utils.getDeviceFingerprint 逐位移植 ----
    private static func scrambleIndex(_ i2: Int, _ arr: [Int]) -> Int {
        let length = arr.count
        let half = length / 2
        var i13 = i2 - arr[i2]
        if i13 < half { i13 = length - (half - i13) }
        let i14 = arr[i13]
        var n = 0
        while n < i14 {
            i13 -= 1
            if i13 < half { i13 = length - 1 }
            n += 1
        }
        return (i14 + arr[i13]) % half
    }

    static func deviceFingerprint(_ raw: String) -> String {
        let m = md5(raw)
        var arr = m.map { Int(String($0), radix: 16) ?? 0 }
        let ia = scrambleIndex(m.count - 1, arr)
        let ib = scrambleIndex(m.count - 2, arr)
        var chars = Array(m)
        let hex = Array("0123456789abcdef")
        chars[ia] = hex[ib]
        return String(chars)
    }

    // ---- protobuf 头（与抓包逐字节一致）----
    static func localeBin(_ p: DeviceProfile) -> String {
        var body = Data()
        body.append(contentsOf: [0x0a, 0x0e, 0x0a, 0x02]) // 占位后按真实构造
        // 直接按字段构造
        func varint(_ v: Int) -> Data {
            var x = v; var out = Data()
            while true {
                var b = UInt8(x & 0x7f); x >>= 7
                if x != 0 { b |= 0x80; out.append(b) } else { out.append(b); break }
            }
            return out
        }
        func fStr(_ field: Int, _ s: String) -> Data {
            let d = Data(s.utf8)
            var out = varint(field << 3 | 2)
            out.append(varint(d.count))
            out.append(d)
            return out
        }
        let cur = fStr(1, p.lang) + fStr(2, p.script) + fStr(3, p.region)
        let sys = fStr(1, p.lang) + fStr(3, p.region)
        var out = Data()
        out.append(varint(1 << 3 | 2)); out.append(varint(cur.count)); out.append(cur)
        out.append(varint(2 << 3 | 2)); out.append(varint(sys.count)); out.append(sys)
        out.append(fStr(4, p.tz))
        out.append(fStr(5, p.tzOffset))
        return out.base64EncodedString()
    }

    static func networkBin(_ p: DeviceProfile) -> String {
        func varint(_ v: Int) -> Data {
            var x = v; var out = Data()
            while true {
                var b = UInt8(x & 0x7f); x >>= 7
                if x != 0 { b |= 0x80; out.append(b) } else { out.append(b); break }
            }
            return out
        }
        func fStr(_ field: Int, _ s: String) -> Data {
            let d = Data(s.utf8)
            var out = varint(field << 3 | 2); out.append(varint(d.count)); out.append(d); return out
        }
        func fFloat(_ field: Int, _ v: Float) -> Data {
            var out = varint(field << 3 | 5)
            var bits = v.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { out.append(contentsOf: $0) }
            return out
        }
        let inner = fFloat(1, 0.985401451587677)
        var out = Data()
        out.append(varint(1 << 3)); out.append(varint(p.network))
        out.append(fStr(3, p.carrier))
        out.append(varint(5 << 3 | 2)); out.append(varint(inner.count)); out.append(inner)
        return out.base64EncodedString().trimmingCharacters(in: CharacterSet(charactersIn: "="))
    }

    static func traceId() -> String {
        let a = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let tail = String(a.suffix(16))
        return "\(a):\(tail):0:0"
    }

    static func magent(_ p: DeviceProfile) -> String {
        "BILI_PHONE_ANDROID_\(p.osVersion)_\(p.appVer)_\(p.build)"
    }

    static func userAgent(_ p: DeviceProfile, mall: Bool = true) -> String {
        var head = "Mozilla/5.0 BiliDroid/\(p.appVer) (bbcallen@gmail.com) "
        if mall { head += "mallVersion/\(p.mallVersion) mNative/1 magent/\(magent(p)) " }
        return head + "\(p.appVer) os/android model/\(p.model) mobi_app/android build/\(p.build) channel/\(p.channel) innerVer/\(p.innerVer) osVer/\(p.osVersion) network/\(p.network)"
    }
}
