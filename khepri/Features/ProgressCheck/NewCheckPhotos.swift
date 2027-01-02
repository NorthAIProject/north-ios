import NorthAPI
import NorthKit
import PhotosUI
import SwiftUI
import UIKit

/// The second step: up to three photos, each shown exactly as it will be
/// sent, with the face under a box. Who reads them is named before anything
/// leaves the phone.
struct NewCheckPhotos: View {
    @Bindable var model: NewCheckModel
    let last: [ProgressPose: Components.Schemas.ProgressPhoto]
    let lock: ProgressPhotoLock
    let save: (NewCheckModel.Saving) async -> Void

    @Environment(AIConsentCenter.self) private var consent
    @AccessibilityFocusState private var onRejection: Bool
    @State private var problem: String?

    var body: some View {
        Form {
            Section {
                Picker("Pose", selection: $model.draft.pose) {
                    ForEach(ProgressPoseState.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("progress-pose-state")
            } header: {
                Text("Step \(2) of \(2)")
            } footer: {
                Text("Relaxed is best. Flexed photos read leaner, so the two are kept on separate trends.")
            }
            Section {
                ForEach(ProgressPose.allCases) { pose in
                    PoseSlot(
                        pose: pose, note: note(pose), last: last[pose], lock: lock, hidesFace: model.hidesFace,
                        photo: model.photos[pose],
                        preparing: Binding(
                            get: { model.preparing.contains(pose) },
                            set: { if $0 { model.preparing.insert(pose) } else { model.preparing.remove(pose) } }
                        ),
                        onPhoto: { problem = nil; model.setPhoto($0, for: pose) },
                        onBox: { model.setBox($0, for: pose) },
                        onError: { problem = $0 }
                    )
                }
                if let problem { ErrorRow(problem) }
            } header: {
                Text("Your photos")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Even, neutral light in front of you.")
                    Text("Phone upright at chest height, about 2 m away.")
                    Text("Fitted clothes, so your waist outline shows.")
                    Text("Same time of day and same pose as last time.")
                }
            }
            privacy
            if let rejection = model.rejection { refused(rejection) }
            actions
        }
        .navigationTitle("Your photos")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(model.isBusy)
        .disabled(model.isBusy)
        .onChange(of: model.rejection != nil) { _, refused in onRejection = refused }
    }

    private func note(_ pose: ProgressPose) -> String {
        if model.reader != nil {
            return pose == .front ? String(localized: "Best angle") : String(localized: "Narrows the range")
        }
        return pose.isRequired ? String(localized: "For comparing later") : String(localized: "Optional")
    }

    private var privacy: some View {
        Section {
            Toggle("Hide my face", isOn: $model.hidesFace).accessibilityIdentifier("progress-hide-face")
            if model.reader != nil {
                Toggle("Keep these photos", isOn: $model.keepsPhotos).accessibilityIdentifier("progress-keep")
            }
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Drag the box over your face. It is painted into the photo itself before anything is sent.")
                if let reader = model.reader {
                    if !model.keepsPhotos {
                        Text("Only the estimate is saved. Rumosol doesn't keep the photos.")
                    } else if lock.isGuarding {
                        Text("Kept photos are saved privately with this check, so you can compare later. This app locks them on this iPhone.")
                    } else {
                        Text("Kept photos are saved privately with this check, so you can compare later. The photo lock is off on this iPhone.")
                    }
                    Text(model.readerIsOwn
                        ? "Estimating sends these photos with your height, weight, equation and pose to \(reader), on your own key. That provider's terms say how long it keeps them. Your tape measurements are not sent, and Rumosol doesn't keep the photos unless you choose to above."
                        : "Estimating sends these photos with your height, weight, equation and pose to \(reader). Your tape measurements are not sent. Rumosol doesn't keep the photos unless you choose to above, and Anthropic normally deletes them within 30 days.")
                        .accessibilityIdentifier("progress-consent")
                } else {
                    Text("Photos you add here are kept privately with this check, so you can compare later. You can delete them at any time.")
                        .accessibilityIdentifier("progress-kept-note")
                    if consent.choice == .declined {
                        Text("Estimating body fat from photos is off because you turned off AI data sharing. You can change this in Settings.")
                    }
                }
            }
        }
    }

