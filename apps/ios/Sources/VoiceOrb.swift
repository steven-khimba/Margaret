import SwiftUI

/// A procedural sphere of flowing filaments. Motion indicates call state, not audio volume.
struct VoiceOrb: View {
  let phase: VoiceSession.Phase
  let muted: Bool
  var visible = true
  var reduceMotion = false
  @Environment(\.scenePhase) private var scenePhase
  @State private var origin = Date()

  private var moving: Bool {
    visible && scenePhase == .active && !reduceMotion && !muted
      && (phase == .connecting || phase == .connected)
  }
  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving)) { timeline in
      Canvas { context, size in
        let elapsed = reduceMotion ? 0 : timeline.date.timeIntervalSince(origin)
        let field = OrbField(time: elapsed, size: size)
        let connected = phase == .connected && !muted
        let colour = connected ? MargaretTheme.accent : MargaretTheme.ink
        let quiet = phase == .ended || phase == .failed || phase == .ending || muted
        context.opacity = quiet ? 0.55 : 1
        let body = CGRect(
          x: size.width * 0.15, y: size.height * 0.15,
          width: size.width * 0.7, height: size.height * 0.7)
        context.fill(Path(ellipseIn: body), with: .color(colour.opacity(0.12)))
        field.draw(in: &context, colour: colour)
      }
    }
    .aspectRatio(1, contentMode: .fit)
    .accessibilityHidden(true)
  }
}

private struct OrbField {
  let time: Double
  let size: CGSize
  private let rows = 140
  private let steps = 112

  private struct Vertex {
    let point: CGPoint
    let depth: Double
  }

  func draw(in context: inout GraphicsContext, colour: Color) {
    // Back filaments first; brighter foreground strands give the orb its volume.
    for front in [false, true] {
      for row in 0..<rows {
        let latitude = -.pi / 2 + .pi * (Double(row) + 0.5) / Double(rows)
        var paths = [Path(), Path(), Path()]
        var previous: Vertex?
        for step in 0...steps {
          let longitude = 2 * .pi * Double(step) / Double(steps)
          let vertex = project(latitude: latitude, longitude: longitude)
          if let previous, (vertex.depth >= 0) == front {
            let band = min(2, max(0, Int(abs(vertex.depth) * 3)))
            paths[band].move(to: previous.point)
            paths[band].addLine(to: vertex.point)
          }
          previous = vertex
        }
        for band in 0..<3 {
          let depth = Double(band) / 2
          let opacity = front ? 0.4 + depth * 0.5 : 0.1 + depth * 0.1
          context.stroke(
            paths[band], with: .color(colour.opacity(opacity)),
            style: StrokeStyle(lineWidth: front ? 1.55 + depth * 0.7 : 0.7, lineCap: .round))
        }
      }
    }
    drawPearls(in: &context)
  }

  private func project(latitude: Double, longitude: Double) -> Vertex {
    let belt = cos(latitude)
    let drift = longitude + time * 0.13
    let ripple = 1 + 0.045 * sin(drift * 3 + latitude * 5 + time * 0.5)
    let positionX = belt * cos(drift) * ripple
    let positionY = sin(latitude) + 0.09 * sin(drift * 2 + latitude * 4 - time * 0.45) * belt * belt
    let positionZ = belt * sin(drift) * ripple
    let tilt = 0.36 + 0.08 * sin(time * 0.2)
    let turnedX = positionX * cos(tilt) - positionY * sin(tilt)
    let turnedY = positionX * sin(tilt) + positionY * cos(tilt)
    let breathing = 1 + 0.018 * sin(time * 1.1)
    let radius = min(size.width, size.height) * 0.43 * breathing
    let perspective = 0.9 + positionZ * 0.1
    return Vertex(
      point: CGPoint(
        x: size.width / 2 + turnedX * radius * perspective,
        y: size.height / 2 + turnedY * radius * perspective),
      depth: positionZ)
  }

  private func drawPearls(in context: inout GraphicsContext) {
    for index in 0..<340 {
      let fraction = (Double(index) + 0.5) / 340
      let latitude = asin(2 * fraction - 1)
      let longitude = Double(index) * 2.3999632297
      let vertex = project(latitude: latitude, longitude: longitude)
      guard vertex.depth > 0 else { continue }
      let radius = 0.35 + vertex.depth * 0.45
      let dot = CGRect(
        x: vertex.point.x - radius, y: vertex.point.y - radius,
        width: radius * 2, height: radius * 2)
      context.fill(
        Path(ellipseIn: dot), with: .color(MargaretTheme.ink.opacity(vertex.depth * 0.32)))
    }
  }
}
