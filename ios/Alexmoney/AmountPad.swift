import AlexmoneyCore
import SwiftUI

/// O valor que está sendo digitado em um pote, direto na tela do mês.
struct QuickEdit: Equatable {
    var key: String
    var month: String
    var text = ""                    // conta digitada, com + - * /

    /// Tira o que ficou pela metade no fim: "100+" vale 100.
    private var clean: String {
        var s = text
        while let c = s.last, "+-*/,".contains(c) { s.removeLast() }
        return s
    }
    /// O novo valor distribuído. Sem nada digitado, continua o atual; nulo se a conta não fecha.
    func result(from current: Int) -> Int? { clean.isEmpty ? current : Engine.mathAmount(clean, current: current) }

    @MainActor func save(in model: AppModel) {
        let current = model.budget.assigned[month]?[key] ?? 0
        guard let v = result(from: current) else { model.toast = .init(text: "Não entendi esse valor"); return }
        if v != current { model.change("\(model.potName(key)): \(reais(v))") { $0.assign(month, key, v) } }
    }

    mutating func type(_ k: String) {
        if k == "<" { _ = text.popLast(); return }
        let last = text.last.map(String.init) ?? "", isSign = "+-*/".contains(k)
        if isSign {
            if text.isEmpty && (k == "*" || k == "/") { return }        // só + e - partem do valor atual
            while let c = text.last, "+-*/,".contains(c) { text.removeLast() }
            if text.isEmpty && (k == "*" || k == "/") { return }
        }
        if k == "," {
            let number = text.split(whereSeparator: { "+-*/".contains($0) }).last ?? ""
            if !last.isEmpty && !"+-*/".contains(last) && number.contains(",") { return }
            if last.isEmpty || "+-*/".contains(last) { text += "0" }
        }
        if text.count < 24 { text += k }
    }
}

/// Teclado com conta, na parte de baixo da tela: completar, mover e abrir o pote ficam à mão.
struct AmountPad: View {
    @Environment(AppModel.self) private var model
    @Binding var edit: QuickEdit
    var done: () -> Void
    var open: (Sheet) -> Void

    private let keys = [["7", "8", "9", "/"], ["4", "5", "6", "*"], ["1", "2", "3", "-"], [",", "0", "<", "+"]]

    var body: some View {
        let env = model.envelope(edit.key), value = edit.result(from: env.assigned), change = (value ?? env.assigned) - env.assigned
        let left = model.lack(edit.key) - change, free = model.free - change
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.potName(edit.key)).font(.subheadline.weight(.semibold))
                    Text(free < 0 ? "Passa do livre em \(num(-free))" : "Disponível \(num(env.avail + change)), livre \(num(free))")
                        .font(.footnote).foregroundStyle(free < 0 ? Color.miss : Color.soft)
                }
                .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
                display(env.assigned, value)
            }
            .monospacedDigit()
            HStack(spacing: 8) {
                action(left > 0 ? "Completar +\(num(left))" : "Completo", "bolt.fill", wide: true) { complete(env.assigned + model.lack(edit.key)) }.disabled(left <= 0)
                action("Mover", "arrow.right") { open(.move(edit.key)) }
                action("Detalhes", "ellipsis") { open(.pot(edit.key)) }
            }
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(keys, id: \.self) { row in
                    GridRow { ForEach(row, id: \.self) { key($0) } }
                }
            }
            Button(action: done) { Text("Pronto").fontWeight(.bold).frame(maxWidth: .infinity, minHeight: 34) }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(Color.act).foregroundStyle(Color.onAct)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Color.card, ignoresSafeAreaEdges: .bottom)
        .overlay(alignment: .top) { Divider() }
        .onGeometryChange(for: Double.self) { Double($0.size.height) } action: { model.toastBottom = $0 + 12 }
        .sensoryFeedback(.selection, trigger: edit.text)
    }

    private func display(_ current: Int, _ value: Int?) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(edit.text.isEmpty ? num(current) : pretty(edit.text)).font(.title2.weight(.bold))
                .foregroundStyle(edit.text.isEmpty ? Color.soft : Color.primary)
            if edit.text.contains(where: { "+-*/".contains($0) }) {
                Text(value.map { "= \(num($0))" } ?? "Conta inválida").font(.footnote).foregroundStyle(value == nil ? Color.miss : Color.soft)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Distribuído: \(value.map(reais) ?? "conta inválida")")
    }
    private func pretty(_ s: String) -> String {
        s.replacingOccurrences(of: "*", with: " × ").replacingOccurrences(of: "/", with: " ÷ ").replacingOccurrences(of: "+", with: " + ").replacingOccurrences(of: "-", with: " − ")
    }

    private func complete(_ total: Int) {
        edit.text = ""
        model.change("\(model.potName(edit.key)): \(reais(total))") { $0.assign(edit.month, edit.key, total) }
    }

    private func action(_ title: String, _ symbol: String, wide: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Label(title, systemImage: symbol).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, wide ? 6 : 12).frame(maxWidth: wide ? .infinity : nil, minHeight: 44).background(Color.act.opacity(0.1), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain).foregroundStyle(Color.act).layoutPriority(wide ? 0 : 1)
    }

    private func key(_ k: String) -> some View {
        let sign = "+-*/<".contains(k)
        return Button { edit.type(k) } label: {
            Group {
                switch k {
                case "/": Image(systemName: "divide")
                case "*": Image(systemName: "multiply")
                case "-": Image(systemName: "minus")
                case "+": Image(systemName: "plus")
                case "<": Image(systemName: "delete.left")
                default: Text(k)
                }
            }
            .font(.title2.weight(.medium)).foregroundStyle(sign ? Color.act : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 46).background(Color.page, in: .rect(cornerRadius: 12)).contentShape(.rect)
        }
        .buttonStyle(.plain).buttonRepeatBehavior(k == "<" ? .enabled : .disabled)
        .accessibilityLabel(["/": "dividir", "*": "vezes", "-": "menos", "+": "mais", "<": "apagar", ",": "vírgula"][k] ?? k)
    }
}
