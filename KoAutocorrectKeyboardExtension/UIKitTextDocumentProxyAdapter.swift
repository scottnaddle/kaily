import HangulKeyboardCore
import UIKit

final class UIKitTextDocumentProxyAdapter: TextDocumentProxying, @unchecked Sendable {
    private let proxy: UITextDocumentProxy
    private let willPerformEdit: (@MainActor () -> Void)?
    private let didPerformEdit: (@MainActor () -> Void)?

    init(
        proxy: UITextDocumentProxy,
        willPerformEdit: (@MainActor () -> Void)? = nil,
        didPerformEdit: (@MainActor () -> Void)? = nil
    ) {
        self.proxy = proxy
        self.willPerformEdit = willPerformEdit
        self.didPerformEdit = didPerformEdit
    }

    var documentContextBeforeInput: String? {
        MainActor.assumeIsolated {
            proxy.documentContextBeforeInput
        }
    }

    var inputTraits: InputTraits {
        MainActor.assumeIsolated {
            // UITextInputTraits members are optional ObjC requirements, so reads through
            // UITextDocumentProxy may be Optional. Flatten defensively; unknown => not secure
            // only when the trait is genuinely absent.
            let secure: Bool = (proxy.isSecureTextEntry as Bool?) ?? false
            let contentType: String? = (proxy.textContentType as UITextContentType??)
                .flatMap { $0 }?.rawValue
            let keyboardType: String? = (proxy.keyboardType as UIKeyboardType??)
                .flatMap { $0 }
                .map { String($0.rawValue) }
            return InputTraits(
                isSecureTextEntry: secure,
                textContentType: contentType,
                keyboardType: keyboardType
            )
        }
    }

    var documentScope: String? {
        MainActor.assumeIsolated {
            proxy.documentIdentifier.uuidString
        }
    }

    func insertText(_ text: String) {
        MainActor.assumeIsolated {
            willPerformEdit?()
            proxy.insertText(text)
            didPerformEdit?()
        }
    }

    func deleteBackward() {
        MainActor.assumeIsolated {
            willPerformEdit?()
            proxy.deleteBackward()
            didPerformEdit?()
        }
    }

    func replaceTrailing(deleteCount: Int, with text: String) {
        MainActor.assumeIsolated {
            willPerformEdit?()
            if deleteCount > 0 {
                for _ in 0..<deleteCount {
                    proxy.deleteBackward()
                }
            }
            proxy.insertText(text)
            didPerformEdit?()
        }
    }
}
