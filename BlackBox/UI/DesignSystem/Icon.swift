/// The BlackBox icon set, mapped to SF Symbols.
///
/// The design system draws its own 24px line icons (2px stroke, round caps, no fills except Play).
/// These are the closest outline SF Symbols; keeping them in one place means the custom set
/// can replace them later without touching call sites.
enum Icon: String {
    // Tab bar
    case home = "house"
    case history = "clock"
    case clips = "film"
    case settings = "slider.horizontal.3"

    // Recording
    case mic = "mic"
    case micOff = "mic.slash"
    case pause = "pause.fill"
    case resume = "record.circle"
    case cameraSwitch = "arrow.triangle.2.circlepath.camera"
    case route = "point.topleft.down.to.point.bottomright.curvepath"
    case gps = "location"
    case gpsOff = "location.slash"
    case thermometer = "thermometer.medium"
    case storage = "internaldrive"
    case camera = "video"
    case cameraOff = "video.slash"

    // Trips
    case destination = "flag"
    case addStop = "mappin.and.ellipse"
    case autoStart = "bolt"

    // Editing and sharing
    case scissors = "scissors"
    case merge = "arrow.triangle.merge"
    case share = "square.and.arrow.up"
    case folder = "folder"
    case trash = "trash"
    case play = "play.fill"
    case skipBack = "gobackward.10"
    case skipForward = "goforward.10"
    case fullscreen = "arrow.up.left.and.arrow.down.right"

    // Navigation and feedback
    case back = "chevron.left"
    case chevronRight = "chevron.right"
    case close = "xmark"
    case check = "checkmark"
    case info = "info.circle"
    case dragHandle = "line.3.horizontal"
    case warning = "exclamationmark.triangle"
    case alert = "exclamationmark.circle"
    /// Stacked layers: the "3 views" chip on a both-cameras drive.
    case views = "square.3.layers.3d"
    case calendar = "calendar"
    case bookmark = "bookmark"
    /// Two overlapping frames: "tap the small view to swap".
    case swapViews = "rectangle.on.rectangle"

    /// A marked moment uses the design's flag, the same glyph as the destination.
    static let moment = Icon.destination

    var systemName: String { rawValue }
}
