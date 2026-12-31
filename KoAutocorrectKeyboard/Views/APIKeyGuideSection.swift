import HangulKeyboardCore
import SwiftUI

struct APIKeyGuideSection: View {
    let provider: CorrectionProvider

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(provider.vendorDisplayName) API 키가 필요해요")
                .font(.subheadline.weight(.semibold))
            Text("① 아래 링크에서 로그인\n② 'Create API key'로 키 발급\n③ 복사 후 아래 입력란에 붙여넣고 저장")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let url = provider.apiKeyConsoleURL {
                Link(
                    "\(provider.apiKeyConsoleName ?? provider.vendorDisplayName)에서 키 발급",
                    destination: url
                )
                .font(.footnote.weight(.semibold))
            }
            Text("API 사용 요금은 각 제공자 계정으로 청구됩니다.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }
}
