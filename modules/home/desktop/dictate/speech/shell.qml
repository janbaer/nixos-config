import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
  id: win

  // In pixels of the image. mouth: x, y, half width, reach of the jaw.
  // eyes: x of both, y, half width.
  readonly property var faces: ({
    female: { image: "figure.png", mouth: Qt.vector4d(131.6, 170.9, 15.6, 25), eyes: Qt.vector4d(106.6, 157.6, 131.5, 12.6) },
    male: { image: "figure-male.png", mouth: Qt.vector4d(132.3, 168.8, 15, 24), eyes: Qt.vector4d(111.5, 153.7, 130.4, 10.4) }
  })
  property string gender: "female"
  property string voice
  readonly property var face: faces[gender]

  property var levels: silence()
  property bool talk: false
  property real t: 0
  property real open: 0
  property real spread: 0
  property real amp: 0
  property real peak: 0.12
  property real lid: 0
  property real blinkLid: 1
  property real brow: 0
  property real form: 0
  property real yaw: 0
  property real pitch: 0
  property real roll: 0
  property vector2d gaze: Qt.vector2d(0, 0)
  property var next: ({ blink: 2, since: 9, look: 1, x: 0, y: 0 })

  function silence() { return new Array(16).fill(0) }
  function ease(v, to, k, dt) { return v + (to - v) * (1 - Math.exp(-k * dt)) }
  function avg(b, from, to) {
    let sum = 0
    for (let i = from; i < to; i++) sum += b[i]
    return sum / (to - from)
  }

  function step(dt) {
    t += dt
    const b = levels
    const loud = Math.max.apply(null, b), f1 = avg(b, 3, 10), front = avg(b, 11, 13), back = avg(b, 7, 10), hiss = avg(b, 14, 16)
    peak = Math.max(0.12, peak * (1 - 0.08 * dt), f1)
    let o = Math.pow(Math.min(1, Math.max(0, (f1 / peak - 0.1) / 0.7)), 0.6)
    let s = Math.max(-1, Math.min(1, (front - back) * 2.2 + 0.1)) * Math.min(1, loud * 3)
    if (hiss > f1 * 1.15 && hiss > 0.12) { o = Math.min(o, 0.16); s = 0.7 }
    open = ease(open, o, o > open ? 18 : 12, dt)
    spread = ease(spread, s, 16, dt)
    amp = ease(amp, loud, loud > amp ? 25 : 5, dt)
    form = ease(form, 1, 2.2, dt)

    const n = next
    n.since += dt; n.blink -= dt; n.look -= dt
    if (n.blink < 0) { n.blink = 1.8 + Math.random() * 3.5; n.since = 0 }
    blinkLid = n.since < 0.22 ? Math.min(1, Math.abs(n.since - 0.09) / 0.13) : 1
    if (n.look < 0) {
      n.look = 0.7 + Math.random() * 2.2
      const away = Math.random() < 0.3
      n.x = (Math.random() - 0.5) * (away ? 4.5 : 1)
      n.y = (Math.random() - 0.5) * (away ? 1.8 : 0.5)
    }
    gaze = Qt.vector2d(ease(gaze.x, n.x, 30, dt), ease(gaze.y, n.y, 30, dt))
    lid = ease(lid, talk ? 0.86 : 0, 7, dt)
    brow = ease(brow, talk ? Math.max(0, amp - 0.55) * 1.6 : 0, 6, dt)
    const m = talk ? 1 : 0.45
    yaw = ease(yaw, m * (3.6 * Math.sin(t * 0.57) + 2 * Math.sin(t * 1.31 + 1)) + n.x * 0.4, 4, dt)
    pitch = ease(pitch, m * 1.6 * Math.sin(t * 0.83) + (talk ? amp * 2.2 : 2), 5, dt)
    roll = ease(roll, m * (0.028 * Math.sin(t * 0.49 + 2) + 0.014 * Math.sin(t * 1.13)), 4, dt)
  }

  screen: Quickshell.screens.find(s => s.name === Quickshell.env("SPEECH_OUTPUT")) ?? Quickshell.screens[0]
  anchors.bottom: true
  margins.bottom: 80
  implicitWidth: 420
  implicitHeight: 560
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  mask: Region {}
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.namespace: "speech-portrait"

  FrameAnimation {
    running: true
    onTriggered: win.step(Math.min(0.05, frameTime))
  }

  Process {
    // Ends with the speech.
    running: true
    command: [Quickshell.env("SPEECH_LEVELS"), Quickshell.env("SPEECH_PID")]
    onExited: Qt.quit()
    stdout: SplitParser {
      onRead: line => {
        const heard = line.split(";").slice(0, 16).map(v => Number(v) / 100)
        // The last line can be cut off, because cava is killed.
        if (heard.length < 16 || heard.some(isNaN)) return
        win.levels = heard
        if (Math.max.apply(null, heard) > 0) win.talk = true
      }
    }
  }

  FileView {
    id: voiceFile
    path: Quickshell.env("XDG_RUNTIME_DIR") + "/claude-speak.voice"
    printErrors: false
    // Without a valid line the last voice stays, because the file disappears
    // shortly before the window.
    onLoaded: {
      const found = /^(female|male) (\S+)/.exec(text())
      if (found) { win.gender = found[1]; win.voice = found[2] }
    }
  }
  Timer { interval: 200; repeat: true; running: true; onTriggered: voiceFile.reload() }

  Rectangle {
    anchors.fill: parent
    radius: 28
    color: "#b815161f"
    border.color: "#40ffffff"

    Repeater {
      model: [["left", 1], ["left", 2], ["left", 3], ["right", 1], ["right", 2], ["right", 3]]
      Image {
        required property var modelData
        readonly property string side: modelData[0]
        readonly property int n: modelData[1]
        readonly property real inset: [52, 28, 4][n - 1]
        source: "arc-" + side + "-" + n + ".png"
        height: [82, 95, 112][n - 1] * 1.25
        width: height * implicitWidth / Math.max(1, implicitHeight)
        x: side === "left" ? inset : 420 - inset - width
        y: 225 - height / 2
        smooth: true; mipmap: true
        opacity: 0.1 + 0.9 * Math.max(0, Math.min(1, win.amp * 3.4 - n + 1)) * (0.75 + 0.25 * Math.sin(win.t * 9 - n * 1.4))
      }
    }

    Image { id: portrait; source: win.face.image; visible: false }

    ShaderEffect {
      x: 62; y: 52; width: 296; height: 398
      property var tex: portrait
      property real t: win.t
      property real open: win.open
      property real spread: win.spread
      property real lid: win.lid * win.blinkLid
      property real amp: win.amp
      property real breath: Math.sin(win.t * 1.5)
      property real form: win.form
      property real brow: win.brow
      property vector2d gaze: win.gaze
      property vector3d head: Qt.vector3d(win.yaw, win.pitch, win.roll)
      property vector4d mouthPos: win.face.mouth
      property vector4d eyePos: win.face.eyes
      fragmentShader: "portrait.frag.qsb"
    }

    Image {
      source: "halo.png"
      width: 164; height: 55
      x: 128 + win.yaw * 0.8 + win.roll * 190
      y: 12 + 3 * Math.sin(win.t * 2) + win.pitch
      smooth: true; mipmap: true
      rotation: win.roll * 57 + 1.5 * Math.sin(win.t * 0.9)
      opacity: 0.75 + 0.25 * win.amp
      transform: Scale { origin.y: 27; yScale: 1 + 0.12 * Math.sin(win.t * 0.7) }
    }

    Repeater {
      model: 60
      Rectangle {
        readonly property real angle: Math.random() * 6.28
        readonly property real offset: Math.random()
        readonly property real speed: 0.2 + Math.random() * 0.6
        readonly property real depth: Math.random()
        readonly property real now: win.t
        property bool leftSide
        width: 1 + 2 * depth; height: width; radius: width / 2
        color: leftSide ? "#5fe3f5" : "#b98bff"
        opacity: 0
        // One handler, because a binding each would be most of the CPU load.
        onNowChanged: {
          const way = (offset + now * speed * 0.25) % 1, turn = angle + now * 0.12 * speed, radius = 75 + way * 135
          x = 210 + Math.cos(turn) * radius * 0.92
          y = 220 + Math.sin(turn) * radius
          leftSide = x < 210
          opacity = Math.sin(way * Math.PI) * (0.25 + 0.6 * depth)
        }
      }
    }

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      y: 467
      text: !win.talk ? "Ich bereite die Antwort vor …" : win.voice ? win.voice + " spricht …" : "Ich spreche …"
      color: "#e7e9f5"; font.pixelSize: 18
    }

    Row {
      anchors.horizontalCenter: parent.horizontalCenter
      y: 500; height: 46; spacing: 4
      Repeater {
        model: 31
        Rectangle {
          required property int index
          readonly property int k: Math.abs(index - 15)
          readonly property real level: win.talk ? win.levels[k] : 0.12 + 0.1 * Math.sin(win.t * 5 - k * 0.5)
          anchors.verticalCenter: parent.verticalCenter
          width: 4; radius: 2; height: 4 + 42 * level
          color: Qt.rgba((34 + 134 * index / 30) / 255, (211 - 126 * index / 30) / 255, (238 + 9 * index / 30) / 255, 1)
        }
      }
    }
  }
}
