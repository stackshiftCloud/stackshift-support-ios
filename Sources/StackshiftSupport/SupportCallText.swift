import Foundation

struct SupportCallCopy {
  let locale: SupportLocale
  func callAsFunction(_ key: SupportCallText, _ values: String...) -> String {
    var text = locale.pick(key.text)
    for value in values {
      guard let range = text.range(of: "%@") else { break }
      text.replaceSubrange(range, with: value)
    }
    return text
  }
  func duration(_ seconds: Int) -> String {
    let value = max(0, seconds)
    let minutes = value / 60
    return minutes > 0 ? "\(minutes) min \(value % 60) s" : "\(value % 60) s"
  }
  func ordinal(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .ordinal
    formatter.locale = Locale(identifier: locale == .pcm ? "en_NG" : locale.rawValue)
    return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
  }
  func wait(minutes: Int) -> String {
    let minutes = max(1, minutes)
    if minutes < 60 { return self(.waitMinutes, "\(minutes)") }
    let hours = max(1, Int((Double(minutes) / 60).rounded()))
    return hours == 1 ? self(.waitHour) : self(.waitHours, "\(hours)")
  }
  func clock(_ seconds: Int) -> String {
    let value = max(0, seconds)
    return String(format: "%02d:%02d", value / 60, value % 60)
  }
}

enum SupportCallText: CaseIterable {
  case startCall, callTitle, answeredByAI, answeredByTeam, openNow, micUse, notRecorded
  case recorded, recordedDetail, startVoice, keepChatting, chatInstead, continueLabel
  case connectingTo, connecting, audioOnly, yourMic, change, hearYou, sayHello
  case onCall, onCallWith, assistantName, speaking, teamName, fromAI, you, assistant
  case liveCaptions, captionsOn, captionsOff, mute, unmute, share, stopShare, sharing
  case shareDetail, shareNote, endCall, cancelCall, minimise, talkToPerson, typeInstead
  case bringingPerson, bringingDetail, reconnecting, networkChanged, attempt, stillOnLine
  case continueInChat, chatStays, stillThere, silenceDetail, stayOnCall
  case callEnded, endedWith, summary, summaryPending, readTranscript, transcript
  case notRecordedEnded, recordedEnded, didHelp, yes, no, thanks, backToChat
  case dropped, soFar, callAgain, nobodyFree, rangTeam, ringWhenFree, inLine, pickTime
  case slotsNote, noSlots, bookedAt, bookedAsap, meanwhile, cancelCallback
  case elsewhereTitle, elsewhereDetail, stayInChat, moveHere
  case closedTitle, closedHours, closedDetail, bookCall, chatNow, callsClosed
  case unavailableTitle, unavailableDetail, signInTitle, signInDetail
  case rateLimitedTitle, rateLimited, waitMinutes, waitHour, waitHours, micBlockedTitle, micBlockedDetail, openSettings
  case startFailed, tryAgain, returnToCall, tapToOpen, callInProgress, and, stillHere, reply, isOnConversation
  case speaker, mobileData, connectionLost, tryingFor, reminderEmail
}

