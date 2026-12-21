import SwiftUI

/// The flat icons in the sidebar, toolbar and issue types: solid shapes in one colour with softly rounded corners and a thin darker edge.
struct SidebarIcon: View {
    enum Glyph {
        case board, sprint, backlog, bolt, funnel, star, person, people, sidebar, reload
        // Issue types
        case bug, bookmark, check, subtask, magnifier, dot
    }

    let glyph: Glyph
    /// A fixed size in points. Without one, the icon follows the app's text size.
    var size: CGFloat?
    /// Replaces the standard blue; the edge is a darker shade of it.
    var color: Color?

    var body: some View {
        Canvas { context, size in
            let scale = size.width / 16
            let fill = color ?? Theme.sidebarIcon
            let edge = color?.mix(with: .black, by: 0.2) ?? Theme.sidebarIconEdge
            let path = glyph.path.applying(CGAffineTransform(scaleX: scale, y: scale))
            // Round-joined strokes grow the shape by the rounding, then 0.5 units of edge.
            func outline(_ width: CGFloat) -> StrokeStyle {
                StrokeStyle(lineWidth: width * scale, lineCap: .round, lineJoin: .round)
            }
            context.stroke(path, with: .color(edge), style: outline(glyph.rounding * 2 + 1))
            context.stroke(path, with: .color(fill), style: outline(glyph.rounding * 2))
            context.fill(path, with: .color(fill))
            if let mark = glyph.mark {
                context.stroke(mark.applying(CGAffineTransform(scaleX: scale, y: scale)), with: .color(.white), style: outline(1.8))
            }
        }
        .frame(width: size ?? UIScale.pt(15), height: size ?? UIScale.pt(15))
        .accessibilityHidden(true)
    }
}

private extension SidebarIcon.Glyph {
    /// Corner radius in grid units. Shapes with thin lines take less.
    var rounding: CGFloat { self == .reload || self == .bug ? 0.5 : 1 }

    /// A line drawn in white over the shape.
    var mark: Path? {
        guard self == .check else { return nil }
        return Path { $0.addLines([CGPoint(x: 4.6, y: 8.4), CGPoint(x: 7, y: 10.8), CGPoint(x: 11.4, y: 5.4)]) }
    }