    private func refused(_ result: BodyFatResult) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label("These photos can't be used for an estimate", systemImage: "exclamationmark.triangle")
                    .font(.headline)
                    .accessibilityFocused($onRejection)
                Text("No body fat was guessed, and nothing was saved.")
                ForEach(reasons(result), id: \.self) { Text("• \($0)") }
                if !result.retakeTips.isEmpty {
                    Text("For the next photos").font(.subheadline.weight(.medium))
                    ForEach(Array(result.retakeTips.enumerated()), id: \.offset) { Text("• \($0.element)") }
                }
            }
            .accessibilityIdentifier("progress-rejected")
            Button("Retake photos") { model.retake() }.accessibilityIdentifier("progress-retake")
            SaveButton(title: "Save numbers only", model: model) { await save(.numbers) }
                .accessibilityIdentifier("progress-tape-only")
        }
    }

    private func reasons(_ result: BodyFatResult) -> [String] {
        var seen: Set<String> = []
        return result.rejectionReasons.map { ProgressCheckText.rejection($0) }.filter { seen.insert($0).inserted }
    }

    @ViewBuilder private var actions: some View {
        if let message = model.message {
            Section { ErrorRow(message) }
        }
        // A refusal has its own two ways on.
        if model.rejection == nil {
            if model.reader != nil {
                Section {
                    SaveButton(title: "Estimate and save", model: model, isMain: true) { await save(.estimate) }
                        .disabled(!model.canRead || !model.preparing.isEmpty)
                        .accessibilityIdentifier("progress-read")
                }
                Section {
                    let keeps = model.keepsPhotos && !model.photos.isEmpty
                    Button(keeps ? "Save without an estimate" : "Save numbers only") {
                        Task { await save(keeps ? .photos : .numbers) }
                    }
                    .disabled(!model.preparing.isEmpty)
                    .accessibilityIdentifier("progress-save-unread")
                } footer: { disclaimer }
            } else {
                Section {
                    SaveButton(title: "Save check", model: model, isMain: true) { await save(.photos) }
                        .disabled(!model.preparing.isEmpty)
                        .accessibilityIdentifier("progress-save-photos")
                } footer: { disclaimer }
            }
        } else {
            Section {} footer: { disclaimer }
        }
    }

    private var disclaimer: some View {
        Text("A wellness estimate, not a medical scan or a diagnosis.")
    }
}

/// One pose: the last photo beside the new one, and the new one large, as it
/// will be sent.
private struct PoseSlot: View {
    let pose: ProgressPose
    let note: String
    let last: Components.Schemas.ProgressPhoto?
    let lock: ProgressPhotoLock
    let hidesFace: Bool
    let photo: CheckPhoto?
    /// The check can't be sent while a photo is still on its way.
    @Binding var preparing: Bool
    let onPhoto: (CheckPhoto?) -> Void
    let onBox: (FaceBox) -> Void
    let onError: (String) -> Void

    @State private var choosing = false
    @State private var browsing = false
    @State private var picked: PhotosPickerItem?
    @State private var shooting = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Side by side, large text leaves the words no room.
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(pose.title).font(.body.weight(.medium))
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let last {
                    VStack(spacing: 2) {
                        PrivateProgressPhoto(url: last.url, lock: lock).frame(width: 45, height: 60)
                        Text("Last").font(.caption2).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if let photo {
                MaskedPhoto(photo: photo, hidesFace: hidesFace, onBox: onBox)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("\(pose.title) photo as it will be sent")
                if hidesFace {
                    BoxControls(photo: photo, onBox: onBox)
                }
            }
            Button { choosing = true } label: {
                let title: LocalizedStringKey = preparing ? "Preparing…" : photo == nil ? "Take or choose" : "Change"
                // Beside an icon, a title that wraps in a list loses letters.
                if typeSize.isAccessibilitySize {
                    Text(title).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
                } else {
                    Label(title, systemImage: "camera")
                }
            }
            .buttonStyle(.bordered)
            .disabled(preparing)
            .accessibilityIdentifier("pose-\(pose.rawValue)")
        }
        .padding(.vertical, 4)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        .confirmationDialog(pose.title, isPresented: $choosing) {
            Button("Photo Library") { browsing = true }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take Photo") { shooting = true }
            }
            if photo != nil {
                Button("Remove Photo", role: .destructive) { onPhoto(nil) }
            }
        }
        .photosPicker(isPresented: $browsing, selection: $picked, matching: .images)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task { await read(item) }
        }
        .fullScreenCover(isPresented: $shooting) {
            CameraCapture { image in
                shooting = false
                guard let image else { return }
                preparing = true
                Task { await keep(ImportFile.photo(image, name: pose.rawValue, longestSide: CheckPhoto.keepSide)) }
            }
            .ignoresSafeArea()
        }
    }

    private func read(_ item: PhotosPickerItem) async {
        defer { picked = nil }
        preparing = true
        let data = try? await item.loadTransferable(type: Data.self)
        guard let data else { return await keep(nil) }
        await keep(ImportFile.photo(data: data, name: pose.rawValue, longestSide: CheckPhoto.keepSide))
    }

    private func keep(_ file: ImportFile?) async {
        defer { preparing = false }
        guard let file, let photo = await CheckPhoto.make(from: file) else {
            return onError(String(localized: "That photo couldn't be read."))
        }
        onPhoto(photo)
    }
}

