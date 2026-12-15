import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VisionKit

@MainActor
enum ReceiptCaptureCapability {
    static var isCameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    static var isDocumentScannerSupported: Bool {
        VNDocumentCameraViewController.isSupported
    }
}

struct PickedReceiptFile: Sendable {
    let data: Data
    let fileName: String
    let contentType: UTType?
}

struct ReceiptCameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onImage: onImage, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            picker.sourceType = .camera
            picker.cameraCaptureMode = .photo
        }
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onImage: (UIImage) -> Void
        let onCancel: () -> Void

        init(onImage: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
            self.onImage = onImage
            self.onCancel = onCancel
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                onImage(image)
            } else {
                onCancel()
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCancel()
        }
    }
}

struct ReceiptDocumentScanner: UIViewControllerRepresentable {
    let onScan: ([UIImage]) -> Void
    let onError: (any Error) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan, onError: onError, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onScan: ([UIImage]) -> Void
        let onError: (any Error) -> Void
        let onCancel: () -> Void

        init(
            onScan: @escaping ([UIImage]) -> Void,
            onError: @escaping (any Error) -> Void,
            onCancel: @escaping () -> Void
        ) {
            self.onScan = onScan
            self.onError = onError
            self.onCancel = onCancel
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFinishWith scan: VNDocumentCameraScan
        ) {
            let pages = (0..<scan.pageCount).map { scan.imageOfPage(at: $0) }
            onScan(pages)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onCancel()
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFailWithError error: any Error
        ) {
            onError(error)
        }
    }
}

struct ReceiptFileImporter: UIViewControllerRepresentable {
    let onPick: (Result<[PickedReceiptFile], any Error>) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // Use asCopy: true so iOS copies picked files into our app's temporary Inbox
        // instead of resolving a FileProvider security-scoped bookmark in-place.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.image, .pdf], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (Result<[PickedReceiptFile], any Error>) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping (Result<[PickedReceiptFile], any Error>) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard !urls.isEmpty else {
                onCancel()
                return
            }
            var picked: [PickedReceiptFile] = []
            do {
                for url in urls {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer {
                        if scoped { url.stopAccessingSecurityScopedResource() }
                        if !scoped && url.path.contains("/tmp/") {
                            try? FileManager.default.removeItem(at: url)
                        }
                    }
                    var coordinatorError: NSError?
                    var readResult: Result<Data, any Error>?
                    NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinatorError) { coordinatedURL in
                        readResult = Result { try Data(contentsOf: coordinatedURL) }
                    }
                    if let coordinatorError { throw coordinatorError }
                    guard let readResult else { throw ReceiptFileStoreError.unsupportedFile }
                    let data = try readResult.get()
                    let contentType = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)
                        ?? UTType(filenameExtension: url.pathExtension)
                    picked.append(PickedReceiptFile(data: data, fileName: url.lastPathComponent, contentType: contentType))
                }
                onPick(.success(picked))
            } catch {
                onPick(.failure(error))
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}
