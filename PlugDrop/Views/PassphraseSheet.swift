import SwiftUI

/// Pide la contraseña de una clave SSH. Se cierra sola cuando la contraseña es correcta.
struct PassphraseSheet: View {
    @Environment(AppModel.self) private var model
    let question: AppModel.PassphraseQuestion

    @State private var passphrase = ""
    @State private var remember = false
    @State private var error: String?
    @State private var checking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Contraseña de la clave SSH").font(.headline)
            Text("La clave «\(question.keyName)» está protegida. Su contraseña no se envía al servidor.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            SecureField("Contraseña", text: $passphrase)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .disabled(checking)
            if question.canRemember {
                Toggle("Recordar en el llavero", isOn: $remember)
            }
            if let error {
                Text(error).foregroundStyle(.red).font(.callout)
            }
            HStack {
                if checking { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancelar", role: .cancel) { model.cancelPassphrase() }
                    .keyboardShortcut(.cancelAction)
                Button("Continuar", action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(passphrase.isEmpty || checking)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private func submit() {
        checking = true
        error = nil
        Task {
            error = await model.submitPassphrase(passphrase, for: question, remember: remember)
            checking = false
        }
    }
}
