import SwiftUI

struct MemoryChannelsGrid: View {
    @EnvironmentObject var viewModel: RadioViewModel
    @State private var original: MemoryChannelsManager.MemoryChannel?
    @State private var name = ""
    @State private var frequency = ""
    @State private var mode = ""
    @State private var editing = false

    private func edit(_ channel: MemoryChannelsManager.MemoryChannel?) {
        if channel == nil && viewModel.memChannels.freeIndex == nil {
            viewModel.showError(title: "存储已满", message: "请长按已存频率，删除一条后再添加。")
            return
        }
        original = channel
        name = channel?.name ?? ""
        mode = channel?.mode ?? viewModel.state.modeName
        let hz = channel?.freq ?? viewModel.state.activeFreq
        frequency = String(format: "%d.%06d", hz / 1_000_000, hz % 1_000_000)
        editing = true
    }

    var body: some View {
        let saved = viewModel.memoryChannels.compactMap { $0 }
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: saved.count > 5 ? 4 : 3)
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(saved) { channel in
                Button(action: { viewModel.recallMemory(channel.index) }) {
                    VStack(spacing: 2) {
                        Text(channel.name)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.radioAccent)
                        Text(channel.freqDisplay)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.radioText)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(Color.radioSurface)
                    .cornerRadius(4)
                }
                .contextMenu {
                    Button("编辑", systemImage: "pencil") { edit(channel) }
                    Button("删除", systemImage: "trash", role: .destructive) {
                        viewModel.deleteMemory(channel)
                    }
                }
            }
            Button { edit(nil) } label: {
                Image(systemName: "plus")
                    .font(.headline)
                    .foregroundColor(.radioAccent)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(Color.radioSurface).cornerRadius(4)
            }
            .accessibilityLabel("添加频率")
        }
        .padding(.horizontal, 6)
        .disabled(!viewModel.state.ctrlConnected || !viewModel.memChannels.canWrite)
        .alert(original == nil ? "添加频率" : "编辑频率", isPresented: $editing) {
            TextField("名称（可选）", text: $name)
            TextField("频率（MHz）", text: $frequency).keyboardType(.decimalPad)
            Button("取消", role: .cancel) {}
            Button("确定") {
                guard let hz = FrequencyInput.parseMHz(frequency) else { return }
                viewModel.saveMemory(original: original, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                     freq: hz, mode: mode)
            }
            .disabled(FrequencyInput.parseMHz(frequency) == nil || !viewModel.state.ctrlConnected || !viewModel.memChannels.canWrite)
        } message: {
            Text("频率单位：MHz（0.03–75，最多 6 位小数）")
        }
    }
}
