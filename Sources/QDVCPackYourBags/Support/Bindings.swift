import PackYourBagsCore
import SwiftUI

extension Binding where Value: Equatable {
    /// Ignores writes of an unchanged value. AppKit-backed controls write their current value back,
    /// and with a document binding each write marks the document edited and adds an undo step
    /// (see "Bindings that write back unchanged values" in QDVC Cursed Knowledge).
    func guarded() -> Binding<Value> {
        Binding(get: { self.wrappedValue }, set: { new in
            if new != self.wrappedValue { self.wrappedValue = new }
        })
    }
}

extension Binding where Value == Trip {
    /// A binding to one object, or nil if it's gone.
    func object(_ id: UUID) -> Binding<PackObject>? {
        guard let current = wrappedValue.object(id) else { return nil }
        return Binding<PackObject>(
            get: { self.wrappedValue.object(id) ?? current },
            set: { new in
                guard let i = self.wrappedValue.index(of: id), self.wrappedValue.objects[i] != new else { return }
                self.wrappedValue.objects[i] = new
            })
    }
}

extension Binding where Value: Equatable {
    /// A non-optional view of an optional, using `fallback` when nil; writing the fallback stores nil.
    init(_ source: Binding<Value?>, default fallback: Value) {
        self.init(get: { source.wrappedValue ?? fallback }, set: { new in
            let stored: Value? = new == fallback ? nil : new
            if stored != source.wrappedValue { source.wrappedValue = stored }
        })
    }
}

/// A text field that only writes when editing ends (Return or leaving the field), so a name
/// typed letter by letter is one undo step and the 3D scene doesn't rebuild on every key.
struct CommitTextField: View {
    let title: String
    @Binding var text: String
    var prompt: String? = nil
    var vertical = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(title, text: $draft, prompt: prompt.map { Text($0) }, axis: vertical ? .vertical : .horizontal)
            .lineLimit(vertical ? 3...8 : 1...1)
            .focused($focused)
            .onAppear { draft = text }
            .onChange(of: text) { _, new in if !focused { draft = new } }
            .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
            .onSubmit { commit() }
    }

    private func commit() {
        if draft != text { text = draft }
    }
}

/// A field for a weight in the trip's unit ("12.4", "850 g"). Empty means "use the estimate".
struct WeightField: View {
    let title: String
    @Binding var grams: Int?
    let unit: WeightUnit
    var placeholderGrams: Int? = nil
    @State private var draft = ""
    @State private var invalid = false
    @FocusState private var focused: Bool

    var body: some View {
        TextField(title, text: $draft,
                  prompt: placeholderGrams.map { Text(WeightFormat.string(grams: $0, unit: unit)) })
            .focused($focused)
            .foregroundStyle(invalid ? Color.red : Color.primary)
            .onAppear { draft = display(grams) }
            .onChange(of: grams) { _, new in if !focused { draft = display(new) } }
            .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
            .onSubmit { commit() }
            .help("Type a weight, such as 12.4, 850 g or 2 lb. Leave it empty to use the estimate.")
    }

    private func display(_ g: Int?) -> String {
        g.map { WeightFormat.string(grams: $0, unit: unit) } ?? ""
    }

    private func commit() {
        let trimmed = draft.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            invalid = false
            if grams != nil { grams = nil }
            return
        }
        guard let parsed = WeightFormat.parse(trimmed, defaultUnit: unit) else {
            invalid = true
            return
        }
        invalid = false
        if parsed != grams { grams = parsed }
        draft = display(parsed)
    }
}

/// A whole-number field that writes on commit; empty stores nil.
struct OptionalIntField: View {
    let title: String
    @Binding var value: Int?
    var suffix: String = ""
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 4) {
            TextField(title, text: $draft)
                .focused($focused)
                .onAppear { draft = value.map { String($0) } ?? "" }
                .onChange(of: value) { _, new in if !focused { draft = new.map { String($0) } ?? "" } }
                .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
                .onSubmit { commit() }
            if !suffix.isEmpty { Text(suffix).foregroundStyle(.secondary) }
        }
    }

    private func commit() {
        let digits = draft.filter(\.isNumber)
        let parsed = digits.isEmpty ? nil : Int(digits)
        if parsed != value { value = parsed }
        draft = parsed.map { String($0) } ?? ""
    }
}

/// An optional measurement in centimetres, written on commit.
struct OptionalDoubleField: View {
    let title: String
    @Binding var value: Double?
    var suffix: String = "cm"
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 4) {
            TextField(title, text: $draft)
                .focused($focused)
                .onAppear { draft = format(value) }
                .onChange(of: value) { _, new in if !focused { draft = format(new) } }
                .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
                .onSubmit { commit() }
            Text(suffix).foregroundStyle(.secondary)
        }
    }

    private func format(_ v: Double?) -> String {
        guard let v else { return "" }
        return v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }

    private func commit() {
        let cleaned = draft.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        let parsed = cleaned.isEmpty ? nil : Double(cleaned).flatMap { $0 > 0 ? $0 : nil }
        if parsed != value { value = parsed }
        draft = format(parsed)
    }
}

/// A binding to one element of an array, found by ID each time, so it stays safe after the
/// element is removed (unlike `ForEach($array)`, whose element bindings can outlive their index).
func elementBinding<E: Identifiable & Equatable>(_ array: Binding<[E]>, id: E.ID) -> Binding<E>? {
    guard let current = array.wrappedValue.first(where: { $0.id == id }) else { return nil }
    return Binding(get: { array.wrappedValue.first(where: { $0.id == id }) ?? current }, set: { new in
        guard let i = array.wrappedValue.firstIndex(where: { $0.id == id }), array.wrappedValue[i] != new else { return }
        array.wrappedValue[i] = new
    })
}
