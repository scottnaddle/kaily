public protocol TextDocumentProxying: AnyObject {
    var documentContextBeforeInput: String? { get }
    var inputTraits: InputTraits { get }
    var documentScope: String? { get }
    func insertText(_ text: String)
    func deleteBackward()
    func replaceTrailing(deleteCount: Int, with text: String)
}

public extension TextDocumentProxying {
    var inputTraits: InputTraits {
        InputTraits(isSecureTextEntry: false, textContentType: nil, keyboardType: nil)
    }

    var documentScope: String? {
        nil
    }

    func replaceTrailing(deleteCount: Int, with text: String) {
        if deleteCount > 0 {
            for _ in 0..<deleteCount {
                deleteBackward()
            }
        }
        insertText(text)
    }
}
