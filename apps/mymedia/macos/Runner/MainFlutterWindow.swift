import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  /// Below this width the app switches to its phone layout.
  private static let desktopMinWidth: CGFloat = 900
  /// A short window squeezes the desktop layout into a squat strip.
  private static let desktopMinHeight: CGFloat = 700
  private static let desktopInitialSize = NSSize(width: 1200, height: 800)

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    // The UI switches to its phone layout below 900pt wide, so the 800pt
    // default from the xib would make the app open in the mobile layout.
    // Start at a desktop size instead, clamped to the screen's visible area.
    let minContentSize = NSSize(
      width: Self.desktopMinWidth,
      height: Self.desktopMinHeight
    )
    contentMinSize = minContentSize
    minSize = minContentSize
    var initialSize = Self.desktopInitialSize
    if let visibleFrame = (screen ?? NSScreen.main)?.visibleFrame {
      initialSize.width = min(initialSize.width, visibleFrame.width)
      initialSize.height = min(initialSize.height, visibleFrame.height)
    }
    setContentSize(initialSize)
    center()

    // AppKit state restoration would reopen whatever frame the last run left
    // behind, including squat or pre-breakpoint sizes. Always start from the
    // designed desktop frame instead.
    isRestorable = false

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()

    // Merge the title bar into the content, as FlClash does.
    title = "MyMedia"
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    styleMask.insert(.fullSizeContentView)
    isMovableByWindowBackground = true
    backgroundColor = .clear
  }
}
