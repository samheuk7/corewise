import AppKit
import SwiftUI

/// 후원·지원 링크 (다른 저장소와 동일한 구성)
enum SupportLinks {
    static let githubSponsors = URL(string: "https://github.com/sponsors/samheuk7")!
    static let buyMeACoffee = URL(string: "https://buymeacoffee.com/sanbeom")!
    static let githubRepository = URL(string: "https://github.com/samheuk7/corewise")!
    static let githubIssues = URL(string: "https://github.com/samheuk7/corewise/issues")!
}

struct SupportSection: View {
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Corewise는 개발자 김태범이 개인적으로 개발·유지보수하는 Mac 성능·관리 통합 앱입니다. 후원은 다양한 Mac 기종 대응과 지속적인 기능 개선에 큰 힘이 됩니다."))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ctaButton(L("GitHub Sponsors로 후원하기"), icon: "heart.fill",
                      colors: [Color(red: 0.90, green: 0.24, blue: 0.48), Color(red: 0.78, green: 0.20, blue: 0.56)],
                      url: SupportLinks.githubSponsors)
            ctaButton(L("Buy Me a Coffee로 커피 한 잔 후원"), icon: "cup.and.saucer.fill",
                      colors: [Color(red: 0.94, green: 0.56, blue: 0.08), Color(red: 0.85, green: 0.42, blue: 0.06)],
                      url: SupportLinks.buyMeACoffee)

            HStack(spacing: 6) {
                Button { NSWorkspace.shared.open(SupportLinks.githubRepository) } label: {
                    Label(L("GitHub 별(★)"), systemImage: "star.fill").frame(maxWidth: .infinity)
                }
                Button { NSWorkspace.shared.open(SupportLinks.githubIssues) } label: {
                    Label(L("문의·기능 요청"), systemImage: "bubble.left").frame(maxWidth: .infinity)
                }
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(
                        "\(SupportLinks.githubSponsors.absoluteString)\n\(SupportLinks.buyMeACoffee.absoluteString)",
                        forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { copied = false }
                } label: {
                    Label(copied ? L("복사됨") : L("링크 복사"), systemImage: copied ? "checkmark" : "link").frame(maxWidth: .infinity)
                }
            }
            .controlSize(.small)
        }
    }

    func ctaButton(_ title: String, icon: String, colors: [Color], url: URL) -> some View {
        Button { NSWorkspace.shared.open(url) } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12, weight: .bold))
                Text(title).font(.system(size: 12.5, weight: .bold))
                Image(systemName: "arrow.up.right").font(.system(size: 10.5, weight: .bold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
        }
        .buttonStyle(.plain)
        .help(url.absoluteString)
    }
}