extension SupportCallText {
  var text: SupportText {
    switch self {
    case .startCall: ("Start a call", "Démarrer un appel", "Start call")
    case .callTitle: ("Call %@", "Appeler %@", "Call %@ now")
    case .answeredByAI:
      (
        "%@’s AI assistant answers first. It can bring in a person from the team at any point.",
        "L’assistant IA de %@ répond en premier. Il peut faire venir une personne de l’équipe à tout moment.",
        "%@ AI assistant go answer first. E fit bring person from the team join anytime."
      )
    case .answeredByTeam:
      (
        "You’ll be connected to the team. If everyone is busy after %@ s, we’ll offer to call you back.",
        "Vous serez mis en relation avec l’équipe. Si tout le monde est occupé après %@ s, nous vous proposerons de vous rappeler.",
        "We go connect you to the team. If everybody busy after %@ s, we go offer to call you back."
      )
    case .openNow: ("Calls open now", "Appels ouverts", "Calls dey open now")
    case .micUse:
      (
        "Uses your microphone. Voice only, no camera.", "Utilise votre micro. Voix seulement, sans caméra.",
        "E go use your microphone. Na voice only, no camera."
      )
    case .notRecorded: ("Calls aren’t recorded", "Les appels ne sont pas enregistrés", "We no dey record calls")
    case .recorded: ("This call is recorded", "Cet appel est enregistré", "We dey record this call")
    case .recordedDetail:
      (
        "%@ records calls for quality. The recording is encrypted and kept %@ days. You’ll also hear this at the start of the call.",
        "%@ enregistre les appels pour la qualité. L’enregistrement est chiffré et conservé %@ jours. Vous l’entendrez aussi au début de l’appel.",
        "%@ dey record calls for quality. The recording dey locked and we go keep am %@ days. You go hear this one too when the call start."
      )
    case .startVoice: ("Start voice call", "Démarrer l’appel vocal", "Start the voice call")
    case .keepChatting: ("Keep chatting", "Continuer à discuter", "Continue to chat")
    case .chatInstead: ("Chat instead", "Discuter plutôt", "Chat am instead")
    case .continueLabel: ("Continue", "Continuer", "Go on")
    case .connectingTo: ("Connecting to %@", "Connexion à %@", "E dey connect to %@")
    case .connecting: ("Connecting", "Connexion", "E dey connect")
    case .audioOnly:
      (
        "Audio only to keep the call clear on slow networks.",
        "Audio seulement pour garder un appel clair sur les réseaux lents.",
        "Na audio only so the call go clear even when network slow."
      )
    case .yourMic: ("Your microphone", "Votre micro", "Your mic")
    case .change: ("Change", "Changer", "Change am")
    case .hearYou: ("We can hear you", "On vous entend", "We fit hear you")
    case .sayHello:
      ("Say something to test your microphone", "Dites quelque chose pour tester votre micro", "Talk small make we test your mic")
    case .onCall: ("On a call · %@", "En appel · %@", "On call · %@")
    case .onCallWith: ("On a call with %@", "En appel avec %@", "On call with %@")
    case .assistantName: ("%@’s AI assistant", "Assistant IA de %@", "%@ AI assistant")
    case .speaking: ("Speaking", "Parle", "E dey talk")
    case .teamName: ("%@ team", "Équipe %@", "%@ team people")
    case .fromAI: ("joined from the AI assistant", "arrivé depuis l’assistant IA", "join from the AI assistant")
    case .you: ("You", "Vous", "You")
    case .assistant: ("Assistant", "Assistant", "Assistant")
    case .liveCaptions: ("Live captions", "Sous-titres en direct", "Live captions")
    case .captionsOn: ("Captions on", "Sous-titres activés", "Captions dey on")
    case .captionsOff: ("Captions off", "Sous-titres désactivés", "Captions don off")
    case .mute: ("Mute microphone", "Couper le micro", "Off your mic")
    case .unmute: ("Unmute microphone", "Réactiver le micro", "On your mic back")
    case .share: ("Share this app’s screen", "Partager l’écran de cette app", "Share this app screen")
    case .stopShare: ("Stop sharing", "Arrêter le partage", "Stop to share")
    case .sharing: ("You’re sharing this app", "Vous partagez cette app", "You dey share this app")
    case .shareDetail:
      ("%@ sees this app only, not other apps.", "%@ voit seulement cette app, pas les autres.", "%@ go see only this app, no other apps.")
    case .shareNote:
      (
        "Screen share shares this app only, not other apps.",
        "Le partage d’écran montre seulement cette app, pas les autres.",
        "Screen share na only this app, no other apps."
      )
    case .endCall: ("End call", "Raccrocher", "End the call")
    case .cancelCall: ("Cancel call", "Annuler l’appel", "Cancel the call")
    case .minimise:
      ("Back to chat, call keeps going", "Retour au chat, l’appel continue", "Go back to chat, call still dey go")
    case .talkToPerson: ("Talk to a person", "Parler à une personne", "Talk to person")
    case .typeInstead: ("Type instead", "Écrire plutôt", "Type am instead")
    case .bringingPerson: ("Bringing in a person.", "Une personne arrive.", "We dey bring person come.")
    case .bringingDetail:
      (
        "They can see everything you’ve said and what the assistant checked.",
        "Elle voit tout ce que vous avez dit et ce que l’assistant a vérifié.",
        "Dem fit see everything wey you talk and wetin the assistant check."
      )
    case .reconnecting: ("Reconnecting", "Reconnexion", "E dey reconnect")
    case .networkChanged: ("Your network changed", "Votre réseau a changé", "Your network don change")
    case .attempt: ("Attempt %@ of %@ · audio only.", "Tentative %@ sur %@ · audio seulement.", "Try %@ of %@ · audio only.")
    case .stillOnLine: ("%@ is still on the line.", "%@ est toujours en ligne.", "%@ still dey the line.")
    case .continueInChat: ("Continue in chat", "Continuer dans le chat", "Continue for chat")
    case .chatStays:
      ("Chat stays on this conversation.", "Le chat reste sur cette conversation.", "Chat go stay for this conversation.")
    case .stillThere: ("Are you still there?", "Vous êtes toujours là ?", "You still dey there?")
    case .silenceDetail:
      (
        "We haven’t heard anything for a minute. Ending the call in %@ s.",
        "Nous n’avons rien entendu depuis une minute. Fin de l’appel dans %@ s.",
        "We never hear anything for one minute. Call go end in %@ s."
      )
    case .stayOnCall: ("Stay on the call", "Rester en ligne", "Stay for the call")
    case .callEnded: ("Call ended", "Appel terminé", "Call don end")
    case .endedWith: ("%@ with %@", "%@ avec %@", "%@ with %@")
    case .summary: ("Summary", "Résumé", "Summary")
    case .summaryPending: ("Writing the summary…", "Rédaction du résumé…", "We dey write the summary…")
    case .readTranscript: ("Read the transcript", "Lire la transcription", "Read wetin we talk")
    case .transcript: ("Transcript", "Transcription", "Transcript")
    case .notRecordedEnded:
      (
        "Not recorded. The transcript stays in this conversation.",
        "Non enregistré. La transcription reste dans cette conversation.",
        "We no record am. The transcript go stay for this conversation."
      )
    case .recordedEnded: ("Recorded. Kept %@ days.", "Enregistré. Conservé %@ jours.", "We record am. We go keep am %@ days.")
    case .didHelp: ("Did this call help?", "Cet appel vous a-t-il aidé ?", "This call help you?")
    case .yes: ("Yes", "Oui", "Yes")
    case .no: ("No", "Non", "No")
    case .thanks: ("Thanks for telling us.", "Merci de nous l’avoir dit.", "Thank you say you tell us.")
    case .backToChat: ("Back to chat", "Retour au chat", "Go back to chat")
    case .dropped:
      (
        "We couldn’t reconnect the call after %@ tries, so we moved you to chat.",
        "Impossible de reconnecter l’appel après %@ essais, nous vous avons ramené au chat.",
        "We no fit reconnect the call after %@ tries, so we move you go chat."
      )
    case .soFar: ("So far on the call", "Jusqu’ici pendant l’appel", "Wetin happen for the call so far")
    case .callAgain: ("Call again", "Rappeler", "Call am again")
    case .nobodyFree: ("Nobody free right now", "Personne n’est libre", "Nobody free now")
    case .rangTeam:
      (
        "We rang the %@ team for %@ s and everyone is on another call. We’ll call you instead.",
        "Nous avons appelé l’équipe %@ pendant %@ s et tout le monde est déjà en ligne. Nous vous rappellerons.",
        "We ring %@ team for %@ s and everybody dey another call. We go call you instead."
      )
    case .ringWhenFree:
      (
        "Ring me in the app when someone is free", "M’appeler dans l’app dès que quelqu’un est libre",
        "Ring me for the app when person free"
      )
    case .inLine: ("You’d be %@ in line", "Vous seriez %@ dans la file", "You go be %@ for line")
    case .pickTime: ("Pick a time", "Choisir une heure", "Pick time")
    case .slotsNote:
      ("Today, %@. Only times inside call hours.", "Aujourd’hui, %@. Seulement pendant les heures d’appel.", "Today, %@. Na only times inside call hours.")
    case .noSlots: ("No times left today.", "Plus de créneaux aujourd’hui.", "No time remain today.")
    case .bookedAt: ("We’ll ring this app at %@", "Nous appellerons cette app à %@", "We go ring this app by %@")
    case .bookedAsap:
      ("We’ll ring this app when someone is free", "Nous appellerons cette app dès que quelqu’un est libre", "We go ring this app when person free")
    case .meanwhile:
      ("Keep chatting here meanwhile.", "Continuez à discuter ici en attendant.", "Continue to chat here as you dey wait.")
    case .cancelCallback: ("Cancel callback", "Annuler le rappel", "Cancel the callback")
    case .elsewhereTitle:
      ("You’re on this call on another device", "Vous êtes sur cet appel sur un autre appareil", "You dey this call for another device")
    case .elsewhereDetail:
      (
        "You can only be on one %@ call at a time. Move it here and the other device hangs up its side. The person you’re talking to stays on.",
        "Vous ne pouvez être que sur un seul appel %@ à la fois. Déplacez-le ici et l’autre appareil raccroche de son côté. La personne avec qui vous parlez reste en ligne.",
        "You fit only dey one %@ call at a time. Move am here and the other device go hang up. The person wey you dey talk with go still dey."
      )
    case .stayInChat: ("Stay in chat", "Rester dans le chat", "Stay for chat")
    case .moveHere: ("Move the call here", "Déplacer l’appel ici", "Move the call come here")
    case .closedTitle: ("Calls are closed right now", "Les appels sont fermés pour le moment", "Calls don close for now")
    case .closedHours:
      (
        "Calls open %@. Chat is open, and you can book a call for when we’re back.",
        "Les appels ouvrent %@. Le chat est ouvert, et vous pouvez réserver un appel pour notre retour.",
        "Calls dey open %@. Chat dey open, and you fit book call for when we come back."
      )
    case .closedDetail:
      (
        "Chat is open, and you can book a call for when we’re back.",
        "Le chat est ouvert, et vous pouvez réserver un appel pour notre retour.",
        "Chat dey open, and you fit book call for when we come back."
      )
    case .bookCall: ("Book a call", "Réserver un appel", "Book call")
    case .chatNow: ("Chat now", "Discuter maintenant", "Chat am now")
    case .callsClosed: ("Calls closed", "Appels fermés", "Calls don close")
    case .unavailableTitle:
      ("Calls are unavailable right now", "Les appels sont indisponibles pour le moment", "Calls no dey available now")
    case .unavailableDetail:
      ("Chat is open and we reply here.", "Le chat est ouvert et nous répondons ici.", "Chat dey open and we go reply here.")
    case .signInTitle: ("Sign in to call", "Connectez-vous pour appeler", "Sign in make you call")
    case .signInDetail:
      (
        "%@ takes calls from signed-in customers. Sign in to your %@ account, or keep chatting.",
        "%@ prend les appels des clients connectés. Connectez-vous à votre compte %@, ou continuez à discuter.",
        "%@ dey take calls from customers wey sign in. Sign in to your %@ account, or continue to chat."
      )
    case .rateLimitedTitle: ("Too many calls", "Trop d’appels", "Calls don too much")
    case .rateLimited:
      (
        "Try again in %@. Chat is open meanwhile.",
        "Réessayez dans %@. Le chat reste ouvert en attendant.",
        "Try again after %@. Chat dey open for now."
      )
    case .waitMinutes: ("%@ min", "%@ min", "%@ min")
    case .waitHour: ("about 1 hour", "environ 1 heure", "about 1 hour")
    case .waitHours: ("about %@ hours", "environ %@ heures", "about %@ hours")
    case .micBlockedTitle:
      ("%@ can’t use your microphone", "%@ ne peut pas utiliser votre micro", "%@ no fit use your microphone")
    case .micBlockedDetail:
      (
        "To talk to %@, turn on Microphone for %@ in Settings. You can still chat right now.",
        "Pour parler à %@, activez Micro pour %@ dans Réglages. Vous pouvez quand même discuter maintenant.",
        "To talk to %@, on Microphone for %@ for Settings. You fit still chat now."
      )
    case .openSettings: ("Open Settings", "Ouvrir Réglages", "Open Settings app")
    case .startFailed:
      ("Couldn’t start the call. Try again.", "Impossible de démarrer l’appel. Réessayez.", "We no fit start the call. Try am again.")
    case .tryAgain: ("Try again", "Réessayer", "Try am again")
    case .returnToCall:
      ("Return to call with %@, %@", "Revenir à l’appel avec %@, %@", "Go back to the call with %@, %@")
    case .tapToOpen: ("%@ · tap to open the call", "%@ · touchez pour ouvrir l’appel", "%@ · tap make you open the call")
    case .callInProgress: ("Call in progress", "Appel en cours", "Call dey go on")
    case .and: ("and", "et", "and")
    case .stillHere: ("%@ is still here.", "%@ est toujours là.", "%@ still dey here.")
    case .reply: ("Reply", "Répondre", "Reply am")
    case .isOnConversation: ("%@ is on this conversation", "%@ suit cette conversation", "%@ dey this conversation")
    case .speaker: ("Speaker", "Haut-parleur", "Speaker")
    case .mobileData:
      ("Your phone switched to mobile data", "Votre téléphone est passé aux données mobiles", "Your phone don switch to mobile data")
    case .connectionLost: ("Connection lost", "Connexion perdue", "Connection don cut")
    case .tryingFor:
      ("Trying for %@ more seconds.", "Nouvel essai pendant encore %@ secondes.", "We go try for %@ more seconds.")
    case .reminderEmail:
      (
        "We’ll also email you a reminder 10 min before", "Nous vous enverrons aussi un rappel par e-mail 10 min avant",
        "We go also email you reminder 10 min before"
      )
    }
  }
}
