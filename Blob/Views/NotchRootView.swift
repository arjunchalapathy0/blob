import SwiftUI
import UniformTypeIdentifiers

struct NotchRootView: View {
    @ObservedObject var vm: NotchViewModel

    var body: some View {
        let size = vm.bodySize
        let ear = vm.topRadius
        let shape = NotchShape(topRadius: ear, bottomRadius: vm.bottomRadius)

        ZStack(alignment: .top) {
            Group {
                if vm.phase == .open {
                    OpenView(vm: vm)
                        .shadow(color: .black.opacity(0.4), radius: 3, y: 1) // text over bright windows
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .top))
                                .animation(Springs.soft.delay(0.05)),
                            removal: .opacity.animation(.easeOut(duration: 0.12))))
                } else {
                    ClosedView(vm: vm)
                        .transition(.opacity.animation(.easeOut(duration: 0.15)))
                }
            }
            .padding(.horizontal, ear)
            .frame(width: size.width + 2 * ear, height: size.height, alignment: .top)
        }
        .frame(width: size.width + 2 * ear, height: size.height)
        .clipShape(shape)
        // Behind the clipped content, so the glass keeps its own bright edge and shadow.
        .background(NotchSurface(open: vm.phase == .open, shape: shape))
        .overlay {
            if vm.isDropTargeted {
                shape.stroke(Theme.ink.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .padding(.horizontal, ear)
            }
        }
        .contentShape(shape)
        .onDrop(of: [.fileURL], isTargeted: $vm.isDropTargeted) { vm.drop($0) }
        .animation(vm.phase == .open ? Springs.open : Springs.close, value: vm.phase)
        .animation(Springs.snap, value: vm.activity.category)
        .animation(Springs.snap, value: vm.isDropTargeted)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.blobTint, vm.isWelcoming ? Theme.violet : vm.tab.tint)
        .environment(\.colorScheme, .dark)
        // The panel never activates Blob; without this the glass would look like a background window's.
        .environment(\.controlActiveState, .key)
    }
}
