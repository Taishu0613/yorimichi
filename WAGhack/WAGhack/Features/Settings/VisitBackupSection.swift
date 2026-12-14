import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct VisitBackupSection: View {
    @Environment(\.modelContext) private var context
    @State private var isBusy = false
    @State private var document: BackupDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var confirmation: VisitBackup.Preview?
    @State private var notice: Notice?

    var body: some View {
        Section {
            Button {
                prepareExport()
            } label: {
                Label("JSONを書き出す", systemImage: "square.and.arrow.up")
            }
            Button {
                importing = true
            } label: {
                Label("ファイルから復元", systemImage: "square.and.arrow.down")
            }
            if isBusy { ProgressView("処理中…") }
        } header: {
            PopSectionHeader(title: "訪問記録のバックアップ", marker: Pop.themeSoft)
        } footer: {
            Text("市区町村と都道府県の訪問記録を保存します。住所・座標・訪問日時を含むため、保存先と共有先にご注意ください。")
        }
        .disabled(isBusy)
        .fileExporter(isPresented: $exporting, document: document, contentTypes: [.json],
                      defaultFilename: "よりみち-訪問記録") { result in
            document = nil
            switch result {
            case .success: notice = Notice("書き出しました")
            case .failure(let error): report(error, restoring: false)
            }
        } onCancellation: {
            document = nil
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            inspect(result)
        }
        .sheet(item: $confirmation) { preview in
            NavigationStack {
                List {
                    Section("追加する訪問記録") {
                        LabeledContent("市区町村", value: "\(preview.placeCount)件")
                        LabeledContent("都道府県のみ", value: "\(preview.prefectureCount)件")
                    }
                    Section {
                        LabeledContent("既存・重複のためスキップ", value: "\(preview.skipped)件")
                    } footer: {
                        Text("この端末の記録は変更せず、未登録の記録だけを追加します。")
                    }
                }
                .navigationTitle("復元内容の確認")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("キャンセル") { confirmation = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("\(preview.count)件を追加") {
                            confirmation = nil
                            restore(preview)
                        }
                        .disabled(isBusy)
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .alert(item: $notice) { item in
            Alert(title: Text(item.title), message: Text(item.detail), dismissButton: .default(Text("OK")))
        }
    }

    private func prepareExport() {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                document = BackupDocument(data: try await VisitBackup.export(from: context.container))
                exporting = true
            } catch {
                report(error, restoring: false)
            }
        }
    }

    private func inspect(_ result: Result<URL, Error>) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                let preview = try await VisitBackup.preview(file: result.get(), in: context.container)
                if preview.count == 0 {
                    notice = Notice("追加できる記録はありません", "既存・重複のため\(preview.skipped)件をスキップしました。")
                } else {
                    confirmation = preview
                }
            } catch {
                report(error, restoring: true)
            }
        }
    }

    private func restore(_ preview: VisitBackup.Preview) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                let count = try await VisitBackup.restore(preview, in: context.container)
                notice = Notice("訪問記録を\(count)件追加しました")
            } catch {
                report(error, restoring: true)
            }
        }
    }

    private func report(_ error: Error, restoring: Bool) {
        if (error as? CocoaError)?.code == .userCancelled { return }
        let reason = (error as? VisitBackup.Failure)?.errorDescription ?? "ファイルの内容や空き容量を確認してください。"
        notice = restoring
            ? Notice("復元できませんでした", reason + "記録は変更していません。")
            : Notice("書き出せませんでした", reason)
    }

    private struct Notice: Identifiable {
        let id = UUID()
        let title: String
        let detail: String

        init(_ title: String, _ detail: String = "") {
            self.title = title
            self.detail = detail
        }
    }
}

private nonisolated struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else { throw VisitBackup.Failure.unsupported }
        data = contents
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
