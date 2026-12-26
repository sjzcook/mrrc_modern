import SwiftUI

struct MemoryChannelsView: View {
    @EnvironmentObject var viewModel: RadioViewModel

    let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 5)

    var body: some View {
        VStack(spacing: 2) {
            Text("MEMORY").font(.system(size: 9, weight: .bold)).foregroundColor(.radioMuted)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(viewModel.memoryChannels) { ch in
                    Button(action: { viewModel.recallMemory(ch) }) {
                        VStack(spacing: 0) {
                            Text(ch.displayName).font(.system(size: 9, weight: .bold))
                                .foregroundColor(.radioAccent).lineLimit(1)
                            Text(ch.freqDisplay).font(.system(size: 7, design: .monospaced))
                                .foregroundColor(.radioMuted)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                        .background(Color.radioSurface).cornerRadius(4)
                    }
                }
            }
        }.padding(.horizontal, 12)
    }
}
