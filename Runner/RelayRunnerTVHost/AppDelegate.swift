import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
  func application(
    _ application: UIApplication,
    configurationForConnecting connectingSceneSession: UISceneSession,
    options: UIScene.ConnectionOptions
  ) -> UISceneConfiguration {
    let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
    configuration.delegateClass = SceneDelegate.self
    return configuration
  }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
    guard let windowScene = scene as? UIWindowScene else { return }
    let window = UIWindow(windowScene: windowScene)
    window.rootViewController = HostViewController()
    window.makeKeyAndVisible()
    self.window = window
  }
}

private final class HostViewController: UIViewController {
  private let status = UILabel()

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black
    status.accessibilityIdentifier = "relay.status"
    status.textColor = .white
    status.text = "Ready"

    let field = UITextField()
    field.accessibilityIdentifier = "relay.search"
    field.placeholder = "Search"
    field.autocorrectionType = .no
    field.spellCheckingType = .no
    field.autocapitalizationType = .none

    let grid = UIStackView(arrangedSubviews: [
      row(button("Alpha"), button("Bravo")),
      row(button("Charlie"), button("Delta")),
      field,
      status,
    ])
    grid.axis = .vertical
    grid.spacing = 25
    grid.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(grid)
    NSLayoutConstraint.activate([
      grid.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      grid.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 95),
      grid.widthAnchor.constraint(equalToConstant: 900),
      field.heightAnchor.constraint(equalToConstant: 70),
    ])

    for (type, action) in [(UIPress.PressType.menu, #selector(menu)), (.playPause, #selector(playPause))] {
      let gesture = UITapGestureRecognizer(target: self, action: action)
      gesture.allowedPressTypes = [NSNumber(value: type.rawValue)]
      view.addGestureRecognizer(gesture)
    }
  }

  private func row(_ first: UIButton, _ second: UIButton) -> UIStackView {
    let stack = UIStackView(arrangedSubviews: [first, second])
    stack.distribution = .fillEqually
    stack.spacing = 80
    return stack
  }

  private func button(_ name: String) -> UIButton {
    let button = UIButton(type: .system)
    button.accessibilityIdentifier = "relay." + name.lowercased()
    button.setTitle(name, for: .normal)
    button.addTarget(self, action: #selector(selectButton(_:)), for: .primaryActionTriggered)
    return button
  }

  @objc private func selectButton(_ button: UIButton) { status.text = "Selected: " + (button.currentTitle ?? "") }
  @objc private func menu() { status.text = "Pressed: menu" }
  @objc private func playPause() { status.text = "Pressed: playPause" }
}
