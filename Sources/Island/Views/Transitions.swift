import SwiftUI
import IslandCore

/// Content arrives the way Alcove's does: from slightly below, small, blurred and transparent.
struct IslandEnterModifier: ViewModifier {
    var shown: Bool
    var height: CGFloat

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown ? 1 : 0.8)
            .offset(y: shown ? 0 : height / 3)
            .opacity(shown ? 1 : 0)
            .blur(radius: shown ? 0 : height / 6)
    }
}

/// And leaves by squeezing sideways into a blur.
struct IslandExitModifier: ViewModifier {
    var shown: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: shown ? 1 : 0.75, y: 1)
            .opacity(shown ? 1 : 0)
            .blur(radius: shown ? 0 : 10)
    }
}

extension AnyTransition {
    /// With Reduce Motion on, content only fades: no scale, slide or blur.
    static func islandContent(height: CGFloat) -> AnyTransition {
        if ReduceMotion.isOn {
            return .asymmetric(insertion: AnyTransition.opacity.animation(IslandMotion.contentIn.animation),
                               removal: AnyTransition.opacity.animation(IslandMotion.contentOut.animation))
        }
        return .asymmetric(
            insertion: AnyTransition.modifier(active: IslandEnterModifier(shown: false, height: height),
                                              identity: IslandEnterModifier(shown: true, height: height))
                .animation(IslandMotion.contentIn.animation),
            removal: AnyTransition.modifier(active: IslandExitModifier(shown: false),
                                            identity: IslandExitModifier(shown: true))
                .animation(IslandMotion.contentOut.animation)
        )
    }
}
