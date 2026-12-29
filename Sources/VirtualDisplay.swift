import CoreGraphics
import Foundation

/// An invisible screen that exists while the lid is shut, so the desktop session
/// stays live and screenshots, clicks and typing still have somewhere to land.
final class VirtualDisplay {
    private static let vendorID: UInt32 = 0xA3A3
    private let display: CGVirtualDisplay

    /// `size` is in points; the backing store is 2x.
    init?(size: CGSize) {
        let width = UInt32(size.width), height = UInt32(size.height)
        let descriptor = CGVirtualDisplayDescriptor()
        descriptor.queue = .main
        descriptor.name = "Awake"
        descriptor.maxPixelsWide = width * 2
        descriptor.maxPixelsHigh = height * 2
        descriptor.sizeInMillimeters = CGSize(width: size.width * 0.2, height: size.height * 0.2)
        descriptor.vendorID = Self.vendorID
        descriptor.productID = 1
        descriptor.serialNum = 1

        let settings = CGVirtualDisplaySettings()
        settings.hiDPI = 1
        settings.modes = [CGVirtualDisplayMode(width: width, height: height, refreshRate: 60)]

        guard let display = CGVirtualDisplay(descriptor: descriptor), display.apply(settings) else { return nil }
        self.display = display
    }

    private static var online: [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    /// A monitor other than the laptop's own panel and our virtual one.
    static var hasExternalDisplay: Bool {
        online.contains { CGDisplayIsBuiltin($0) == 0 && CGDisplayVendorNumber($0) != vendorID }
    }

    static var builtInSize: CGSize? {
        online.first { CGDisplayIsBuiltin($0) != 0 }
            .map { CGDisplayBounds($0).size }
            .flatMap { $0.width > 0 ? $0 : nil }
    }
}
