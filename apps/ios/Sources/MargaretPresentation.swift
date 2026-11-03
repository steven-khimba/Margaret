import SwiftUI

/// Present from the caller's environment so sheets keep accessibility text sizes,
/// including sizes injected by previews and simulator regression tests.
extension View {
  func margaretSheet<Presented: View>(
    isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
    @ViewBuilder content: @escaping () -> Presented
  ) -> some View {
    modifier(MargaretBooleanPresentation(isPresented: isPresented, onDismiss: onDismiss,
      fullscreen: false, presented: content))
  }
  func margaretSheet<Item: Identifiable, Presented: View>(
    item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
    @ViewBuilder content: @escaping (Item) -> Presented
  ) -> some View {
    modifier(MargaretItemPresentation(item: item, onDismiss: onDismiss,
      fullscreen: false, presented: content))
  }
  func margaretFullScreenCover<Presented: View>(
    isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
    @ViewBuilder content: @escaping () -> Presented
  ) -> some View {
    modifier(MargaretBooleanPresentation(isPresented: isPresented, onDismiss: onDismiss,
      fullscreen: true, presented: content))
  }
  func margaretFullScreenCover<Item: Identifiable, Presented: View>(
    item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
    @ViewBuilder content: @escaping (Item) -> Presented
  ) -> some View {
    modifier(MargaretItemPresentation(item: item, onDismiss: onDismiss,
      fullscreen: true, presented: content))
  }
}

private struct MargaretBooleanPresentation<Presented: View>: ViewModifier {
  @Environment(\.dynamicTypeSize) private var typeSize
  @Binding var isPresented: Bool
  let onDismiss: (() -> Void)?
  let fullscreen: Bool
  @ViewBuilder let presented: () -> Presented
  @ViewBuilder func body(content: Content) -> some View {
    if fullscreen {
      content.fullScreenCover(isPresented: $isPresented, onDismiss: onDismiss) {
        presented().environment(\.dynamicTypeSize, typeSize)
      }
    } else {
      content.sheet(isPresented: $isPresented, onDismiss: onDismiss) {
        presented().environment(\.dynamicTypeSize, typeSize)
      }
    }
  }
}
private struct MargaretItemPresentation<Item: Identifiable, Presented: View>: ViewModifier {
  @Environment(\.dynamicTypeSize) private var typeSize
  @Binding var item: Item?
  let onDismiss: (() -> Void)?
  let fullscreen: Bool
  @ViewBuilder let presented: (Item) -> Presented
  @ViewBuilder func body(content: Content) -> some View {
    if fullscreen {
      content.fullScreenCover(item: $item, onDismiss: onDismiss) { item in
        presented(item).environment(\.dynamicTypeSize, typeSize)
      }
    } else {
      content.sheet(item: $item, onDismiss: onDismiss) { item in
        presented(item).environment(\.dynamicTypeSize, typeSize)
      }
    }
  }
}
