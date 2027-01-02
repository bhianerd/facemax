import AppKit
import SwiftUI
import FacemaxCore

/// Face shape as a reference for choosing haircuts, beard lines and frames. Descriptive only: no score,
/// no ideal to compare with, and it never feeds the daily scores.
public struct FaceShapePage: View {
    var reference: FaceShapeReference
    var record: DayRecord
    var image: NSImage?

    public init(reference: FaceShapeReference, record: DayRecord, image: NSImage?) {
        self.reference = reference
        self.record = record
        self.image = image
    }

    public var body: some View {
        HStack(alignment: .top, spacing: Theme.lg) {
            VStack(alignment: .leading, spacing: Theme.md) {
                MarkedPhoto(image: image, reading: plain(record.measurement))
                    .frame(width: 300, height: 380)
                CautionList(items: FaceShapeReference.cautions).frame(width: 300)
            }
            VStack(alignment: .leading, spacing: Theme.md) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Face shape", systemImage: "face.smiling").headline(Theme.display)
                    Spacer()
                    Text("Reference, not a score").font(Theme.captionStrong).foregroundStyle(Theme.muted)
                        .padding(.vertical, 4).padding(.horizontal, 10)
                        .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                }
                if let kind = reference.kind {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(kind.title).headline(Theme.title)
                        Text(kind.summary).font(Theme.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                        Text("From your \(reference.usablePhotos) clearest, level photos.").font(Theme.caption).foregroundStyle(Theme.muted)
                    }
                    .card(padding: Theme.md + 4)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Still learning").headline(Theme.title)
                        Text("Face shape is averaged over \(FaceShapeReference.photosNeeded) well-lit photos taken with your head level. \(reference.usablePhotos) of \(FaceShapeReference.photosNeeded) so far.")
                            .font(Theme.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    }
                    .card(padding: Theme.md + 4)
                }
                if !reference.averages.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.sm) {
                        Text("Proportions").headline(Theme.tagline)
                        ForEach(FaceProportion.allCases, id: \.self) { p in
                            if let v = reference.averages[p] {
                                HStack(alignment: .firstTextBaseline, spacing: Theme.sm) {
                                    Text(p.title).font(Theme.captionStrong).foregroundStyle(Theme.ink).frame(width: 140, alignment: .leading)
                                    Text(p.describe(v)).font(Theme.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .card(padding: Theme.md + 4)
                }
                if let kind = reference.kind {
                    HStack(alignment: .top, spacing: Theme.md) {
                        SuggestionCard(title: "Haircuts", symbol: "scissors", items: kind.haircuts)
                        SuggestionCard(title: "Beard", symbol: "mustache", items: kind.beard)
                        SuggestionCard(title: "Glasses", symbol: "eyeglasses", items: kind.glasses)
                    }
                }
            }
        }
    }

    /// The photo without reading marks, since this page isn't about the daily readings.
    func plain(_ m: FaceReading) -> FaceReading {
        var copy = m
        copy.marks = m.marks.map { FaceMarks(faceBox: $0.faceBox) }
        copy.leftEye = nil
        copy.rightEye = nil
        return copy
    }
}

struct SuggestionCard: View {
    var title: String
    var symbol: String
    var items: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.xs) {
            Label(title, systemImage: symbol).headline(Theme.tagline)
            Text("Tends to suit").font(Theme.caption).foregroundStyle(Theme.muted)
            ForEach(items, id: \.self) { item in
                Text(item).font(Theme.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
        }
        .card(padding: Theme.md)
    }
}
