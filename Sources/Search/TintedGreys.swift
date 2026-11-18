import AppKit
import SwiftUI

// Manifold: in a space with a colour, the column's greys wear it too. The
// column's ground takes a faint wash of the space's colour (SpaceWash), but
// the live tab, the one under the pointer, the pinned squares and the live
// square were plain greys over it, the same in every space. Here each grey
// takes the same share of the colour the ground does, so a tab follows the
// space's tint and stands out from the ground by as much as it did.
//
// Each set is made once and kept. The column hands its greys down to every
// row, and SwiftUI tells whether they changed by comparing them as they lie
// in memory: greys made afresh at each drawing never compared equal, so
// every row was drawn again each time the column was.

@MainActor
enum TintedGreys {
    private static var made: [String: Greys] = [:]

    /// The greys for the column, on its ground (`onFrame`: the window's,
    /// beside the page's card), in a space of colour `colour` (nil: none).
    static func greys(onFrame: Bool, colour: Int?, dark: Bool) -> Greys {
        guard colour != nil else { return onFrame ? .frame : .white }
        let key = "\(onFrame) \(colour ?? -1) \(dark)"
        if let kept = made[key] { return kept }
        let greys = make(onFrame: onFrame, colour: colour, dark: dark)
        made[key] = greys
        return greys
    }

    private static func make(onFrame: Bool, colour: Int?, dark: Bool) -> Greys {
        let base: Greys = onFrame ? .frame : .white
        guard let colour, let share = Spaces.wash(colour, dark: dark),
              let tint = NSColor(Spaces.colours[colour]).usingColorSpace(.sRGB) else { return base }
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        func mixed(_ grey: NSColor, alpha: CGFloat = 1) -> Color {
            var resolved = grey
            appearance?.performAsCurrentDrawingAppearance {
                resolved = grey.usingColorSpace(.sRGB) ?? grey
            }
            let mix = resolved.blended(withFraction: share, of: tint) ?? resolved
            return Color(nsColor: mix.withAlphaComponent(alpha))
        }
        let ns = Palette.NS.self
        return onFrame
            ? Greys(wash: mixed(ns.sideWash), hover: mixed(ns.sideHover),
                    tile: mixed(ns.sideTile), pinLive: mixed(ns.sidePinLive))
            : Greys(wash: mixed(ns.wash), hover: mixed(ns.hover),
                    tile: mixed(ns.wash, alpha: 0.55), pinLive: mixed(ns.pinLive))
    }
}
