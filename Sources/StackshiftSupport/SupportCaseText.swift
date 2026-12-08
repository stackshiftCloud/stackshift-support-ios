struct SupportCaseCopy {
  let locale: SupportLocale
  func text(_ key: SupportCaseText) -> String { locale.pick(key.text) }
  func state(_ value: String) -> String { text(SupportCaseText(state: value)) }
  func engineering(_ value: String?) -> String? { SupportCaseText(engineering: value).map(text) }
}
enum SupportCaseText: CaseIterable {
  case title, active, waitingForCustomer, waitingForApproval, waitingForExternalResult
  case humanOwned, completed, failed, cancelled, engineeringPreparing
  case engineeringEngineering, engineeringWaitingDeployment, engineeringVerified, engineeringFailed, engineeringCancelled
  case confirm, pending, confirmed, error, reload
  case expires, expired
  init(state: String) {
    switch state {
    case "waiting_for_customer": self = .waitingForCustomer
    case "waiting_for_approval": self = .waitingForApproval
    case "waiting_for_external_result": self = .waitingForExternalResult
    case "human_owned": self = .humanOwned
    case "completed": self = .completed
    case "failed": self = .failed
    case "cancelled": self = .cancelled
    default: self = .active
    }
  }
  init?(engineering: String?) {
    switch engineering {
    case "preparing": self = .engineeringPreparing
    case "engineering": self = .engineeringEngineering
    case "waiting_deployment": self = .engineeringWaitingDeployment
    case "verified": self = .engineeringVerified
    case "failed": self = .engineeringFailed
    case "cancelled": self = .engineeringCancelled
    default: return nil
    }
  }
  var text: SupportText {
    switch self {
    case .title: ("Resolution progress", "Suivi de résolution", "How your request dey go")
    case .active: ("Working on your request", "Traitement de votre demande", "We dey work on your request")
    case .waitingForCustomer: ("Waiting for your reply", "En attente de votre réponse", "We dey wait for your reply")
    case .waitingForApproval: ("Waiting for approval", "En attente d’approbation", "We dey wait for approval")
    case .waitingForExternalResult: ("Checking the result", "Vérification du résultat", "We dey check the result")
    case .humanOwned: ("With the support team", "Transmis à l’équipe", "Support team dey handle am")
    case .completed: ("Resolution verified", "Résolution vérifiée", "We don confirm say e don work")
    case .failed: ("Needs attention", "Intervention nécessaire", "Our team need to check am")
    case .cancelled: ("Cancelled", "Annulée", "We don cancel am")
    case .engineeringPreparing: ("Preparing an engineering investigation", "Préparation d’une investigation technique", "Our engineers dey prepare to check am")
    case .engineeringEngineering: ("Engineering investigation in progress", "Investigation technique en cours", "Our engineers dey check am")
    case .engineeringWaitingDeployment: ("Fix awaiting release and verification", "Correction en attente de livraison et de vérification", "The fix dey wait to go live, then we go confirm am")
    case .engineeringVerified: ("Released fix verified", "Correction livrée et vérifiée", "The fix don go live and we don confirm am")
    case .engineeringFailed: ("Engineering investigation needs attention", "L’investigation technique nécessite une intervention", "Our engineers need to look into am again")
    case .engineeringCancelled: ("Engineering investigation cancelled", "Investigation technique annulée", "We don stop the engineering check")
    case .confirm: ("Confirm this action", "Confirmer cette action", "Confirm am")
    case .pending: ("Confirming…", "Confirmation…", "E dey confirm…")
    case .confirmed: ("Confirmed. We are still checking the result.", "Confirmé. Le résultat est encore en cours de vérification.", "E don confirm. We still dey check the result.")
    case .error: ("Could not update progress. Reload before confirming.", "Impossible d’actualiser le suivi. Rechargez avant de confirmer.", "We no fit update progress. Load am again before you confirm.")
    case .reload: ("Reload progress", "Recharger le suivi", "Load am again")
    case .expires: ("Expires", "Expire le", "E go expire")
    case .expired: ("This confirmation expired. Reload progress.", "Cette confirmation a expiré. Rechargez le suivi.", "This confirmation don expire. Load am again.")
    }
  }
}
