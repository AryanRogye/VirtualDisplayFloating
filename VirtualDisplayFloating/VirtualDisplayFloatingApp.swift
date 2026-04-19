//
//  VirtualDisplayFloatingApp.swift
//  VirtualDisplayFloating
//
//  Created by Aryan Rogye on 4/18/26.
//

import SwiftUI
import Combine
import VirtualDisplayKit

@main
struct VirtualDisplayFloatingApp: App {
    
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        WindowGroup {
            EmptyView().destroyViewWindow()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    
    var appCoordinator : AppCoordinator
    
    @MainActor
    override init() {
        NSApp.setActivationPolicy(.accessory)
        appCoordinator = AppCoordinator()
    }
    
    public func applicationDidFinishLaunching(_ notification: Notification) {
        appCoordinator.VDWindowCoordinator.show()
    }
    
    public func applicationWillTerminate(_ notification: Notification) {
        for (id, _) in appCoordinator.viewModel.controllers {
            appCoordinator.viewModel.stop(id: id)
        }
    }
    
    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }
}

@MainActor
class AppCoordinator {
    
    let VDWindowCoordinator : VirtualDisplayWindowCoordinator
    var viewModel = ViewModel()
    
    public init() {
        VDWindowCoordinator = VirtualDisplayWindowCoordinator(viewModel: viewModel)
    }
}

@MainActor
class VirtualDisplayWindowCoordinator: NSObject {
    
    var panel : NSPanel!
    var viewModel: ViewModel
    
    init(viewModel: ViewModel) {
        self.viewModel = viewModel
        super.init()
    }
    
    public func setupPanel() {
        guard let screen = Self.screenUnderMouse() else { return }
        panel = FocusablePanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.setFrame(screen.frame, display: true)
        /// Allow content to draw outside panel bounds
        panel.contentView?.wantsLayer = true
        
        panel.registerForDraggedTypes([.fileURL])
        panel.title = "SS"
        panel.acceptsMouseMovedEvents = true
        
        let overlayRaw = CGWindowLevelForKey(.overlayWindow)
        panel.level = NSWindow.Level(rawValue: Int(overlayRaw))
        
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .fullScreenDisallowsTiling,
            .ignoresCycle,
            .transient
        ]
        
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        
        let view: NSView = NSHostingView(
            rootView: ComfyDisplayView(
                viewModel: viewModel
            )
        )
        
        /// Allow hosting view to overflow
        view.wantsLayer = true
        view.layer?.masksToBounds = false
        
        panel.contentView = view
        panel.makeKeyAndOrderFront(nil)

    }
    
    public func show() {
        if panel == nil { setupPanel() }
        panel.makeKeyAndOrderFront(nil)
    }
    
    public func hide() {
        panel?.orderOut(nil)
    }
    
    /**
     * Grab the screen under the mouse
     */
    public static func screenUnderMouse() -> NSScreen? {
        let loc = NSEvent.mouseLocation
        return NSScreen.screens.first {
            NSMouseInRect(loc, $0.frame, false)
        }
    }
}

@Observable
@MainActor
class DisplayInfo {
    private(set) var controller: VirtualDisplayController?
    var resolution: CGSize = .zero
    var isReady = false
    
    @ObservationIgnored
    private(set) var cancellables = Set<AnyCancellable>()
    
    var virtualDisplay: VirtualDisplay? {
        controller?.virtualDisplay
    }
    
    func moveCursor(to point: CGPoint) {
        controller?.moveCursor(to: point)
    }
    
    public func start() {
        let controller = VirtualDisplayController(preset: .portrait4K)
        controller.start()
        controller.virtualDisplay.$isReady
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                Task { @MainActor in
                    self?.isReady = value
                }
            }
            .store(in: &cancellables)
        
        self.controller = controller
    }
    
    public func stop() {
        if let controller {
            controller.stop()
            self.controller = nil
        }
    }
}

@Observable
@MainActor
final class ViewModel {
    var controllers: [UUID: DisplayInfo] = [:]
    
    public func launch() {
        let id = UUID()
        controllers[id] = DisplayInfo()
        controllers[id]?.start()
    }
    
    public func stop(id: UUID) {
        controllers[id]?.stop()
        controllers.removeValue(forKey: id)
    }

}

struct ComfyDisplayView: View {
    
    @Bindable var viewModel : ViewModel
    
    var body: some View {
        VStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300))]) {
                    ForEach(Array(viewModel.controllers.keys), id: \.self) { id in
                        if let info = viewModel.controllers[id],
                           let virtualDisplay = info.virtualDisplay,
                           info.isReady {
                            VStack {
                                VirtualDisplayKit.VirtualDisplayView(
                                    virtualDisplay: virtualDisplay,
                                    highlightWhenCursorInside: true
                                ) { point in
                                    info.moveCursor(to: point)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                Button {
                                    viewModel.stop(id: id)
                                } label: {
                                    Text("Stop")
                                }
                            }
                        }
                    }
                }
            }
            
            Button {
                viewModel.launch()
            } label: {
                Text("Launch")
            }
        }
        .frame(minWidth: 300, minHeight: 300)
        .background {
            RoundedRectangle(cornerRadius: 22)
                .fill(.ultraThinMaterial)
        }
    }
}
