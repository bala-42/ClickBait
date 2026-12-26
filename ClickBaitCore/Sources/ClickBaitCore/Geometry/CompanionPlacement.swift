import Foundation

/// Where the companion rests by the cursor (AppKit points, y up): its triangle `offset` right
/// of and below the hotspot, as Clicky's (MIT). It goes off a screen's edge as the cursor's arrow
/// does (user's ask, 2026-12-26); with `bounds`, for a pill's words, it stops there instead of moving
/// to the other side of the cursor (user's rule, 2026-10-23). Pure.
public enum CompanionPlacement {
    /// The companion's top-left for `mouse`. `offset`: the triangle's centre from the hotspot;
    /// `inContent`: the triangle's centre from the companion's top-left.
    public static func topLeft(mouse: Point, content: (width: Double, height: Double), bounds: Rect?,
                               offset: (width: Double, height: Double), inContent: Double) -> Point {
        var x = mouse.x + offset.width - inContent
        var y = mouse.y - offset.height + inContent
        if let bounds {
            x = max(bounds.minX, min(x, bounds.maxX - content.width))
            y = min(bounds.maxY, max(y, bounds.minY + content.height))
        }
        return Point(x: x, y: y)
    }
}
