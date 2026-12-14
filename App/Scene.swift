import SwiftUI
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    override init() {
        super.init()
        elf_archive_init()
    }
}

extension UIView {
    var contentRegions: Regions {
        var folds: [CGRect] = [], cameras: [CGRect] = []
        if #available(iOS 27.1, *) {
            folds = reservedRegions(kind: .division).map(\.frame)
            cameras = reservedRegions(kind: .occlusion).map(\.frame)
        }
        return Regions(safe: bounds.inset(by: safeAreaInsets), divisions: folds, occlusions: cameras)
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let win = UIWindow(windowScene: scene)
        let host = HubController()
        win.rootViewController = host
        window = win
        win.makeKeyAndVisible()
    }
}

final class HubController: UIViewController {
    let model = Library()
    private var timer: Timer?
    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: Hub(model: model))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        model.play = { [weak self] launch in
            guard let self, self.presentedViewController == nil else { return }
            let vc = Player(launch)
            vc.modalPresentationStyle = .fullScreen
            vc.onFinish = { [weak self] error in
                self?.model.refresh()
                if let error { self?.model.message = error }
            }
            self.present(vc, animated: true)
        }
        #if targetEnvironment(simulator)
        SimulatorChecks.run(self)
        #endif
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateRegions()
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in self?.updateRegions() }
        model.refresh()
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        timer?.invalidate()
    }
    private func updateRegions() {
        let regions = view.contentRegions
        if model.regions != regions {
            model.regions = regions
            #if targetEnvironment(simulator)
            print("HUB \(regions)")
            #endif
        }
    }
}
