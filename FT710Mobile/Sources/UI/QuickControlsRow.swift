import SwiftUI

/// Mode and band menus, followed by cycling Filter · ATT · IPO buttons.
struct QuickControlsRow: View {
    @EnvironmentObject var viewModel: RadioViewModel

    @ViewBuilder
    private func menuItem(_ title: String, selected: Bool) -> some View {
        if selected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }

    // MARK: - Filter

    private var filterWidths: [(Int, Int)] {
        RadioState.filterWidthsForMode(viewModel.state.modeName)
    }

    private var filterIndex: Int {
        // 优先按当前 CAT 索引定位；如果当前索引不在精选列表里，再用带宽值回退匹配
        if let pos = filterWidths.firstIndex(where: { $0.0 == viewModel.state.filterWidth }) {
            return pos
        }
        guard let hz = viewModel.state.filterHz else { return 0 }
        return filterWidths.firstIndex(where: { $0.1 == hz }) ?? 0
    }

    private func cycleFilter() {
        let idx = (filterIndex + 1) % filterWidths.count
        viewModel.setFilter(filterWidths[idx].0)
    }

    // MARK: - ATT (CAT index: 0=OFF, 1=6dB, 2=12dB, 3=18dB)

    private let attValues: [Int] = [0, 1, 2, 3]
    private let attLabels = ["ATT OFF", "ATT 6dB", "ATT 12dB", "ATT 18dB"]

    private var attIndex: Int {
        attValues.firstIndex(of: viewModel.state.attenuator) ?? 0
    }

    private func cycleATT() {
        let idx = (attIndex + 1) % attValues.count
        viewModel.setAttenuator(attValues[idx])
    }

    // MARK: - IPO (preamp: 0=OFF, 1=AMP1, 2=AMP2)

    private let ipoValues: [Int] = [0, 1, 2]
    private let ipoLabels = ["IPO OFF", "IPO AMP1", "IPO AMP2"]

    private var ipoIndex: Int {
        ipoValues.firstIndex(of: viewModel.state.preamp) ?? 0
    }

    private func cycleIPO() {
        let idx = (ipoIndex + 1) % ipoValues.count
        viewModel.setPreamp(ipoValues[idx])
    }

    // MARK: - Body

    var body: some View {
        HStack(spacing: 4) {
            Menu {
                ForEach(RadioState.uiModes, id: \.self) { mode in
                    Button {
                        guard mode != viewModel.state.modeName else { return }
                        viewModel.setMode(mode)
                    } label: {
                        menuItem(RadioState.modeDisplayNames[mode] ?? mode, selected: mode == viewModel.state.modeName)
                    }
                }
            } label: {
                QuickControlLabel(label: viewModel.state.modeDisplay, color: .radioAccent)
            }
            Menu {
                ForEach(RadioState.bands.indices, id: \.self) { index in
                    let band = RadioState.bands[index]
                    Button {
                        // Don't reset a tuned frequency when reselecting its band.
                        guard band.name != viewModel.state.bandName else { return }
                        viewModel.setBand(band.defaultFreq)
                    } label: {
                        menuItem(band.name, selected: band.name == viewModel.state.bandName)
                    }
                }
            } label: {
                QuickControlLabel(label: viewModel.state.bandName, color: .radioAccent)
            }
            CycleTapButton(
                label: formatFilter(),
                color: .radioAccent,
                action: cycleFilter
            )
            CycleTapButton(
                label: attLabels[attIndex],
                color: attValues[attIndex] == 0 ? .radioMuted : .radioAccent,
                action: cycleATT
            )
            CycleTapButton(
                label: ipoLabels[ipoIndex],
                color: ipoValues[ipoIndex] == 0 ? .radioMuted : .radioAccent,
                action: cycleIPO
            )
        }
        .padding(.horizontal, 6)
    }

    private func formatFilter() -> String {
        guard let hz = viewModel.state.filterHz else { return "—" }
        return hz >= 1000 ? "\(hz/1000)k" : "\(hz)"
    }
}

// MARK: - Cycle Tap Button (轮转：点按循环)

struct CycleTapButton: View {
    let label: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            QuickControlLabel(label: label, color: color)
        }
    }
}

private struct QuickControlLabel: View {
    let label: String
    let color: Color

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .foregroundColor(.black)
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .background(color)
            .cornerRadius(6)
    }
}
