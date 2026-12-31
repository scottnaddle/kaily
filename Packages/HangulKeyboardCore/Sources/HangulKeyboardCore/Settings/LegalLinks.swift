import Foundation

public enum LegalLinks {
    public static let base = "https://ko-autocorrect-proxy.scottnaddle.workers.dev"
    public static let privacyPolicy = URL(string: base + "/privacy")!
    public static let termsOfUse = URL(string: base + "/terms")!
    public static let support = URL(string: base + "/support")!
    public static let contactEmail = "scott@naddle.net"
}
