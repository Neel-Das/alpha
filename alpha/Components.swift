import SwiftUI

/// Text field bound to a Double that tolerates in-progress input like "135."
struct DecimalField: View {
    var placeholder: String
    @Binding var value: Double
    @State private var text = ""

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.center)
            .onAppear {
                if value != 0 { text = fmtWeight(value) }
            }
            .onChange(of: text) { _, new in
                value = Double(new) ?? 0
            }
    }
}

/// Text field bound to an Int.
struct IntField: View {
    var placeholder: String
    @Binding var value: Int
    @State private var text = ""

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .onAppear {
                if value != 0 { text = String(value) }
            }
            .onChange(of: text) { _, new in
                value = Int(new) ?? 0
            }
    }
}

/// Optional RPE field: empty string means nil.
struct RPEField: View {
    @Binding var value: Double?
    @State private var text = ""

    var body: some View {
        TextField("-", text: $text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.center)
            .onAppear {
                if let v = value { text = fmtWeight(v) }
            }
            .onChange(of: text) { _, new in
                value = Double(new)
            }
    }
}
