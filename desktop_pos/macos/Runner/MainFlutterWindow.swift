import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    if let visibleFrame = (self.screen ?? NSScreen.main)?.visibleFrame {
      let width = min(1440, visibleFrame.width)
      let height = min(1040, visibleFrame.height)
      self.setFrame(
        NSRect(
          x: visibleFrame.midX - width / 2,
          y: visibleFrame.midY - height / 2,
          width: width,
          height: height
        ),
        display: true
      )
    } else {
      self.setFrame(windowFrame, display: true)
    }

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
