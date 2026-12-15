import CoreGraphics
import Foundation
import ImageIO
import UIKit

/// 一帧瓦片容器（P2PT，小端）。
/// `"P2PT"(4B) | ver=1(1B) | full(1B) | tileSize u16le | width u16le | height u16le | count u32le`
/// `count × { x u16le | y u16le | w u16le | h u16le | len u32le | jpeg[len] }`
struct TileFrame {
    struct Tile {
        var x: Int
        var y: Int
        var w: Int
        var h: Int
        var jpeg: Data
    }

    var full: Bool
    var tileSize: Int
    var width: Int
    var height: Int
    var tiles: [Tile]
}

enum TileParseError: LocalizedError {
    case empty
    case tooShort(Int)
    case badMagic
    case badVersion(Int)
    case badCanvas(Int, Int)
    case brokenTile(index: Int)

    var errorDescription: String? {
        switch self {
        case .empty:
            return "没有收到画面数据"
        case .tooShort(let count):
            return "画面数据不完整（仅 \(count) 字节）"
        case .badMagic:
            return "画面数据格式不对（缺少 P2PT 标识）"
        case .badVersion(let version):
            return "画面数据版本不支持（ver=\(version)）"
        case .badCanvas(let width, let height):
            return "画面尺寸异常（\(width)×\(height)）"
        case .brokenTile(let index):
            return "第 \(index + 1) 个瓦片损坏"
        }
    }
}

enum TileContainer {
    /// 画布上限，防止异常容器导致超大内存分配。
    static let maxSide = 6000

    static func parse(_ data: Data) throws -> TileFrame {
        let bytes = [UInt8](data)
        guard !bytes.isEmpty else { throw TileParseError.empty }
        guard bytes.count >= 16 else { throw TileParseError.tooShort(bytes.count) }
        guard bytes[0] == 0x50, bytes[1] == 0x32, bytes[2] == 0x50, bytes[3] == 0x54 else {
            throw TileParseError.badMagic
        }
        let version = Int(bytes[4])
        guard version == 1 else { throw TileParseError.badVersion(version) }
        let full = bytes[5] == 1
        let tileSize = Int(readU16(bytes, 6))
        let width = Int(readU16(bytes, 8))
        let height = Int(readU16(bytes, 10))
        let count = Int(readU32(bytes, 12))
        guard width > 0, height > 0, width <= maxSide, height <= maxSide else {
            throw TileParseError.badCanvas(width, height)
        }

        var offset = 16
        var tiles: [TileFrame.Tile] = []
        tiles.reserveCapacity(count)
        for index in 0..<count {
            guard offset + 12 <= bytes.count else { throw TileParseError.brokenTile(index: index) }
            let x = Int(readU16(bytes, offset))
            let y = Int(readU16(bytes, offset + 2))
            let w = Int(readU16(bytes, offset + 4))
            let h = Int(readU16(bytes, offset + 6))
            let length = Int(readU32(bytes, offset + 8))
            offset += 12
            guard length >= 0, offset + length <= bytes.count else {
                throw TileParseError.brokenTile(index: index)
            }
            let jpeg = Data(bytes[offset..<(offset + length)])
            offset += length
            if length > 0, w > 0, h > 0 {
                tiles.append(TileFrame.Tile(x: x, y: y, w: w, h: h, jpeg: jpeg))
            }
        }
        return TileFrame(full: full, tileSize: tileSize, width: width, height: height, tiles: tiles)
    }

    private static func readU16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        let low = UInt16(bytes[offset])
        let high = UInt16(bytes[offset + 1]) << 8
        return low | high
    }

    private static func readU32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        let b0 = UInt32(bytes[offset])
        let b1 = UInt32(bytes[offset + 1]) << 8
        let b2 = UInt32(bytes[offset + 2]) << 16
        let b3 = UInt32(bytes[offset + 3]) << 24
        return b0 | b1 | b2 | b3
    }
}

/// 把瓦片贴到画布：full=1 重建，full=0 只贴变化瓦片。坐标原点为左上（与容器一致）。
final class TileRenderer {
    private var context: CGContext?
    private var canvas: CGSize = .zero
    private(set) var currentSize: CGSize = .zero

    /// 丢弃缓存（会话结束时调用）。
    func reset() {
        context = nil
        canvas = .zero
        currentSize = .zero
    }

    func apply(_ frame: TileFrame) -> UIImage? {
        let target = CGSize(width: frame.width, height: frame.height)
        if context == nil || frame.full || canvas != target {
            guard let fresh = TileRenderer.makeContext(frame.width, frame.height) else {
                return nil
            }
            context = fresh
            canvas = target
            currentSize = target
        }
        guard let ctx = context else { return nil }

        for tile in frame.tiles {
            guard let image = TileRenderer.decode(tile.jpeg) else { continue }
            ctx.draw(
                image,
                in: CGRect(
                    x: CGFloat(tile.x),
                    y: CGFloat(tile.y),
                    width: CGFloat(tile.w),
                    height: CGFloat(tile.h)
                )
            )
        }

        guard let cgImage = ctx.makeImage() else { return nil }
        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
    }

    private static func makeContext(_ width: Int, _ height: Int) -> CGContext? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        // 容器坐标是左上原点；位图上下文默认左下原点，翻转一次后画出来的图是正的。
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .low
        ctx.setFillColor(CGColor(red: 0.02, green: 0.03, blue: 0.05, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx
    }

    private static func decode(_ data: Data) -> CGImage? {
        guard !data.isEmpty else { return nil }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceShouldCache: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary)
    }
}
