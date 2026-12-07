import QtQuick
import Quickshell.Io

// Pebble's own copy of Omarchy 4.5's ScreenMoveRemap (removed in 4.6).
//
// Hyprland before 0.57 leaves an already-mapped layer surface at its old
// global position when its monitor moves within the layout (undocking,
// rearranging displays), so the bar keeps drawing at the old offset until it
// is unmapped and remapped. Watch the screen's origin and pulse `remapping`
// when it moves; the bar folds that into its `visible` binding.
//
// Hyprland 0.57 (Omarchy 4.6) moves the surfaces itself, and a remap there
// only makes the bar blink, so this stays idle when Hyprland is 0.57 or newer.
Item {
  id: root

  required property var window
  readonly property var screen: window ? window.screen : null

  // Fold into the window's binding: visible: <shown> && !guard.remapping
  property bool remapping: false
  // Until `hyprctl version` answers, assume an older Hyprland that needs it.
  property bool needed: true

  visible: false

  Process {
    running: true
    command: ["hyprctl", "version", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var parts = String(JSON.parse(text).version || "").split(".")
          var major = parseInt(parts[0], 10), minor = parseInt(parts[1], 10)
          if (!isNaN(major) && !isNaN(minor))
            root.needed = major === 0 && minor < 57
        } catch (e) {}
      }
    }
  }

  // A layout reshuffle can move the monitor more than once before it lands.
  // Let the positions settle before the single remap pulse.
  Timer {
    id: settleTimer
    interval: 200
    onTriggered: root.remapping = true
  }

  // Hold the surface unmapped for a beat so the compositor processes the
  // unmap before the remap instead of coalescing them into a no-op.
  Timer {
    interval: 50
    running: root.remapping
    onTriggered: root.remapping = false
  }

  Connections {
    target: root.screen
    function onXChanged() { if (root.needed) settleTimer.restart() }
    function onYChanged() { if (root.needed) settleTimer.restart() }
  }
}
