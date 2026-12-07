import "../denon.power/Model.js" as Power
import "../denon.bar/panels" as Motion
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import qs.Ui
import qs.Commons
import qs.Commons as Commons

Panel {
  id: root
  moduleName: "denon.corner"
  ipcTarget: "denon.corner"
  implicitWidth: grip.implicitWidth
  implicitHeight: grip.implicitHeight

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Qt.rgba(fg.r, fg.g, fg.b, 0.6)
  readonly property color hair: Qt.rgba(fg.r, fg.g, fg.b, 0.16)
  readonly property color accent: Commons.Color.accent
  readonly property color selectedInk: Commons.Color.popups.background
  readonly property string family: bar ? bar.fontFamily : Style.font.family

  // ---------------------------------------------------------------- state
  readonly property var sink: Pipewire.defaultAudioSink
  readonly property var source: Pipewire.defaultAudioSource
  PwObjectTracker { objects: [root.sink, root.source].filter(function(x) { return !!x }) }
  readonly property real volume: sink && sink.audio ? Math.min(1, sink.audio.volume) : 0
  readonly property bool volumeMuted: sink && sink.audio ? sink.audio.muted : false
  readonly property real mic: source && source.audio ? Math.min(1, source.audio.volume) : 0
  readonly property bool micMuted: source && source.audio ? source.audio.muted : false
  property real brightness: 0.5

  readonly property var battery: UPower.displayDevice
  readonly property real batteryLevel: {
    var p = battery ? battery.percentage : 0
    return p > 1 ? p / 100 : p
  }
  readonly property bool charging: battery ? battery.state === UPowerDeviceState.Charging || battery.state === UPowerDeviceState.FullyCharged : false
  readonly property string timeLeft: {
    var s = battery ? (charging ? battery.timeToFull : battery.timeToEmpty) : 0
    if (!s || s <= 0) return ""
    var h = Math.floor(s / 3600), m = Math.round((s % 3600) / 60)
    return (h > 0 ? h + " h " : "") + m + " m"
  }

  property bool wifiOn: true
  property bool btOn: true
  property bool nightOn: false
  property bool dndOn: false
  property bool awakeOn: false
  property var batteryInfo: ({})
  property var profiles: []
  property string profile: ""

  readonly property var powerStates: ({
    Charging: UPowerDeviceState.Charging,
    Discharging: UPowerDeviceState.Discharging,
    PendingCharge: UPowerDeviceState.PendingCharge,
    FullyCharged: UPowerDeviceState.FullyCharged
  })
  readonly property bool chargeLimit: Power.chargeThresholdActive(battery, UPower.onBattery, powerStates)
  readonly property string batteryMode: Power.modeLabel(battery, UPower.onBattery, powerStates)
  readonly property string batteryTime: batteryInfo.time || timeLeft

  onOpenedChanged: {
    if (!opened) return
    refresh()
    if (!recordStatus.running) recordStatus.running = true
  }
  Timer { interval: 4000; running: root.opened; repeat: true; onTriggered: root.refresh() }

  function refresh() {
    if (!stateRead.running) stateRead.running = true
    if (grip.hasBattery && !batteryRead.running) batteryRead.running = true
    if (!profileRead.running && !profileWrite.running) profileRead.running = true
  }

  Process {
    id: batteryRead
    command: ["omarchy-battery-status", "--shell"]
    stdout: StdioCollector {
      onStreamFinished: {
        const parsed = Power.parseKeyValue(text)
        if (Object.keys(parsed).length) root.batteryInfo = parsed
      }
    }
  }

  Process {
    id: profileRead
    command: ["omarchy-powerprofiles-list", "--active-state"]
    stdout: StdioCollector {
      onStreamFinished: {
        const parsed = Power.parseProfiles(text, 0)
        if (!parsed.profiles.length || profileWrite.running) return
        root.profiles = parsed.profiles
        root.profile = parsed.activeProfile
      }
    }
  }

  Process {
    id: profileWrite
    onExited: root.refresh()
  }

  function setProfile(value) {
    if (profileWrite.running || value === profile) return
    profileWrite.command = ["omarchy-powerprofiles-set", UPower.onBattery ? "battery" : "ac", value]
    profileWrite.running = true
  }
  function run(cmd) { Quickshell.execDetached(cmd); refreshSoon.restart() }
  Timer { id: refreshSoon; interval: 450; onTriggered: root.refresh() }
  function openFull(target) { root.close(); Quickshell.execDetached(["omarchy-shell", target, "open"]) }

  Process {
    id: stateRead
    command: ["sh", "-c",
      "echo wifi=$(nmcli radio wifi 2>/dev/null);" +
      "echo bt=$(bluetoothctl show 2>/dev/null | sed -n 's/.*Powered: //p' | head -1);" +
      "echo night=$(omarchy toggle nightlight --status 2>/dev/null | grep -o '\"enabled\":[a-z]*' | cut -d: -f2);" +
      "echo dnd=$(omarchy-shell notifications isDnd 2>/dev/null);" +
      "echo awake=$(test -e \"$HOME/.local/state/omarchy/indicators/stay-awake\" && echo on || echo off);" +
      "echo bright=$(brightnessctl -m 2>/dev/null | head -1 | cut -d, -f4 | tr -d '%')"]
    stdout: StdioCollector {
      onStreamFinished: {
        var lines = String(text).split("\n")
        for (var i = 0; i < lines.length; i++) {
          var kv = lines[i].split("="), k = kv[0], v = (kv[1] || "").trim()
          if (k === "wifi") root.wifiOn = v === "enabled"
          else if (k === "bt") root.btOn = v === "yes"
          else if (k === "night") root.nightOn = v === "true"
          else if (k === "dnd") root.dndOn = v === "on"
          else if (k === "awake") root.awakeOn = v === "on"
          else if (k === "bright" && v !== "") root.brightness = Math.max(0, Math.min(1, Number(v) / 100))
        }
      }
    }
  }

  function setBrightness(f) {
    brightness = Math.max(0.01, Math.min(1, f))
    var mon = popup.popupScreen ? popup.popupScreen.name : (Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "")
    var cmd = ["omarchy-brightness-display", "--no-osd"]
    if (mon) cmd = cmd.concat(["--monitor", mon])
    Quickshell.execDetached(cmd.concat([Math.round(brightness * 100) + "%"]))
  }
  function setVolume(f) { if (sink && sink.audio) { sink.audio.muted = false; sink.audio.volume = Math.max(0, Math.min(1, f)) } }
  function setMic(f) { if (source && source.audio) source.audio.volume = Math.max(0, Math.min(1, f)) }
  // ---------------------------------------------------------------- rail grip
  WidgetButton {
    id: grip
    anchors.fill: parent
    bar: root.bar
    readonly property bool hasBattery: root.battery && root.battery.isPresent
    text: hasBattery ? String(Math.round(root.batteryLevel * 100)) : "—"
    fontSize: Style.font.body * 1.25
    fixedHeight: Style.space(38)
    tooltipText: "Control corner · " + text + (hasBattery ? "%" : "") + (root.timeLeft ? " · " + root.timeLeft : "")
    onPressed: function(buttonCode) {
      if (!Motion.PanelMotion.commitHover(root)) root.toggle()
    }
  }

  // Snip is optional. Omarchy provides the recording controls on stock installs.
  property string activeRecorder: ""
  property bool hasSnip: false
  property double recordingSeenAt: 0
  property int recordingSeconds: 0
  readonly property string recordingTime: Math.floor(recordingSeconds / 60) + ":" +
    String(recordingSeconds % 60).padStart(2, "0")

  Process {
    id: recordStatus
    command: ["sh", "-c",
      "if command -v snip >/dev/null; then echo snip; snip --json status; fi; " +
      "if omarchy capture screenrecording --status >/dev/null; then echo omarchy; fi"]
    stdout: StdioCollector {
      onStreamFinished: {
        const lines = text.trim().split("\n")
        root.hasSnip = lines[0] === "snip"
        const stockActive = lines[lines.length - 1] === "omarchy"
        let active = stockActive ? "omarchy" : ""
        if (root.hasSnip) {
          try {
            const status = JSON.parse(lines.slice(1, stockActive ? -1 : undefined).join("\n")).result
            if (status && status.recording) active = "snip"
          } catch (error) {
            // An unavailable Snip service can leave stdout empty.
          }
        }
        const now = Date.now()
        if (active !== root.activeRecorder) root.recordingSeenAt = now
        root.activeRecorder = active
        root.recordingSeconds = active ? Math.floor((now - root.recordingSeenAt) / 1000) : 0
      }
    }
  }

  Timer {
    interval: 1000
    running: root.opened || root.activeRecorder !== ""
    repeat: true
    onTriggered: if (!recordStatus.running) recordStatus.running = true
  }

  Timer {
    id: recordAction
    property var command: []
    interval: 260
    onTriggered: Quickshell.execDetached(command)
  }

  function toggleRecording() {
    const recorder = activeRecorder || (hasSnip ? "snip" : "omarchy")
    recordAction.command = recorder === "snip"
      ? (activeRecorder ? ["snip", "record", "stop"] : ["snip", "record"])
      : (activeRecorder ? ["omarchy", "capture", "screenrecording", "--stop-recording"] : ["omarchy", "capture", "screenrecording"])
    close()
    recordAction.restart()
  }

  component Label: Text {
    color: root.fg
    font.family: root.family
    font.pixelSize: Style.space(13)
    elide: Text.ElideRight
  }

  component ControlButton: Rectangle {
    id: button
    property string label: ""
    property string glyph: ""
    property bool active: false
    property string tip: ""
    property bool hasDetails: false
    signal clicked()
    signal detailsRequested()

    implicitWidth: buttonRow.implicitWidth + Style.space(18)
    implicitHeight: Style.space(34)
    radius: Style.space(8)
    color: active ? root.accent : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, pointer.containsMouse ? 0.17 : 0.08)
    border.width: active ? 0 : 1
    border.color: root.hair

    Row {
      id: buttonRow
      anchors.centerIn: parent
      spacing: button.glyph && button.label ? Style.space(5) : 0
      Label {
        visible: button.glyph !== ""
        anchors.verticalCenter: parent.verticalCenter
        text: button.glyph
        font.family: Style.font.family
        font.pixelSize: Style.space(16)
        color: button.active ? root.selectedInk : root.fg
      }
      Label {
        visible: button.label !== ""
        anchors.verticalCenter: parent.verticalCenter
        text: button.label
        font.pixelSize: Style.space(12)
        font.weight: Font.DemiBold
        color: button.active ? root.selectedInk : root.fg
      }
    }

    MouseArea {
      id: pointer
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: button.hasDetails ? Qt.LeftButton | Qt.RightButton : Qt.LeftButton
      cursorShape: Qt.PointingHandCursor
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) button.detailsRequested()
        else button.clicked()
      }
    }

    PanelToolTip { visible: pointer.containsMouse && button.tip !== ""; text: button.tip; fontFamily: root.family }
  }

  component BatteryStat: Item {
    required property string title
    required property string value
    width: parent.width
    height: statLabel.implicitHeight
    Label {
      id: statValue
      anchors.right: parent.right
      text: parent.value
      font.pixelSize: Style.space(11)
    }
    Label {
      id: statLabel
      anchors.left: parent.left
      anchors.right: statValue.left
      anchors.rightMargin: Style.space(4)
      text: parent.title
      color: root.muted
      font.pixelSize: Style.space(11)
    }
  }

  component Level: Column {
    id: level
    required property string title
    required property string target
    property real value: 0
    property bool canMute: false
    property bool muted: false
    signal moved(real value)
    signal committed(real value)
    signal muteRequested()

    Item {
      width: parent.width
      height: Style.space(24)

      Label {
        anchors.verticalCenter: parent.verticalCenter
        text: level.title
        color: settingsMouse.containsMouse ? root.accent : root.fg
      }
      Label {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: (level.muted ? "Muted · " : "") + Math.round(slider.liveValue * 100) + "%"
        color: root.muted
      }
      MouseArea {
        id: settingsMouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: level.canMute ? Qt.LeftButton | Qt.RightButton : Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: function(mouse) {
          if (mouse.button === Qt.RightButton) level.muteRequested()
          else root.openFull(level.target)
        }
      }
      PanelToolTip {
        visible: settingsMouse.containsMouse
        text: level.canMute ? "Open audio settings · right-click to " + (level.muted ? "unmute" : "mute") : "Open display settings"
        fontFamily: root.family
      }
    }

    PanelSlider {
      id: slider
      width: parent.width
      height: Style.space(24)
      bar: root.bar
      value: level.value
      trackColor: root.hair
      fillColor: level.muted ? root.muted : root.accent
      knobColor: root.fg
      knobSize: Style.space(12)
      onMoved: function(value) { level.moved(value) }
      onReleased: function(value) { level.committed(value) }
      onRightClicked: root.openFull(level.target)
    }
  }

  Motion.PopupPanel {
    id: popup
    anchorItem: grip
    owner: root
    bar: root.bar
    open: root.opened
    padding: Style.space(14)
    focusTarget: keys
    contentWidth: fittedContentWidth(Style.space(376))
    contentHeight: fittedContentHeight(controls.implicitHeight, screenH - 2 * (frameInset + neck))

    PanelKeyCatcher {
      id: keys
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
    }

    Flickable {
      anchors.fill: parent
      contentWidth: width
      contentHeight: controls.implicitHeight
      interactive: contentHeight > height
      boundsBehavior: Flickable.StopAtBounds
      clip: true

      Column {
        id: controls
        width: popup.body.width
        spacing: Style.space(9)

        Rectangle {
          id: batteryCard
          visible: grip.hasBattery
          width: parent.width
          height: Style.space(132)
          radius: Style.space(12)
          color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.08)

          Item {
            width: batteryCard.width * root.batteryLevel
            height: batteryCard.height
            clip: true
            Rectangle {
              width: batteryCard.width
              height: parent.height
              radius: batteryCard.radius
              color: root.batteryLevel <= 0.2 && UPower.onBattery
                ? Qt.tint(root.selectedInk, Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.35))
                : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.18)
            }
          }

          Row {
            x: Style.space(16)
            y: Style.space(12)
            spacing: Style.space(9)
            Label { text: root.batteryMode; font.weight: Font.DemiBold }
            Label {
              text: !root.batteryTime || root.chargeLimit || root.batteryMode === "Fully charged" ? "" :
                (UPower.onBattery ? root.batteryTime + " left" : "Full in " + root.batteryTime)
            }
          }
          Label {
            x: Style.space(16)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Style.space(8)
            text: Math.round(root.batteryLevel * 100) + "%"
            font.pixelSize: Style.space(64)
            font.weight: Font.ExtraLight
            font.letterSpacing: -2
          }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openFull("omarchy.power")
          }
        }

        Row {
          visible: grip.hasBattery
          width: parent.width
          padding: Style.space(10)
          spacing: Style.space(20)

          Column {
            width: (parent.width - 2 * parent.padding - parent.spacing) / 2
            spacing: Style.space(3)
            BatteryStat { title: "Battery size"; value: root.batteryInfo.size || "—" }
            BatteryStat { title: "Charge cycles"; value: root.batteryInfo.cycles || "—" }
          }
          Column {
            width: (parent.width - 2 * parent.padding - parent.spacing) / 2
            spacing: Style.space(3)
            BatteryStat {
              title: root.chargeLimit ? "Charge limit" : UPower.onBattery ? "Time left" : "Time to full"
              value: (root.chargeLimit ? root.batteryInfo.threshold : root.batteryTime) || "—"
            }
            BatteryStat {
              title: root.chargeLimit ? "Battery state" : UPower.onBattery ? "Discharging" : "Charging"
              value: root.chargeLimit ? "Holding" : (root.batteryInfo.rate || "—")
            }
          }
        }

        Rectangle { visible: grip.hasBattery; width: parent.width; height: 1; color: root.hair }

        Column {
          visible: root.profiles.length > 0
          width: parent.width
          spacing: Style.space(8)
          Label { text: "Power profile"; color: root.muted }
          Motion.GlassTrack {
            width: parent.width
            foreground: root.fg
            Row {
              width: parent.width
              spacing: Style.space(2)
              Repeater {
                model: root.profiles
                Button {
                  required property string modelData
                  width: (parent.width - (root.profiles.length - 1) * parent.spacing) / root.profiles.length
                  iconText: Power.profileIcon(modelData)
                  text: modelData.charAt(0).toUpperCase() + modelData.slice(1)
                  fontSize: Style.font.bodySmall
                  fontFamily: root.family
                  foreground: root.fg
                  bordered: false
                  active: root.profile === modelData
                  onClicked: root.setProfile(modelData)
                }
              }
            }
          }
        }

        Rectangle { width: parent.width; height: 1; color: root.hair }

        Level {
          width: parent.width
          title: "Brightness"
          target: "omarchy.monitor"
          value: root.brightness
          onCommitted: function(value) { root.setBrightness(value) }
        }
        Level {
          width: parent.width
          title: "Volume"
          target: "omarchy.audio"
          value: root.volume
          muted: root.volumeMuted
          canMute: !!(root.sink && root.sink.audio)
          onMoved: function(value) { root.setVolume(value) }
          onMuteRequested: root.sink.audio.muted = !root.volumeMuted
        }
        Level {
          width: parent.width
          title: "Microphone"
          target: "omarchy.audio"
          value: root.mic
          muted: root.micMuted
          canMute: !!(root.source && root.source.audio)
          onMoved: function(value) { root.setMic(value) }
          onMuteRequested: root.source.audio.muted = !root.micMuted
        }

        Grid {
          id: quickToggles
          width: parent.width
          columns: 3
          spacing: Style.space(6)
          readonly property real buttonWidth: (width - 2 * spacing) / columns

          ControlButton {
            width: quickToggles.buttonWidth
            label: "Wi-Fi"
            glyph: "󰖩"
            active: root.wifiOn
            tip: "Right-click for networks"
            hasDetails: true
            onClicked: { root.wifiOn = !root.wifiOn; root.run(["nmcli", "radio", "wifi", root.wifiOn ? "on" : "off"]) }
            onDetailsRequested: root.openFull("omarchy.network")
          }
          ControlButton {
            width: quickToggles.buttonWidth
            label: "Bluetooth"
            glyph: "󰂯"
            active: root.btOn
            tip: "Right-click for devices"
            hasDetails: true
            onClicked: { root.btOn = !root.btOn; root.run(["bluetoothctl", "power", root.btOn ? "on" : "off"]) }
            onDetailsRequested: root.openFull("omarchy.bluetooth")
          }
          ControlButton {
            width: quickToggles.buttonWidth
            label: "Night light"
            glyph: "󰖔"
            active: root.nightOn
            tip: "Right-click for display settings"
            hasDetails: true
            onClicked: { root.nightOn = !root.nightOn; root.run(["omarchy", "toggle", "nightlight"]) }
            onDetailsRequested: root.openFull("omarchy.monitor")
          }
          ControlButton {
            width: quickToggles.buttonWidth
            label: "DND"
            glyph: "󰂛"
            active: root.dndOn
            tip: "Do not disturb · right-click for notifications"
            hasDetails: true
            onClicked: { root.dndOn = !root.dndOn; root.run(["omarchy-toggle-notification-silencing"]) }
            onDetailsRequested: root.openFull("omarchy.notifications")
          }
          ControlButton {
            width: quickToggles.buttonWidth
            label: "Awake"
            glyph: "󰅶"
            active: root.awakeOn
            tip: "Keep awake"
            onClicked: { root.awakeOn = !root.awakeOn; root.run(["omarchy", "toggle", "idle", "toggle"]) }
          }
          ControlButton {
            width: quickToggles.buttonWidth
            label: "Dropbox"
            glyph: "󰇣"
            onClicked: root.openFull("omarchy.dropbox")
          }
        }

        ControlButton {
          width: parent.width
          label: root.activeRecorder ? "Stop recording · " + root.recordingTime + "+" : "Record screen"
          glyph: root.activeRecorder ? "󰓛" : "󰑊"
          active: root.activeRecorder !== ""
          tip: root.activeRecorder ? "Time since the panel detected recording" : ""
          onClicked: root.toggleRecording()
        }
      }
    }
  }
}
