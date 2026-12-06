import PhotosUI
import ScoreCore
import SwiftUI
import UIKit

/// Circular renderer for a participant avatar. A missing or unreadable local
/// asset falls back to the participant's first character, never to a synthetic
/// image source.
struct ParticipantAvatarCircle: View {
    var avatar: AvatarRef?
    var name: String
    var isTeam: Bool = false
    var size: CGFloat = 30

    @State private var store = LocalAvatarStore.shared

    var body: some View {
        Group {
            if let image = store.image(for: avatar) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.white.opacity(0.55), lineWidth: 0.6))
        .accessibilityHidden(true)
    }

    private var fallback: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.18))
            if let initial {
                Text(initial)
                    .font(.system(size: size * 0.46, weight: .bold))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            } else {
                Image(systemName: isTeam ? "person.2.fill" : "person.fill")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
    }

    private var initial: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first, !first.isWhitespace else { return nil }
        return String(first).uppercased()
    }
}

/// Name row that only reserves avatar space when at least one participant in
/// the match has an avatar. A participant without one gets the same-size
/// initial circle, keeping the two sides symmetrical.
struct ParticipantAvatarNameRow: View {
    var names: [String]
    var avatars: [AvatarRef?]
    var anyAvatar: Bool
    var isTeam: Bool = false
    var font: Font
    var color: Color
    var diameter: CGFloat = 30
    var spacing: CGFloat = 6
    var lineLimit: Int = 1
    var minimumScaleFactor: CGFloat = 0.6
    var accessibilityIdentifier: String?

    var body: some View {
        Group {
            if anyAvatar {
                if entries.count > 1 {
                    VStack(spacing: 2) {
                        ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                            HStack(spacing: spacing) {
                                ParticipantAvatarCircle(avatar: entry.avatar, name: entry.name, isTeam: isTeam, size: diameter)
                                nameText(entry.name)
                            }
                        }
                    }
                } else if let entry = entries.first {
                    HStack(spacing: spacing) {
                        ParticipantAvatarCircle(avatar: entry.avatar, name: entry.name, isTeam: isTeam, size: diameter)
                        nameText(entry.name)
                    }
                }
            } else {
                Text(names.first ?? "")
                    .font(font)
                    .foregroundStyle(color)
                    .lineLimit(lineLimit)
                    .minimumScaleFactor(minimumScaleFactor)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(names.joined(separator: " / "))
        .accessibilityIdentifier(accessibilityIdentifier ?? "")
    }

    private func nameText(_ value: String) -> some View {
        Text(value)
            .font(font)
            .foregroundStyle(color)
            .lineLimit(lineLimit)
            .minimumScaleFactor(minimumScaleFactor)
    }

    private var entries: [(name: String, avatar: AvatarRef?)] {
        names.enumerated().map { index, name in
            (name, index < avatars.count ? avatars[index] : nil)
        }
    }
}

/// Scheme-B slot used by Setup, Common Names and in-match rename: silhouette
/// plus a small green plus when empty, the current image when set.
struct ParticipantAvatarSlot: View {
    @Binding var avatar: AvatarRef?
    var name: String
    var isTeam: Bool = false
    var isReadOnly: Bool = false
    var size: CGFloat = 30
    var onChange: ((AvatarRef?) -> Void)?

    @State private var showLibraryPicker = false
    @State private var showCameraPicker = false
    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var cropItem: AvatarCropItem?
    @State private var previewItem: AvatarPreviewItem?
    @State private var saveFailed = false

    private var cameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    var body: some View {
        if isReadOnly {
            slot
        } else {
            editor
        }
    }

