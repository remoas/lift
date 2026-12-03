import SwiftUI
import UIKit

/// Numbers on the dark share card. Volume is already in the lifter's unit.
struct ShareCardModel {
    var weekday: String
    var minutes: Int
    var sets: Int
    var volume: String
    var bests: [String]
    var hasBest: Bool { !bests.isEmpty }
}

/// Always-dark Ember card. Rendered with ImageRenderer and handed to the
/// system share sheet. Nothing is written to the photo library.
struct ShareCardView: View {
    let model: ShareCardModel

    private let canvas = Color(red: 0x0B / 255, green: 0x0B / 255, blue: 0x0C / 255)
    private let ink = Color(red: 0xF5 / 255, green: 0xF4 / 255, blue: 0xF1 / 255)
    private let secondary = Color(red: 0xA6 / 255, green: 0xA3 / 255, blue: 0x9E / 255)
    private let ember = Color(red: 1, green: 0x8A / 255, blue: 0x3D / 255)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.weekday)
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(statLine)
                .font(.system(size: 17).monospacedDigit())
                .foregroundStyle(secondary)
                .padding(.top, 8)
            Text(model.volume)
                .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(ink)
                .padding(.top, 20)
            if model.hasBest {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.bests.count == 1 ? "1 new best" : "\(model.bests.count) new bests")
                        .font(.system(size: 22, weight: .bold).monospacedDigit())
                        .foregroundStyle(ember)
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(ember)
                        .frame(width: 36, height: 4)
                    ForEach(Array(model.bests.prefix(3).enumerated()), id: \.offset) { _, name in
                        Text(name)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                    }
                }
                .padding(.top, 28)
            }
            Spacer(minLength: 24)
            Text("Lift")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ember)
        }
        .padding(28)
        .frame(width: 360, height: 480, alignment: .topLeading)
        .background(canvas)
    }

    private var statLine: String {
        let sets = model.sets == 1 ? "1 set" : "\(model.sets) sets"
        return "\(model.minutes) min · \(sets)"
    }
}

enum ShareCardRenderer {
    @MainActor
    static func image(for model: ShareCardModel) -> UIImage? {
        let card = ShareCardView(model: model)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        renderer.isOpaque = true
        renderer.proposedSize = ProposedViewSize(width: 360, height: 480)
        return renderer.uiImage
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
