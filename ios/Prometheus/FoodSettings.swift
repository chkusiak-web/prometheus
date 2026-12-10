import SwiftUI

/// Settings › Food search: an optional USDA FoodData Central API key, kept in the Keychain.
struct FoodSettings: View {
    @State private var key = ""
    @State private var saved = false
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PSectionLabel(text: "Food search")
            Text("Online search uses USDA FoodData Central and Open Food Facts. USDA's shared demo key runs out quickly; a free key of your own keeps it working.")
                .font(.prometheusCaption).foregroundStyle(Palette.muted)
            HStack(spacing: 8) {
                SecureField(saved ? "Your key is saved" : "USDA API key", text: $key)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.password)
                    .font(.prometheusSmall).padding(.horizontal, 10).frame(minHeight: 44)
                    .background(Palette.paper.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                Button(key.isEmpty && saved ? "Remove" : "Save") {
                    if key.isEmpty { FoodAPIKey.remove(); saved = false; note = "Using the demo key." }
                    else if FoodAPIKey.save(key) { saved = true; key = ""; note = "Saved on this iPhone only." }
                    else { note = "Couldn't save the key." }
                }
                .font(.prometheusSmallSemibold).frame(minHeight: 44)
                .disabled(key.isEmpty && !saved)
            }
            Link("Get a free key from api.data.gov", destination: URL(string: "https://fdc.nal.usda.gov/api-key-signup")!)
                .font(.prometheusCaption).foregroundStyle(Palette.ember)
            if let note { Text(note).font(.prometheusCaption).foregroundStyle(Palette.muted) }
        }
        .padding(.vertical, 6)
        .onAppear { saved = FoodAPIKey.current != nil }
    }
}
