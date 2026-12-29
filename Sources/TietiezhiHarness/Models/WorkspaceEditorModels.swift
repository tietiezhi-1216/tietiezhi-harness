import CoreGraphics
import Foundation

/// A user-authored inline comment / annotation attached to a line range in an open editor file.
public struct EditorAnnotation: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let filePath: String
    public let startLine: Int
    public let endLine: Int
    public let selectedText: String
    public let comment: String
    public let createdAt: Date

    public var lineLabel: String {
        startLine == endLine ? "L\(startLine)" : "L\(startLine)-L\(endLine)"
    }

    public init(
        id: UUID = UUID(),
        filePath: String,
        startLine: Int,
        endLine: Int,
        selectedText: String,
        comment: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.filePath = filePath
        self.startLine = max(1, startLine)
        self.endLine = max(self.startLine, endLine)
        self.selectedText = selectedText
        self.comment = comment
        self.createdAt = createdAt
    }
}

/// Snapshot of a non-empty text selection inside `CodeEditorTextView`.
public struct EditorSelectionSnapshot: Equatable, Sendable {
    public let selectedText: String
    public let startLine: Int
    public let endLine: Int
    public let anchorY: CGFloat

    public var lineLabel: String {
        startLine == endLine ? "L\(startLine)" : "L\(startLine)-L\(endLine)"
    }

    public init(selectedText: String, startLine: Int, endLine: Int, anchorY: CGFloat) {
        self.selectedText = selectedText
        self.startLine = max(1, startLine)
        self.endLine = max(self.startLine, endLine)
        self.anchorY = anchorY
    }
}

/// State model for an open file tab inside the right workspace panel.
public struct OpenFileTab: Identifiable, Equatable {
    public let id: UUID
    public let path: String
    public var title: String { URL(fileURLWithPath: path).lastPathComponent }
    public var content: String
    public var savedContent: String
    public var blockedReason: String?
    public var annotations: [EditorAnnotation]

    public var isDirty: Bool {
        blockedReason == nil && content != savedContent
    }

    public init(
        id: UUID = UUID(),
        path: String,
        content: String,
        blockedReason: String? = nil,
        annotations: [EditorAnnotation] = []
    ) {
        self.id = id
        self.path = path
        self.content = content
        self.savedContent = content
        self.blockedReason = blockedReason
        self.annotations = annotations
    }
}
