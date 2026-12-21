import SwiftUI
import SafariServices
import UIKit
import CoreImage.CIFilterBuiltins

/// SFSafariViewController 包装：站点自己的收银台页面（3DS / 支付宝唤起都在里面完成）。
struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.preferredControlTintColor = UIColor(AIHubTheme.teal)
        return controller
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

/// 把支付链接渲染成二维码，方便用另一台手机扫码付款。
enum QRCodeRenderer {
    private static let context = CIContext()

    static func image(from text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}