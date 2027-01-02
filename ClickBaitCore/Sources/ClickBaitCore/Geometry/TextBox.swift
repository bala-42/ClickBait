/// Text found in an image by on-device text recognition, with its center in the image's pixels.
public struct TextBox: Equatable, Sendable {
    public var text: String
    public var center: Point

    public init(text: String, center: Point) {
        self.text = text
        self.center = center
    }
}
