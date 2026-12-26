import Foundation
import Combine

/// Server slots retain their indices even when the grid hides empty entries.
@MainActor
final class MemoryChannelsManager: ObservableObject {
    @Published private(set) var channels: [MemoryChannel?] = []
    @Published private(set) var pending = false
    private var slots: [Any] = []

    var canWrite: Bool { !slots.isEmpty && !pending }
    var freeIndex: Int? { slots.firstIndex { $0 is NSNull } }

    struct MemoryChannel: Codable, Identifiable, Equatable {
        var id: Int { index }
        let index: Int
        var name: String
        var freq: Int
        var mode: String

        var freqDisplay: String {
            String(format: "%d.%03d.%03d", freq / 1_000_000, (freq % 1_000_000) / 1000, freq % 1000)
        }
    }

    func loadFromServer(_ raw: [Any]) {
        slots = raw
        pending = false
        channels = raw.enumerated().map { index, value in
            guard let item = value as? [String: Any], let freq = item["freq"] as? Int else { return nil }
            let name = item["label"] as? String ?? item["name"] as? String ?? ""
            return MemoryChannel(index: index, name: name.isEmpty ? "M\(index + 1)" : name,
                                 freq: freq, mode: item["mode"] as? String ?? "USB")
        }
    }

    // memSave replaces the whole list. Patch only the target in the latest
    // snapshot, retaining nulls and fields supplied by other clients.
    func saveMessage(original: MemoryChannel?, name: String, freq: Int, mode: String) -> [String: Any]? {
        guard canWrite, let index = original?.index ?? freeIndex,
              channels.indices.contains(index), channels[index] == original else { return nil }
        var updated = slots
        var item = slots[index] as? [String: Any] ?? [:]
        item["label"] = name.isEmpty ? "M\(index + 1)" : name
        item["freq"] = freq
        item["mode"] = original?.mode ?? mode
        updated[index] = item
        pending = true
        return ["type": "memSave", "channels": updated]
    }

    func deleteMessage(_ channel: MemoryChannel) -> [String: Any]? {
        guard canWrite, channels.indices.contains(channel.index), channels[channel.index] == channel else { return nil }
        pending = true
        return ["type": "memDelete", "index": channel.index]
    }

    func rejectWrite() {
        pending = false
    }
}