/// The photo with the box over the face. Held, the box moves under a finger;
/// the copy that is sent has the same box painted in. Covered whenever the app is
/// not in front, so the app switcher never shows it.
private struct MaskedPhoto: View {
    let photo: CheckPhoto
    let hidesFace: Bool
    let onBox: (FaceBox) -> Void
    @Environment(\.scenePhase) private var scenePhase
    /// Where the box was when it was picked up; nil while nobody holds it.
    @State private var held: FaceBox?

    var body: some View {
        Image(uiImage: photo.image)
            .resizable()
            .scaledToFit()
            .opacity(scenePhase == .active ? 1 : 0)
            .overlay {
                if hidesFace {
                    GeometryReader { proxy in
                        let rect = photo.box.rect(in: proxy.size)
                        Rectangle()
                            .fill(Color(uiColor: .darkGray))
                            .overlay(Rectangle().strokeBorder(
                                held == nil ? Color(.systemBackground) : NorthColor.primary, lineWidth: held == nil ? 2 : 4
                            ))
                            .frame(width: rect.width, height: rect.height)
                            .contentShape(.rect.inset(by: -12))
                            .accessibilityElement()
                            .accessibilityLabel("Box that hides your face")
                            .accessibilityIdentifier("face-box")
                            .position(x: rect.midX, y: rect.midY)
                            .gesture(drag(in: proxy.size))
                    }
                }
            }
            .background(NorthColor.surface)
            .clipShape(.rect(cornerRadius: NorthRadius.small))
            .frame(maxHeight: 360)
            .frame(maxWidth: .infinity)
            // A new photo or a turned phone: what was picked up is not there now.
            .onChange(of: photo.id) { held = nil }
            .onGeometryChange(for: CGSize.self, of: \.size) { _ in held = nil }
            .sensoryFeedback(trigger: held != nil) { _, isHeld in isHeld ? .impact : nil }
    }

    private func drag(in size: CGSize) -> HoldToDrag {
        HoldToDrag { held = photo.box } onMove: { moved in
            guard let held else { return }
            onBox(held.moved(x: moved.width / size.width, y: moved.height / size.height))
        } onEnd: { held = nil }
    }
}

/// A drag that starts after a short hold. A swipe that starts on the box has
/// to scroll the page, not slide the box off the face. UIKit's recognizer,
/// because SwiftUI's long press followed by a drag keeps the list from
/// scrolling.
private struct HoldToDrag: UIGestureRecognizerRepresentable {
    let onStart: () -> Void
    let onMove: (CGSize) -> Void
    let onEnd: () -> Void

    final class Coordinator {
        var start = CGPoint.zero
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = 0.25
        return press
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let point = context.converter.location(in: .global)
        switch recognizer.state {
        case .began:
            context.coordinator.start = point
            onStart()
        case .changed:
            let start = context.coordinator.start
            onMove(CGSize(width: point.x - start.x, height: point.y - start.y))
        case .ended, .cancelled, .failed:
            onEnd()
        default:
            break
        }
    }
}

/// The box without dragging: size, and every direction as an action for
/// VoiceOver, Switch Control and Voice Control.
private struct BoxControls: View {
    let photo: CheckPhoto
    let onBox: (FaceBox) -> Void

    private static let step = 0.04

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !photo.foundFace {
                Label("No face was found. Check that the box covers yours.", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("progress-no-face")
            }
            Text("Hold the box to move it.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                button("Smaller box", "minus") { $0.scaled(by: 1 / 1.15) }
                button("Bigger box", "plus") { $0.scaled(by: 1.15) }
                Menu {
                    Button("Up", systemImage: "arrow.up") { onBox(photo.box.moved(x: 0, y: -Self.step)) }
                    Button("Down", systemImage: "arrow.down") { onBox(photo.box.moved(x: 0, y: Self.step)) }
                    Button("Left", systemImage: "arrow.left") { onBox(photo.box.moved(x: -Self.step, y: 0)) }
                    Button("Right", systemImage: "arrow.right") { onBox(photo.box.moved(x: Self.step, y: 0)) }
                } label: {
                    Label("Move box", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .menuActionDismissBehavior(.disabled)
            }
            .buttonStyle(.borderless)
        }
    }

    private func button(
        _ title: LocalizedStringKey, _ symbol: String, _ change: @escaping (FaceBox) -> FaceBox
    ) -> some View {
        Button { onBox(change(photo.box)) } label: {
            Label(title, systemImage: symbol).labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
        }
    }
}
