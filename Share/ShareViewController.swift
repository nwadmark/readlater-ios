import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private let label = UILabel()
    private let close = UIButton(type: .system)
    private var started = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        label.text = "Saving to ReadLater…"
        label.textAlignment = .center
        label.numberOfLines = 0
        label.font = .preferredFont(forTextStyle: .headline)
        label.adjustsFontForContentSizeCategory = true
        close.setTitle("Close", for: .normal)
        close.addTarget(self, action: #selector(finish), for: .touchUpInside)
        close.isHidden = true
        let stack = UIStackView(arrangedSubviews: [label, close])
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24)
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let providers = items.flatMap { $0.attachments ?? [] }
        Task {
            for type in [UTType.url, UTType.plainText] {
                for provider in providers where provider.hasItemConformingToTypeIdentifier(type.identifier) {
                    guard let value = try? await provider.loadItem(forTypeIdentifier: type.identifier, options: nil) else { continue }
                    let string = (value as? URL)?.absoluteString ?? (value as? String) ?? ""
                    let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
                    let match = detector?.firstMatch(in: string, range: NSRange(string.startIndex..., in: string))
                    guard let url = validated(string) ?? validated(match?.url?.absoluteString ?? "") else { continue }
                    do {
                        try Inbox.capture(url)
                        label.text = "Saved to ReadLater\n" + (url.host ?? "")
                        try? await Task.sleep(nanoseconds: 620_000_000)
                        finish()
                    } catch { fail("Couldn’t save. Open ReadLater and try again.") }
                    return
                }
            }
            fail("Share a web link to save it to ReadLater.")
        }
    }

    private func fail(_ reason: String) {
        label.text = reason
        close.isHidden = false
    }

    @objc private func finish() {
        extensionContext?.completeRequest(returningItems: nil)
    }
}
