import Foundation

/// Joules used by the chip since boot.
nonisolated struct ChipEnergy: Sendable {
    let total: Double
    let gpu: Double
}

/// Reads Apple Silicon's energy counters through the private IOReport library, the same source
/// `powermetrics` uses. Every failure maps to `nil`.
nonisolated final class ChipEnergyReader {
    private typealias CopyChannels = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFMutableDictionary>?
    private typealias Subscribe = @convention(c) (
        UnsafeRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, UInt64, CFTypeRef?
    ) -> UnsafeMutableRawPointer?
    private typealias CreateSamples = @convention(c) (UnsafeMutableRawPointer, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias ChannelText = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias ChannelInteger = @convention(c) (CFDictionary, Int32) -> Int64

    private let channels: CFMutableDictionary
    private let subscription: UnsafeMutableRawPointer
    private let createSamples: CreateSamples
    private let name: ChannelText
    private let unit: ChannelText
    private let integer: ChannelInteger

    init?() {
        guard
            let library = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW),
            let copySymbol = dlsym(library, "IOReportCopyChannelsInGroup"),
            let subscribeSymbol = dlsym(library, "IOReportCreateSubscription"),
            let samplesSymbol = dlsym(library, "IOReportCreateSamples"),
            let nameSymbol = dlsym(library, "IOReportChannelGetChannelName"),
            let unitSymbol = dlsym(library, "IOReportChannelGetUnitLabel"),
            let integerSymbol = dlsym(library, "IOReportSimpleGetIntegerValue"),
            let channels = unsafeBitCast(copySymbol, to: CopyChannels.self)("Energy Model" as CFString, nil, 0, 0, 0)?
                .takeRetainedValue()
        else { return nil }
        var subscribed: Unmanaged<CFMutableDictionary>?
        guard let subscription = unsafeBitCast(subscribeSymbol, to: Subscribe.self)(nil, channels, &subscribed, 0, nil)
        else { return nil }
        self.channels = channels
        self.subscription = subscription
        createSamples = unsafeBitCast(samplesSymbol, to: CreateSamples.self)
        name = unsafeBitCast(nameSymbol, to: ChannelText.self)
        unit = unsafeBitCast(unitSymbol, to: ChannelText.self)
        integer = unsafeBitCast(integerSymbol, to: ChannelInteger.self)
    }

    func read() -> ChipEnergy? {
        guard
            let sample = createSamples(subscription, channels, nil)?.takeRetainedValue() as NSDictionary?,
            let entries = sample["IOReportChannels"] as? [NSDictionary]
        else { return nil }
        var cpu: Double?
        var gpu: Double?
        var other = 0.0
        for entry in entries {
            let channel = entry as CFDictionary
            guard
                let name = name(channel)?.takeUnretainedValue() as String?,
                let unit = unit(channel)?.takeUnretainedValue() as String?,
                let scale = ["mJ": 1e-3, "uJ": 1e-6, "nJ": 1e-9][unit.trimmingCharacters(in: .whitespaces)]
            else { continue }
            let joules = Double(integer(channel, 0)) * scale
            // Ultra chips report one CPU channel per die.
            if name.hasSuffix("CPU Energy") {
                cpu = (cpu ?? 0) + joules
            } else if name == "GPU Energy" {
                gpu = (gpu ?? 0) + joules
            } else if name.hasPrefix("ANE") || name.hasPrefix("DRAM") {
                other += joules
            }
        }
        guard let cpu, let gpu else { return nil }
        return ChipEnergy(total: cpu + gpu + other, gpu: gpu)
    }
}
