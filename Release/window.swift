// Draws what is behind the icons in the window of the disk image.
// swift Release/window.swift <folder> <width> <height> <Petunia x> <Applications x> <icons y>
import SwiftUI

let given = CommandLine.arguments, n = given.dropFirst(2).compactMap(Double.init)
guard given.count == 7, n.count == 5 else { print("window.swift <folder> <width> <height> <Petunia x> <Applications x> <icons y>"); exit(64) }
let size = CGSize(width: n[0], height: n[1]), petunia = CGPoint(x: n[2], y: n[4]), applications = CGPoint(x: n[3], y: n[4])
let gold = Color(red: 0.97, green: 0.79, blue: 0.47), cream = Color(red: 0.98, green: 0.95, blue: 0.89)
let flower = NSImage(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Resources/Petunia.icon/Assets/record-dark.svg"))!

/// A line of dots that grows from Petunia to Applications.
struct Way: View {
    var body: some View {
        Canvas { c, _ in
            let from = CGPoint(x: petunia.x + 80, y: petunia.y - 12), to = CGPoint(x: applications.x - 78, y: applications.y - 12), bend = CGPoint(x: (from.x + to.x) / 2, y: from.y - 40)
            func at(_ t: Double) -> CGPoint {
                let u = 1 - t
                return CGPoint(x: u * u * from.x + 2 * u * t * bend.x + t * t * to.x, y: u * u * from.y + 2 * u * t * bend.y + t * t * to.y)
            }
            for i in 0..<14 {
                let t = Double(i) / 14 * 0.93, r = 2.2 + 1.6 * t, p = at(t)
                c.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(gold.opacity(0.45 + 0.55 * t)))
            }
            let before = at(0.97), angle = atan2(to.y - before.y, to.x - before.x)
            var head = Path()
            head.move(to: CGPoint(x: to.x - 15 * cos(angle - 0.62), y: to.y - 15 * sin(angle - 0.62)))
            head.addLine(to: to)
            head.addLine(to: CGPoint(x: to.x - 15 * cos(angle + 0.62), y: to.y - 15 * sin(angle + 0.62)))
            c.stroke(head, with: .color(gold), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
        }
    }
}

struct Window: View {
    private func at(_ p: CGPoint) -> UnitPoint { UnitPoint(x: p.x / size.width, y: p.y / size.height) }
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.13, green: 0.125, blue: 0.15), Color(red: 0.03, green: 0.027, blue: 0.04)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Color(red: 0.93, green: 0.62, blue: 0.24).opacity(0.36), Color(red: 0.80, green: 0.42, blue: 0.22).opacity(0.12), .clear], center: at(petunia), startRadius: 0, endRadius: 230)
            RadialGradient(colors: [Color(red: 0.62, green: 0.34, blue: 0.80).opacity(0.36), Color(red: 0.42, green: 0.24, blue: 0.72).opacity(0.12), .clear], center: at(applications), startRadius: 0, endRadius: 250)
            Image(nsImage: flower).resizable().scaledToFit().frame(width: 460).opacity(0.16).rotationEffect(.degrees(14)).position(x: size.width - 20, y: size.height + 4)
            // The grooves of a record, around the app.
            ForEach(0..<9) { i in Circle().stroke(cream.opacity(0.13 - Double(i) * 0.014), lineWidth: 1).frame(width: 176 + Double(i) * 30).position(petunia) }
            VStack(spacing: 7) {
                Text("Petunia").font(.system(size: 40, weight: .bold)).fontWidth(.expanded).foregroundStyle(cream)
                Text("Drag it into Applications, and the music can start.").font(.system(size: 14)).foregroundStyle(.white.opacity(0.72))
            }
            .position(x: size.width / 2, y: 66)
            Way()
            // Finder writes the names in black, in dark mode too.
            Capsule().fill(cream).frame(width: 78, height: 24).position(x: petunia.x, y: petunia.y + 83)
            Capsule().fill(cream).frame(width: 106, height: 24).position(x: applications.x, y: petunia.y + 83)
        }
        .frame(width: size.width, height: size.height).clipped().environment(\.colorScheme, .dark)
    }
}

MainActor.assumeIsolated {
    for (scale, name) in [(1.0, "window.png"), (2.0, "window@2x.png")] {
        let r = ImageRenderer(content: Window()); r.scale = scale
        guard let image = r.cgImage, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { print("window.swift: nothing was drawn"); exit(1) }
        try! png.write(to: URL(filePath: given[1]).appending(path: name))
    }
}
