// AnnotationScale: annotations drawn at the screen's resolution. macOS 27's PDFKit draws the page's text in tiles at
// the zoom times the screen's scale, but each annotation (a note, a text, a drawing, an area, a mark, a LaTeX link's
// box) in a layer of its own, a PDFPageLayerAnnotationEffect, left at contentsScale 1: one pixel a page point,
// magnified on screen, so every annotation came out in big pixels. Not Proof's: a bare PDFView shows it, the file's
// appearances are vector, and the page drawn by Core Graphics is sharp; DEVONthink's users met it with macOS 27
// (discourse.devontechnologies.com/t/87665), skim-dark worked round it (github.com/esimioni/skim-dark). PDFKit already
// knows the scale: it keeps it on each annotation (its private scaleFactor, 2.9 fitted and 6.0 at 300% on a Retina
// screen) and draws the layer again itself after every zoom. Only the step from one to the other is missing, so the fix
// is that step: as the layer draws, it takes its annotation's scale. Nothing follows the zoom or the scroll. Capped at
// 8 million pixels a layer (an area round a whole page at the largest zoom would want gigabytes): past it, softer. When
// Apple mends it the layer already has its scale and this does nothing; with no such class or key, nothing either.
import AppKit
import PDFKit
import ObjectiveC

enum AnnotationScale {
    private static let most: CGFloat = 8 * 1024 * 1024   // pixels a layer

    /// Once a process: the layer class's display given a first step, then CALayer's own display.
    static let install: Void = {
        guard let effect = NSClassFromString("PDFPageLayerAnnotationEffect"), effect.isSubclass(of: CALayer.self),
              let base = class_getInstanceMethod(CALayer.self, #selector(CALayer.display)) else { return }
        typealias Display = @convention(c) (CALayer, Selector) -> Void
        let display = unsafeBitCast(method_getImplementation(base), to: Display.self)
        let first: @convention(block) (CALayer) -> Void = { layer in
            scale(layer)
            display(layer, #selector(CALayer.display))
        }
        // the class has no display of its own (it draws in drawInContext:): added to it, CALayer's left alone
        class_addMethod(effect, #selector(CALayer.display), imp_implementationWithBlock(first), method_getTypeEncoding(base))
    }()

    private static func scale(_ layer: CALayer) {
        guard layer.responds(to: NSSelectorFromString("annotation")),
              let a = layer.value(forKey: "annotation") as? PDFAnnotation, a.responds(to: NSSelectorFromString("scaleFactor")),
              let k = a.value(forKey: "scaleFactor") as? CGFloat, k > 0 else { return }
        let area = layer.bounds.width * layer.bounds.height
        let wanted = max(1, area > 0 ? min(k, (most / area).squareRoot()) : k)
        if abs(layer.contentsScale - wanted) > 0.01 { layer.contentsScale = wanted }
    }
}

/// PDFKit's comment badge kept hidden. macOS 27's PDFKit lays a small bubble over the page at the top right of a
/// highlight or an underline that has a note, once the file is read (a note made in the session has none until it is
/// opened again), as Preview shows it: a second way into the same note, over Proof's own sign and the mark's popover.
/// It is not drawn into the page but is a view of its own, a PDFCursorManagingImageView, 16 points square, laid on the
/// page's view: as it comes into the window it is hidden. Not in the file, which keeps the note where every reader
/// finds it; Preview keeps its bubble. With no such class, nothing.
enum CommentBadge {
    static let install: Void = {
        guard let badge = NSClassFromString("PDFCursorManagingImageView"), badge.isSubclass(of: NSView.self),
              let base = class_getInstanceMethod(NSView.self, #selector(NSView.viewDidMoveToWindow)) else { return }
        typealias Moved = @convention(c) (NSView, Selector) -> Void
        let moved = unsafeBitCast(method_getImplementation(base), to: Moved.self)
        let hidden: @convention(block) (NSView) -> Void = { v in
            moved(v, #selector(NSView.viewDidMoveToWindow))
            v.isHidden = true
        }
        // the class has no viewDidMoveToWindow of its own: added to it, NSView's left alone
        class_addMethod(badge, #selector(NSView.viewDidMoveToWindow), imp_implementationWithBlock(hidden), method_getTypeEncoding(base))
    }()
}
