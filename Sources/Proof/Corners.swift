// Rounded page corners, a Setting. PDFKit draws each page in a view of its own (PDFPageView, made as pages come into
// view, sized in the page's points and scaled with the zoom): its layer is given a corner radius and clips to it, so
// the radius is in the page's own points and grows with the zoom as a sheet's corner would. A page class drawing itself
// clipped (the document's classForPage) was tried first: PDFKit makes the pages of it but never calls its
// draw(with:to:) on macOS 27, for the view or a thumbnail. The thumbnails are Proof's own pictures (Reader.swift,
// Pages), clipped as they are made. PDFKit's soft shadow is drawn square, so with rounded corners it is off
// (Reader.cornersChanged). Nothing of the file changes.
import AppKit

enum PageCorners {
    /// Settings' Pages › Rounded corners: 10 of the page's points (about 14 on screen at a window's width), or square.
    static var radius: CGFloat { (UserDefaults.standard.object(forKey: "roundedPages") as? Bool ?? true) ? 10 : 0 }

    /// Each page's view in the document now (more are made as the pages scroll: called again then) given the radius.
    static func apply(to documentView: NSView?) {
        let r = radius
        for v in documentView?.subviews ?? [] where String(describing: type(of: v)) == "PDFPageView" {
            guard let l = v.layer, l.cornerRadius != r || l.masksToBounds != (r > 0) else { continue }
            l.cornerRadius = r; l.cornerCurve = .continuous; l.masksToBounds = r > 0
        }
    }
}