    /// The shape on a 16 × 16 grid, inset by the rounding plus 0.5 to leave room for the outline.
    var path: Path {
        switch self {
        case .board:
            Path { p in
                p.addRect(CGRect(x: 1.5, y: 1.5, width: 1.4, height: 13))
                p.addRect(CGRect(x: 7.3, y: 1.5, width: 1.4, height: 7))
                p.addRect(CGRect(x: 13.1, y: 1.5, width: 1.4, height: 10))
            }
        case .sprint:
            Path { p in
                p.addLines([CGPoint(x: 1.5, y: 3), CGPoint(x: 6, y: 8), CGPoint(x: 1.5, y: 13)])
                p.closeSubpath()
                p.addLines([CGPoint(x: 9.5, y: 3), CGPoint(x: 14, y: 8), CGPoint(x: 9.5, y: 13)])
                p.closeSubpath()
            }
        case .backlog:
            Path { p in
                p.addRect(CGRect(x: 1.5, y: 1.5, width: 13, height: 1.4))
                p.addRect(CGRect(x: 1.5, y: 7.3, width: 13, height: 1.4))
                p.addRect(CGRect(x: 1.5, y: 13.1, width: 7, height: 1.4))
            }
        case .bolt:
            Path { p in
                p.addLines([CGPoint(x: 9.5, y: 1.5), CGPoint(x: 3, y: 9), CGPoint(x: 7.2, y: 9),
                            CGPoint(x: 6.5, y: 14.5), CGPoint(x: 13, y: 7), CGPoint(x: 8.8, y: 7)])
                p.closeSubpath()
            }
        case .funnel:
            Path { p in
                p.addLines([CGPoint(x: 1.5, y: 2.5), CGPoint(x: 14.5, y: 2.5), CGPoint(x: 9.5, y: 8.5),
                            CGPoint(x: 9.5, y: 12.5), CGPoint(x: 6.5, y: 14.5), CGPoint(x: 6.5, y: 8.5)])
                p.closeSubpath()
            }
        case .star:
            Path { p in
                p.addLines((0..<10).map { i in
                    let radius = i.isMultiple(of: 2) ? 6.8 : 3.1
                    let angle = Double(i) * .pi / 5 - .pi / 2
                    return CGPoint(x: 8 + radius * cos(angle), y: 8.6 + radius * sin(angle))
                })
                p.closeSubpath()
            }
        case .person:
            Path { p in
                p.addEllipse(in: CGRect(x: 5.9, y: 2.2, width: 4.2, height: 4.2))
                p.addShoulders(from: 2.5, to: 13.5, top: 11)
            }
        case .people:
            Path { p in
                p.addEllipse(in: CGRect(x: 2.4, y: 3.8, width: 2.7, height: 2.7))
                p.addEllipse(in: CGRect(x: 10.9, y: 3.8, width: 2.7, height: 2.7))
                p.addShoulders(from: 1.5, to: 6, top: 11)
                p.addShoulders(from: 10, to: 14.5, top: 11)
            }
        case .sidebar:
            Path { p in
                p.addRect(CGRect(x: 1.5, y: 3, width: 2.5, height: 10))
                p.addRect(CGRect(x: 8, y: 3, width: 6.5, height: 10))
            }
        case .reload:
            Path { p in
                let ring = Path { $0.addArc(center: CGPoint(x: 8, y: 9), radius: 5.6, startAngle: .degrees(10),
                                            endAngle: .degrees(280), clockwise: false) }
                p.addPath(ring.strokedPath(StrokeStyle(lineWidth: 0.8)))
                p.addLines([CGPoint(x: 8.8, y: 1), CGPoint(x: 12.6, y: 3.5), CGPoint(x: 8.8, y: 6)])
                p.closeSubpath()
            }
        case .bug:
            Path { p in
                p.addEllipse(in: CGRect(x: 4.8, y: 4.5, width: 6.4, height: 9.5))
                p.addEllipse(in: CGRect(x: 6, y: 1.8, width: 4, height: 4))
                for (inner, outer) in [(7.5, 5.0), (9.5, 9.5), (11.5, 14.0)] {
                    p.addThinLine([CGPoint(x: 1.5, y: outer), CGPoint(x: 5.5, y: inner)])
                    p.addThinLine([CGPoint(x: 14.5, y: outer), CGPoint(x: 10.5, y: inner)])
                }
            }
        case .bookmark:
            Path { p in
                p.addLines([CGPoint(x: 3.5, y: 1.5), CGPoint(x: 12.5, y: 1.5), CGPoint(x: 12.5, y: 14.5),
                            CGPoint(x: 8, y: 10.8), CGPoint(x: 3.5, y: 14.5)])
                p.closeSubpath()
            }
        case .check:
            Path(CGRect(x: 2, y: 2, width: 12, height: 12))
        case .subtask:
            Path { p in
                p.addRect(CGRect(x: 1.5, y: 1.5, width: 5, height: 5))
                p.addRect(CGRect(x: 9.5, y: 9.5, width: 5, height: 5))
                p.addThinLine([CGPoint(x: 4, y: 6), CGPoint(x: 4, y: 12), CGPoint(x: 10, y: 12)])
            }
        case .magnifier:
            Path { p in
                let lens = Path(ellipseIn: CGRect(x: 2, y: 2, width: 8.5, height: 8.5))
                p.addPath(lens.strokedPath(StrokeStyle(lineWidth: 0.4)))
                p.addThinLine([CGPoint(x: 9.8, y: 9.8), CGPoint(x: 14, y: 14)])
            }
        case .dot:
            Path(ellipseIn: CGRect(x: 4, y: 4, width: 8, height: 8))
        }
    }
}

private extension Path {
    /// An open line; the icon's rounding gives it its thickness.
    mutating func addThinLine(_ points: [CGPoint]) {
        addPath(Path { $0.addLines(points) }.strokedPath(StrokeStyle(lineWidth: 0.4)))
    }

    /// A half-ellipse standing on the grid's bottom edge.
    mutating func addShoulders(from left: CGFloat, to right: CGFloat, top: CGFloat) {
        let bottom: CGFloat = 14.5, middle = (left + right) / 2
        move(to: CGPoint(x: left, y: bottom))
        addQuadCurve(to: CGPoint(x: middle, y: top), control: CGPoint(x: left, y: top))
        addQuadCurve(to: CGPoint(x: right, y: bottom), control: CGPoint(x: right, y: top))
        closeSubpath()
    }
}

/// Icon and title with the same spacing in every row, whatever the icon's shape.
struct SidebarLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: UIScale.pt(9)) {
            configuration.icon
            configuration.title
        }
    }
}

/// A sidebar row with a small switch at its trailing edge. Clicking anywhere on the row flips it.
struct SidebarSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack {
                configuration.label.lineLimit(1)
                Spacer(minLength: 4)
                Toggle(isOn: configuration.$isOn) { EmptyView() }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
                    .tint(Theme.sidebarIcon)
                    .allowsHitTesting(false) // the row's button handles the click
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}
