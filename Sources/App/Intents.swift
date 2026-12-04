import AppIntents

struct OpenNotasIntent: AppIntent {
    static var title: LocalizedStringResource = "Abrir Notas"
    static var description = IntentDescription("Abre la app Notas.")
    static var openAppWhenRun: Bool = true
    func perform() async throws -> some IntentResult { .result() }
}

struct WriteNoteIntent: AppIntent {
    static var title: LocalizedStringResource = "Escribir nota"
    static var description = IntentDescription("Abre Notas con el cuadro de texto listo para escribir.")
    static var openAppWhenRun: Bool = true
    func perform() async throws -> some IntentResult {
        Shared.addInbox(text: nil, imageJPEG: nil, focus: true, allowLocalFallback: true)
        return .result()
    }
}

struct AddNoteIntent: AppIntent {
    static var title: LocalizedStringResource = "Añadir nota"
    static var description = IntentDescription("Dicta o escribe algo y la IA lo coloca en tus notas.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Texto", requestValueDialog: "¿Qué quieres añadir?")
    var texto: String

    func perform() async throws -> some IntentResult {
        Shared.addInbox(text: texto, imageJPEG: nil, focus: false, allowLocalFallback: true)
        return .result()
    }
}

struct NotasShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddNoteIntent(),
                    phrases: ["Añadir nota en \(.applicationName)", "Añade una nota en \(.applicationName)"],
                    shortTitle: "Añadir nota", systemImageName: "plus.circle")
        AppShortcut(intent: WriteNoteIntent(),
                    phrases: ["Escribir nota en \(.applicationName)"],
                    shortTitle: "Escribir nota", systemImageName: "square.and.pencil")
        AppShortcut(intent: OpenNotasIntent(),
                    phrases: ["Abrir \(.applicationName)"],
                    shortTitle: "Abrir Notas", systemImageName: "note.text")
    }
}
