import SwiftUI

struct SupportCaseView: View {
  @ObservedObject var store: SupportMessengerStore
  let conversationID: String
  let locale: SupportLocale
  var body: some View {
    let room = store.rooms[conversationID] ?? SupportRoom()
    let copy = SupportCaseCopy(locale: locale)
    let standard = SupportCopy(locale: locale)
    if room.caseStatus?.currentCase != nil || room.caseError || room.caseLoading {
      VStack(alignment: .leading, spacing: SupportStyle.spacing) {
        Text(copy.text(.title)).font(.headline)
        if room.caseLoading { ProgressView(standard(.loading)) }
        if let value = room.caseStatus?.currentCase {
          Text(copy.state(value.state)).font(.body)
          if let engineering = copy.engineering(value.engineeringStatus) {
            Text(engineering).font(.body)
          }
          ForEach(Array(value.questions.enumerated()), id: \.offset) { _, question in
            Text(question.prompt[locale.rawValue] ?? question.prompt["en"] ?? "").font(.body)
          }
        }
        if room.caseConfirmed { Text(copy.text(.confirmed)).font(.callout) }
        if room.caseError || room.caseStatus?.confirmations.contains(where: { $0.expired }) == true
        {
          if room.caseError { Text(copy.text(.error)).font(.callout) }
          Button(copy.text(.reload)) { Task { await store.refreshCase(conversationID) } }
            .frame(minHeight: SupportStyle.control)
        }
        ForEach(room.caseStatus?.confirmations ?? []) { confirmation in
          VStack(alignment: .leading, spacing: SupportStyle.compact) {
            Text(confirmation.operation).font(.headline).textSelection(.enabled)
            ForEach(confirmation.arguments.keys.sorted(), id: \.self) { key in
              Text("\(key): \(confirmation.arguments[key]!.display)").font(.body).textSelection(
                .enabled)
            }
            Text("\(copy.text(.expires)): \(standard.timestamp(confirmation.expiresAt))")
              .font(.caption).foregroundStyle(.secondary)
            if confirmation.expired { Text(copy.text(.expired)).font(.callout) }
            Button(copy.text(room.casePending == confirmation.id ? .pending : .confirm)) {
              Task { await store.confirmCase(conversationID, confirmation) }
            }
            .frame(minHeight: SupportStyle.control)
            .disabled(
              room.casePending != nil || room.caseError || room.caseLoading || confirmation.expired)
          }
        }
      }.padding(.vertical, SupportStyle.compact)
    }
  }
}
