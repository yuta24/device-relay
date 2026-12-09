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

private final class HostViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
  private let status = UILabel()
  /// A row longer than the screen whose cells load as the focus scrolls it, for `relay focus --direction`.
  private static let itemCount = 30
  private lazy var row: UICollectionView = {
    let layout = UICollectionViewFlowLayout()
    layout.scrollDirection = .horizontal
    layout.itemSize = CGSize(width: 260, height: 140)
    layout.minimumLineSpacing = 60
    let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
    view.accessibilityIdentifier = "relay.row"
    view.register(ItemCell.self, forCellWithReuseIdentifier: ItemCell.reuseIdentifier)
    view.dataSource = self
    view.delegate = self
    view.clipsToBounds = false
    return view
  }()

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
    row.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(row)
    NSLayoutConstraint.activate([
      grid.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      grid.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 95),
      grid.widthAnchor.constraint(equalToConstant: 900),
      field.heightAnchor.constraint(equalToConstant: 70),
      row.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
      row.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
      row.topAnchor.constraint(equalTo: grid.bottomAnchor, constant: 60),
      row.heightAnchor.constraint(equalToConstant: 200),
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
    // relay button select --duration 1 shows "Long pressed: <name>" instead of "Selected: <name>".
    let longPress = UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:)))
    longPress.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
    longPress.minimumPressDuration = 0.8
    button.addGestureRecognizer(longPress)
    return button
  }

  @objc private func longPress(_ gesture: UILongPressGestureRecognizer) {
    guard gesture.state == .began, let button = gesture.view as? UIButton else { return }
    status.text = "Long pressed: " + (button.currentTitle ?? "")
  }

  func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { Self.itemCount }

  func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
    let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ItemCell.reuseIdentifier, for: indexPath) as! ItemCell
    cell.configure(index: indexPath.item)
    return cell
  }

  func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
    status.text = "Selected: Item \(indexPath.item)"
  }

  @objc private func selectButton(_ button: UIButton) { status.text = "Selected: " + (button.currentTitle ?? "") }
  @objc private func menu() { status.text = "Pressed: menu" }
  @objc private func playPause() { status.text = "Pressed: playPause" }
}

private final class ItemCell: UICollectionViewCell {
  static let reuseIdentifier = "item"
  private let label = UILabel()

  override init(frame: CGRect) {
    super.init(frame: frame)
    contentView.backgroundColor = .darkGray
    label.textColor = .white
    label.textAlignment = .center
    label.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(label)
    NSLayoutConstraint.activate([
      label.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
      label.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
    ])
    isAccessibilityElement = true
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  func configure(index: Int) {
    label.text = "Item \(index)"
    accessibilityIdentifier = "relay.item.\(index)"
    accessibilityLabel = "Item \(index)"
  }

  override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
    super.didUpdateFocus(in: context, with: coordinator)
    coordinator.addCoordinatedAnimations { [self] in
      contentView.backgroundColor = isFocused ? .systemBlue : .darkGray
      transform = isFocused ? CGAffineTransform(scaleX: 1.1, y: 1.1) : .identity
    }
  }
}
