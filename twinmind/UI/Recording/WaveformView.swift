import SwiftUI

// MARK: - WaveformView
//
// Renders a scrolling bar-chart waveform driven by normalised audio power samples [0, 1].

struct WaveformView: View {
    let level: Float
    var barCount: Int = 40
    var activeColor: Color = .red
    var inactiveColor: Color = Color(.systemGray5)
    var isRecording: Bool = true

    @State private var samples: [Float] = Array(repeating: 0, count: 40)

    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<samples.count, id: \.self) { i in
                    let h = max(4, CGFloat(samples[i]) * geo.size.height)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(isRecording ? activeColor : inactiveColor)
                        .frame(width: barWidth(in: geo.size.width), height: h)
                        .animation(.easeOut(duration: 0.08), value: samples[i])
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .onChange(of: level) { _, newLevel in
            appendSample(newLevel)
        }
    }

    private func barWidth(in totalWidth: CGFloat) -> CGFloat {
        (totalWidth - CGFloat(samples.count - 1) * 2) / CGFloat(samples.count)
    }

    private func appendSample(_ value: Float) {
        samples.removeFirst()
        // Apply light smoothing
        let smoothed = (samples.last ?? 0) * 0.3 + value * 0.7
        samples.append(smoothed)
    }
}

// MARK: - Compact single-bar level meter

struct AudioLevelMeter: View {
    let level: Float
    var color: Color = .red

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(.systemGray5))
                RoundedRectangle(cornerRadius: 4)
                    .fill(color)
                    .frame(width: geo.size.width * CGFloat(level))
                    .animation(.easeOut(duration: 0.1), value: level)
            }
        }
    }
}

#Preview {
    WaveformView(level: 0.6)
        .frame(height: 60)
        .padding()
}