    private var editor: some View {
        Menu {
            if avatar != nil {
                Button {
                    previewItem = AvatarPreviewItem(avatar: avatar, name: name, isTeam: isTeam)
                } label: {
                    Label(NSLocalizedString("me_profile_avatar_source_title", value: "修改头像", comment: ""), systemImage: "eye")
                }
            }
            if cameraAvailable {
                Button {
                    showCameraPicker = true
                } label: {
                    Label(NSLocalizedString("me_profile_avatar_source_camera", value: "拍照", comment: ""), systemImage: "camera")
                }
            }
            Button {
                showLibraryPicker = true
            } label: {
                Label(NSLocalizedString("me_profile_avatar_source_library", value: "从相册选择", comment: ""), systemImage: "photo")
            }
            if avatar != nil {
                Button(role: .destructive) {
                    update(nil)
                } label: {
                    Label(NSLocalizedString("clear", value: "清除", comment: ""), systemImage: "trash")
                }
            }
        } label: {
            slot
        }
        .menuIndicator(.hidden)
        .accessibilityLabel(NSLocalizedString("me_profile_avatar_source_title", value: "修改头像", comment: ""))
        .accessibilityValue(avatar == nil ? NSLocalizedString("common_names_empty", value: "未设置", comment: "") : name)
        .accessibilityIdentifier("participant_avatar_slot")
        .photosPicker(
            isPresented: $showLibraryPicker,
            selection: $pickedItems,
            maxSelectionCount: 1,
            matching: .images,
            photoLibrary: .shared()
        )
        .onChange(of: pickedItems) { _, items in
            defer { pickedItems = [] }
            guard let item = items.last else { return }
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else { return }
                cropItem = AvatarCropItem(image: image)
            }
        }
        .fullScreenCover(isPresented: $showCameraPicker) {
            CameraImagePicker { image in
                cropItem = AvatarCropItem(image: image)
            }
        }
        .sheet(item: $cropItem) { item in
            AvatarCropView(
                source: item.image,
                onCancel: { cropItem = nil },
                onConfirm: { cropped in
                    if let ref = LocalAvatarStore.shared.save(cropped) {
                        cropItem = nil
                        update(ref)
                    } else {
                        saveFailed = true
                    }
                }
            )
            .presentationDetents([.large])
            .presentationBackground(Color.black)
            .presentationDragIndicator(.hidden)
        }
        .sheet(item: $previewItem) { item in
            ParticipantAvatarPreviewSheet(item: item)
                .presentationDetents([.medium])
        }
        .alert(NSLocalizedString("scoreboard_save_failed", value: "保存失败", comment: ""), isPresented: $saveFailed) {
            Button(NSLocalizedString("done", value: "好", comment: ""), role: .cancel) {}
        }
    }

    private var slot: some View {
        ZStack(alignment: .bottomTrailing) {
            if let avatar, LocalAvatarStore.shared.image(for: avatar) != nil {
                ParticipantAvatarCircle(avatar: avatar, name: name, isTeam: isTeam, size: size)
            } else {
                ZStack {
                    Circle().fill(Color.gray.opacity(0.18))
                    Image(systemName: isTeam ? "person.2.fill" : "person.fill")
                        .font(.system(size: size * 0.42, weight: .medium))
                        .foregroundStyle(Color.gray.opacity(0.8))
                }
                .frame(width: size, height: size)
            }
            if !isReadOnly {
                ZStack {
                    Circle().fill(Theme.primary)
                    Image(systemName: "plus")
                        .font(.system(size: size * 0.24, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: size * 0.42, height: size * 0.42)
                .overlay(Circle().stroke(Color.white, lineWidth: 1))
                .offset(x: 2, y: 2)
            }
        }
        .frame(width: max(40, size), height: 48)
        .contentShape(Rectangle())
    }

    private func update(_ ref: AvatarRef?) {
        avatar = ref
        onChange?(ref)
    }
}

private struct AvatarPreviewItem: Identifiable {
    let id = UUID()
    let avatar: AvatarRef?
    let name: String
    let isTeam: Bool
}

private struct ParticipantAvatarPreviewSheet: View {
    let item: AvatarPreviewItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ParticipantAvatarCircle(avatar: item.avatar, name: item.name, isTeam: item.isTeam, size: 220)
                Text(item.name)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.top, 24)
            .frame(maxWidth: .infinity)
            .background(Theme.dialogSurfaceBackground)
            .navigationTitle(NSLocalizedString("me_profile_avatar_source_title", value: "修改头像", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ModalCloseButton { dismiss() }
                }
            }
        }
    }
}
