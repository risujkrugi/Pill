import SwiftUI

struct PositionMap: View {
  @ObservedObject var p: Player
  let inMenuBar: Bool
  let menuStyle: String
  let selected: Int
  let margin: Int
  let selectMenuBar: () -> Void
  let selectGrid: (Int) -> Void

  @State private var hover: Int?
  @State private var barHover = false
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Namespace private var marker

  private var previewTrack: Entry? {
    p.current ?? p.lastPlayedTrack
  }

  private var previewTitle: String {
    if p.current != nil && !p.credit.title.isEmpty {
      return p.credit.title
    }
    if let last = p.lastPlayedTrack, !last.title.isEmpty {
      return last.title
    }
    return PillBrand.name
  }

  private func positionName(_ index: Int) -> String {
    let x = ["Слева", "Левее центра", "По центру", "Правее центра", "Справа"][index % 5]
    let y = ["сверху", "выше центра", "", "ниже центра", "снизу"][index / 5]
    return y.isEmpty ? x : x + " " + y
  }

  @ViewBuilder
  private func previewPill(dockedInBar: Bool) -> some View {
    let isNotchShape = dockedInBar && menuStyle == "notch"
    let shape = UnevenRoundedRectangle(
      topLeadingRadius: isNotchShape ? 0 : 8,
      bottomLeadingRadius: isNotchShape ? 7 : 8,
      bottomTrailingRadius: isNotchShape ? 7 : 8,
      topTrailingRadius: isNotchShape ? 0 : 8,
      style: .continuous
    )
    let darkSurface = isNotchShape

    HStack(spacing: 5) {
      Cover(
        item: previewTrack,
        artworkImage: p.current != nil ? p.artworkImage : nil,
        size: dockedInBar ? 13 : 15,
        cornerRadius: dockedInBar ? 3.5 : 4.5
      )

      SingleLineClip(fade: 8) {
        Text(previewTitle)
          .font(.system(size: dockedInBar ? 9.5 : 10, weight: .semibold, design: .rounded))
          .foregroundStyle(darkSurface ? .white.opacity(0.95) : Color(white: 0.11))
      }
      .frame(maxWidth: 74, alignment: .leading)
    }
    .padding(.leading, 4)
    .padding(.trailing, 7)
    .frame(height: dockedInBar ? (isNotchShape ? 21 : 18) : 22)
    .background(
      darkSurface ? Color(white: 0.08) : Color.white.opacity(0.94),
      in: shape
    )
    .shadow(color: .black.opacity(darkSurface ? 0.25 : 0.30), radius: 5, y: 2)
    .matchedGeometryEffect(id: "pillPreview", in: marker)
  }

  private var macMenuBar: some View {
    ZStack {
      HStack(spacing: 6) {
        Image(systemName: "apple.logo")
          .font(.system(size: 9, weight: .semibold))
          .foregroundStyle(.white.opacity(0.48))
        Capsule().fill(.white.opacity(0.22)).frame(width: 20, height: 3.5)
        Capsule().fill(.white.opacity(0.14)).frame(width: 14, height: 3.5)
        Capsule().fill(.white.opacity(0.14)).frame(width: 16, height: 3.5)
        Spacer()
        Image(systemName: "wifi")
          .font(.system(size: 8, weight: .semibold))
          .foregroundStyle(.white.opacity(0.32))
        RoundedRectangle(cornerRadius: 2, style: .continuous)
          .fill(.white.opacity(0.26))
          .frame(width: 13, height: 6)
        Capsule().fill(.white.opacity(0.22)).frame(width: 24, height: 3.5)
      }
      .padding(.horizontal, 11)
      .allowsHitTesting(false)

      // Center Menu Bar slot (replaces the old "В строке меню сверху" toggle)
      Button {
        selectMenuBar()
      } label: {
        ZStack(alignment: menuStyle == "notch" ? .top : .center) {
          if inMenuBar {
            previewPill(dockedInBar: true)
          } else {
            Capsule(style: .continuous)
              .fill(.white.opacity(barHover ? 0.55 : 0.20))
              .frame(width: barHover ? 54 : 34, height: barHover ? 9 : 5)
          }
        }
        .frame(
          width: 148, height: 24, alignment: inMenuBar && menuStyle == "notch" ? .top : .center
        )
        .contentShape(Rectangle())
      }
      .buttonStyle(PressScaleStyle())
      .focusEffectDisabled()
      .onHover { barHover = $0 }
      .help("В строке меню сверху")
      .accessibilityLabel("В строке меню сверху")
      .accessibilityAddTraits(inMenuBar ? .isSelected : [])
    }
    .frame(height: 24)
    .background(Color(white: 0.128))
  }

