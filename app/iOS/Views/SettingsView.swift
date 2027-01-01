import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var lib: Library
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var theme = ThemeStore.shared
    @State private var link = ""
    @State private var key = ""
    @State private var checked = false        // "Save and refresh" finished: show what it found
    @State private var checking = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Colours") {
                    ForEach(Palette.all) { p in
                        Button {
                            Haptics.press(0.7)
                            withAnimation(.easeInOut(duration: 0.35)) { theme.palette = p }
                        } label: {
                            HStack(spacing: 12) {
                                HStack(spacing: -6) {
                                    ForEach([p.bg, p.deep, p.fill, p.accent, p.text], id: \.self) { c in
                                        Circle().fill(Color(hex: c)).frame(width: 22, height: 22)
                                            .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 1))
                                    }
                                }
                                Text(p.name).foregroundStyle(Theme.text)
                                Spacer()
                                if p == theme.palette {
                                    Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                        .transition(.scale.combined(with: .opacity))
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(p == theme.palette ? .isSelected : [])
                    }
                }

                Section {
                    Toggle("Download all recordings automatically", isOn: $lib.autoDownload)
                        .toggleStyle(SquashToggleStyle())
                } footer: {
                    Text(lib.autoDownload
                         ? "New recordings download by themselves when you open the app."
                         : "Pick recordings yourself with the arrow next to each one.")
                }

                Section {
                    LabeledContent("Recordings") {
                        Text("\(lib.downloadedCount) of \(lib.totalCount)")
                            .contentTransition(.numericText(value: Double(lib.downloadedCount)))
                            .animation(.smooth, value: lib.downloadedCount)
                    }
                    LabeledContent("Space used") {
                        Text(Fmt.bytes(lib.bytesOnPhone))
                            .contentTransition(.numericText(value: Double(lib.bytesOnPhone)))
                            .animation(.smooth, value: lib.bytesOnPhone)
                    }
                    HoldToConfirmButton(title: "Hold to remove all downloads") { lib.removeAll() }
                } header: {
                    Text("On this phone")
                } footer: {
                    Text("You can download them again any time.")
                }

                Section {
                    TextField("Google Drive folder link", text: $link, axis: .vertical)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("API key (optional)", text: $key)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button {
                        Haptics.press(0.6)
                        lib.folderID = DriveSource.folderID(fromLink: link)
                        lib.apiKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
                        checked = false
                        checking = true
                        Task {
                            await lib.refresh()
                            withAnimation(.easeInOut(duration: 0.25)) { checking = false; checked = true }
                        }
                    } label: {
                        HStack {
                            Text("Save and refresh")
                            Spacer()
                            if checking { ProgressView() }
                        }
                    }
                    .disabled(checking)
                    if checked {
                        let bad = lib.refreshFailed || !lib.isSetUp
                        Label(!lib.isSetUp ? "Paste the Google Drive folder link first."
                              : lib.refreshFailed ? (lib.lastError ?? "Couldn't reach Google Drive.")
                              : "Found \(lib.totalCount) recordings",
                              systemImage: bad ? "exclamationmark.circle" : "checkmark.circle")
                            .font(.footnote)
                            .foregroundStyle(bad ? Theme.danger : Theme.muted)
                            .transition(.opacity)
                    }
                } header: {
                    Text("Google Drive")
                } footer: {
                    Text("The folder that holds the usool, Tafsir and Hidayatn Nahv folders, shared as \"Anyone with the link\".")
                }

                Section("Online") {
                    Link(destination: Links.website) { Label("Class Recordings website", systemImage: "globe") }
                }

                Section {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { link = lib.folderID; key = lib.apiKey }
        }
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
    }
}
