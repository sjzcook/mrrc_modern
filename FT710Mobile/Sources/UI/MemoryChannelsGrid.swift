import SwiftUI

struct MemoryChannelsGrid: View {
    @EnvironmentObject var viewModel: RadioViewModel
    @State private var original: MemoryChannelsManager.MemoryChannel?
    @State private var name = ""
    @State private var frequency = ""
    @State private var mode = ""
    @State private var modeOptions = RadioState.uiModes
    @State private var editing = false

    private func edit(_ channel: MemoryChannelsManager.MemoryChannel?) {
        if channel == nil && viewModel.memChannels.freeIndex == nil {
            viewModel.showError(title: "存储已满", message: "请长按已存频率，删除一条后再添加。")
            return
        }
        original = channel
        name = channel?.name ?? ""
        mode = channel?.mode ?? viewModel.state.modeName
        // Other clients may have saved a mode outside the quick controls.
        modeOptions = RadioState.uiModes
        if !modeOptions.contains(mode) { modeOptions.append(mode) }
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
        .sheet(isPresented: $editing) {
            NavigationStack {
                Form {
                    Section {
                        TextField("名称（可选）", text: $name)
                        LabeledContent("频率（MHz）") {
                            TextField("例如 7.050", text: $frequency)
                                .multilineTextAlignment(.trailing)
                                .keyboardType(.decimalPad)
                        }
                        Picker("通联模式", selection: $mode) {
                            ForEach(modeOptions, id: \.self) { option in
                                Text(RadioState.modeDisplayNames[option] ?? option).tag(option)
                            }
                        }
                        .pickerStyle(.menu)
                    } footer: {
                        Text("频率范围：0.03–75 MHz，最多 6 位小数。")
                    }
                }
                .navigationTitle(original == nil ? "添加频率" : "编辑频率")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { editing = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("确定") {
                            guard let hz = FrequencyInput.parseMHz(frequency) else { return }
                            editing = false
                            viewModel.saveMemory(original: original, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                                 freq: hz, mode: mode)
                        }
                        .disabled(FrequencyInput.parseMHz(frequency) == nil || !viewModel.state.ctrlConnected || !viewModel.memChannels.canWrite)
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
}