  private var macDock: some View {
    let dockColors: [Color] = [
      Color(red: 0.36, green: 0.58, blue: 0.96),
      Color(red: 0.94, green: 0.42, blue: 0.54),
      Color(red: 0.24, green: 0.80, blue: 0.52),
      Color(red: 0.94, green: 0.68, blue: 0.26),
      Color(red: 0.62, green: 0.48, blue: 0.94),
      Color.white.opacity(0.46),
    ]
    return HStack(spacing: 5) {
      ForEach(0..<6, id: \.self) { idx in
        RoundedRectangle(cornerRadius: 2.6, style: .continuous)
          .fill(dockColors[idx].opacity(0.44))
          .frame(width: 9, height: 9)
      }
    }
    .padding(.horizontal, 7)
    .padding(.vertical, 4)
    .background(
      Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 6.5, style: .continuous)
    )
    .padding(.bottom, 6)
    .allowsHitTesting(false)
  }

  private func gridTarget(_ i: Int) -> some View {
    let id = PanelGrid.ids[i]
    let isSel = !inMenuBar && id == selected
    let isHov = hover == i

    return Button {
      selectGrid(id)
    } label: {
      ZStack {
        if isSel {
          previewPill(dockedInBar: false)
        } else {
          Capsule(style: .continuous)
            .fill(.white.opacity(isHov ? 0.78 : 0.24))
            .frame(width: isHov ? 24 : 6, height: 6)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(PressScaleStyle())
    .focusEffectDisabled()
    .onHover { inside in
      if inside { hover = i } else if hover == i { hover = nil }
    }
    .help(positionName(i))
    .accessibilityLabel(positionName(i))
    .accessibilityAddTraits(isSel ? .isSelected : [])
  }

  var body: some View {
    VStack(spacing: 0) {
      macMenuBar

      VStack(spacing: 0) {
        ForEach(0..<5, id: \.self) { y in
          HStack(spacing: 0) {
            ForEach(0..<5, id: \.self) { x in
              gridTarget(y * 5 + x)
            }
          }
          .frame(maxHeight: .infinity)
        }
      }
      .padding(.horizontal, 6 + CGFloat(margin) * 0.30)
      .padding(.top, 4 + CGFloat(margin) * 0.14)
      .padding(.bottom, 2 + CGFloat(margin) * 0.12)

      macDock
    }
    .frame(height: 204)
    .background(Color(white: 0.154), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    .animation(reduced ? nil : .spring(response: 0.34, dampingFraction: 0.78), value: inMenuBar)
    .animation(reduced ? nil : .spring(response: 0.34, dampingFraction: 0.78), value: selected)
    .animation(reduced ? nil : .spring(response: 0.28, dampingFraction: 0.80), value: menuStyle)
    .animation(reduced ? nil : .spring(response: 0.22, dampingFraction: 0.76), value: hover)
    .animation(reduced ? nil : .spring(response: 0.22, dampingFraction: 0.76), value: barHover)
    .animation(reduced ? nil : .smooth(duration: 0.22), value: margin)
  }
}
