extension SupportCopy {
  enum Key: CaseIterable {
    case support, conversations, newConversation, empty, unread, loadMore
    case cancel, loading, retry, noMessages, older, latest
    case team, ai, system, removed, resolved, closed
    case message, send, sending, retryOriginal, failed, attach
    case remove, download, fileLimit, checking, fileError, offline
    case expired, unavailable, invalid
    case home, messages, help, close, greeting, greetingNamed, greetingDetail
    case aiDetail, now, ask, continueLabel, waitingForTeam, quickQuestions, searchHelp
    case emptyTitle, emptyDetail, loadErrorTitle, loadErrorDetail, answeredByAI, resolvedChip
    case today, yesterday, checkedAccount, oneCheck, checks
    case fixedIt, talkToPerson, handedOver, sentFindings, replyWhere, replyDetail
    case email, emailPlaceholder, save, notNow, emailSaved, emailInvalid
    case personReplies, aiKeepsHelping, offlineBanner, waitingToSend, seen, more, reload
    case noResults, helpPrompt, openArticle, articleError, openSupport, poweredBy
    case aboutMinutes, teamInAbout, repliesInAbout, minutesShort, aiPrefix
    case recordVoice, cancelRecording, sendVoice, sendingVoice, voiceFailed
    case voiceNote, playVoice, pauseVoice, voiceProgress
  }
}
extension SupportCopy.Key {
  var text: SupportText {
    switch self {
    case .support: ("Support", "Assistance", "Support")
    case .conversations: ("Conversations", "Vos conversations", "Your chats")
    case .newConversation: ("New conversation", "Nouvelle conversation", "New chat")
    case .empty: ("No conversations yet.", "Aucune conversation pour le moment.", "You never start any chat.")
    case .unread: ("unread", "non lus", "never read")
    case .loadMore: ("Load more", "Charger la suite", "Show more")
    case .cancel: ("Cancel", "Annuler", "Cancel")
    case .loading: ("Loading…", "Chargement…", "E dey load…")
    case .retry: ("Try again", "Réessayer", "Try am again")
    case .noMessages: ("No messages yet.", "Aucun message pour le moment.", "No message dey here yet.")
    case .older: ("Load older messages", "Charger les messages précédents", "Show old messages")
    case .latest: ("Latest messages", "Derniers messages", "Go to new messages")
    case .team: ("Support team", "Équipe d’assistance", "Support team")
    case .ai: ("AI assistant", "Assistant IA", "AI assistant")
    case .system: ("System", "Système", "System")
    case .removed: ("Message removed", "Message supprimé", "This message don comot")
    case .resolved: ("This conversation is resolved. Replying will reopen it.", "Cette conversation est résolue. Votre réponse la rouvrira.", "This chat don resolve. If you reply, e go open again.")
    case .closed: ("This conversation is closed.", "Cette conversation est fermée.", "This chat don close.")
    case .message: ("Message", "Message", "Message")
    case .send: ("Send", "Envoyer", "Send")
    case .sending: ("Sending…", "Envoi…", "E dey send…")
    case .retryOriginal: ("Retry original message", "Réessayer le message initial", "Send the first message again")
    case .failed: ("Message not confirmed. Retry sends the original message and keeps your newer draft.", "Message non confirmé. Réessayer renvoie le message initial et conserve votre nouveau brouillon.", "We never confirm this message. If you try am again, e go send the first message again, and your new draft go still dey.")
    case .attach: ("Attach file", "Joindre un fichier", "Add file")
    case .remove: ("Remove file", "Retirer le fichier", "Comot file")
    case .download: ("Download", "Télécharger", "Download am")
    case .fileLimit: ("Up to 5 files, 10 MB each: images, PDF, text or video.", "5 fichiers maximum, 10 Mo chacun : images, PDF, texte ou vidéo.", "You fit add 5 files, 10 MB each: image, PDF, text or video.")
    case .checking: ("Uploading and checking file…", "Téléversement et vérification du fichier…", "E dey upload and check the file…")
    case .fileError: ("File could not be uploaded or saved. Try again.", "Impossible de transférer ou d’enregistrer le fichier. Réessayez.", "We no fit upload or save this file. Try am again.")
    case .offline: ("Connection lost. Your draft is safe.", "Connexion perdue. Votre brouillon est conservé.", "Connection don cut. Your draft still dey safe.")
    case .expired: ("Your session has expired. Sign in again in the app.", "Votre session a expiré. Reconnectez-vous dans l’application.", "Your session don expire. Sign in again for the app.")
    case .unavailable: ("This conversation is unavailable. Go back and choose another conversation.", "Cette conversation est indisponible. Revenez et choisissez une autre conversation.", "This chat no dey available. Go back and choose another chat.")
    case .invalid: ("Message not sent. Check your message and try again.", "Message non envoyé. Vérifiez votre message et réessayez.", "We no fit send this message. Check am, then try am again.")
    case .home: ("Home", "Accueil", "Home")
    case .messages: ("Messages", "Messages", "Messages")
    case .help: ("Help", "Aide", "Help")
    case .close: ("Close", "Fermer", "Close")
    case .greeting: ("Hi there", "Bonjour", "How far")
    case .greetingNamed: ("Hi %@", "Bonjour %@", "How far %@")
    case .greetingDetail: ("Ask anything. You get an answer right away.", "Posez votre question. Vous avez une réponse tout de suite.", "Ask anything. You go get answer sharp sharp.")
    case .aiDetail: ("Checks your account and answers now", "Vérifie votre compte et répond tout de suite", "E go check your account and answer now now")
    case .now: ("Now", "Maintenant", "Now")
    case .ask: ("Ask a question", "Posez une question", "Ask question")
    case .continueLabel: ("Continue", "Reprendre", "Continue")
    case .waitingForTeam: ("Waiting for the team", "En attente de l’équipe", "We dey wait for the team")
    case .quickQuestions: ("Quick questions", "Questions rapides", "Quick questions")
    case .searchHelp: ("Search help", "Rechercher dans l’aide", "Search help")
    case .emptyTitle: ("No conversations yet", "Aucune conversation pour le moment", "You never start any chat")
    case .emptyDetail: ("Ask a question and get an answer right away.", "Posez une question et obtenez une réponse tout de suite.", "Ask question and get answer sharp sharp.")
    case .loadErrorTitle: ("Couldn’t load your messages", "Impossible de charger vos messages", "We no fit load your messages")
    case .loadErrorDetail: ("Check your connection and try again.", "Vérifiez votre connexion et réessayez.", "Check your connection, then try am again.")
    case .answeredByAI: ("Answered by AI", "Répondu par l’IA", "AI don answer am")
    case .resolvedChip: ("Resolved", "Résolu", "E don resolve")
    case .today: ("Today", "Aujourd’hui", "Today")
    case .yesterday: ("Yesterday", "Hier", "Yesterday")
    case .checkedAccount: ("Checked your account", "Votre compte a été vérifié", "We don check your account")
    case .oneCheck: ("1 check", "1 vérification", "1 check")
    case .checks: ("checks", "vérifications", "checks")
    case .fixedIt: ("That fixed it", "C’est réglé", "E don work")
    case .talkToPerson: ("Talk to a person", "Parler à quelqu’un", "I wan talk to person")
    case .handedOver: ("Handed to the team", "Transmis à l’équipe", "We don pass am to the team")
    case .sentFindings: ("Sent to the team with what the AI found", "Transmis à l’équipe avec ce que l’IA a trouvé", "We don send am to the team with wetin the AI find")
    case .replyWhere: ("Where should we reply if you leave?", "Où vous répondre si vous partez ?", "Where we go reply you if you comot?")
    case .replyDetail: ("We email you when the team answers.", "Nous vous écrivons quand l’équipe répond.", "We go email you when the team answer.")
    case .email: ("Email", "E-mail", "Email")
    case .emailPlaceholder: ("you@company.com", "vous@entreprise.com", "you@company.com")
    case .save: ("Save", "Enregistrer", "Save")
    case .notNow: ("Not now", "Plus tard", "No be now")
    case .emailSaved: ("Saved. We email you when the team answers.", "Enregistré. Nous vous écrivons quand l’équipe répond.", "E don save. We go email you when the team answer.")
    case .emailInvalid: ("Check your email and try again.", "Vérifiez votre e-mail et réessayez.", "Check your email well, then try am again.")
    case .personReplies: ("A person will reply here soon", "Quelqu’un vous répondra ici bientôt", "Person go reply you here soon")
    case .aiKeepsHelping: ("The AI keeps helping while you wait.", "L’IA continue de vous aider en attendant.", "The AI go still dey help you as you dey wait.")
    case .offlineBanner: ("You’re offline. Messages send when you’re back.", "Vous êtes hors ligne. Vos messages partiront à votre retour.", "You no get network. Your messages go send when network come back.")
    case .waitingToSend: ("Waiting to send", "En attente d’envoi", "E dey wait to send")
    case .seen: ("Seen", "Vu", "Dem don see am")
    case .more: ("More", "Plus", "More")
    case .reload: ("Reload", "Recharger", "Load am again")
    case .noResults: ("No articles match your search.", "Aucun article ne correspond à votre recherche.", "No article match wetin you search.")
    case .helpPrompt: ("Search the help articles.", "Recherchez dans les articles d’aide.", "Search the help articles here.")
    case .openArticle: ("Open in browser", "Ouvrir dans le navigateur", "Open am for browser")
    case .articleError: ("Couldn’t load this article.", "Impossible de charger cet article.", "We no fit load this article.")
    case .openSupport: ("Open support", "Ouvrir l’assistance", "Open support")
    case .poweredBy: ("Powered by StackShift", "Propulsé par StackShift", "Powered by StackShift")
    case .aboutMinutes: ("about %@ min", "environ %@ min", "like %@ min")
    case .teamInAbout: ("Team in about %@ min", "Équipe dans environ %@ min", "Team go reply in about %@ min")
    case .repliesInAbout: ("Replies in about %@ min", "Répond dans environ %@ min", "Dem go reply in about %@ min")
    case .minutesShort: ("%@ min", "%@ min", "%@ min")
    case .aiPrefix: ("AI", "IA", "AI")
    case .recordVoice: ("Record a voice note", "Enregistrer un message vocal", "Record voice note")
    case .cancelRecording: ("Cancel recording", "Annuler l’enregistrement", "Cancel recording")
    case .sendVoice: ("Send voice note", "Envoyer le message vocal", "Send voice note")
    case .sendingVoice: ("Sending voice note…", "Envoi du message vocal…", "Voice note dey send…")
    case .voiceFailed: ("Could not send the voice note. Please try again.", "Impossible d’envoyer le message vocal. Réessayez.", "Voice note no send. Try am again.")
    case .voiceNote: ("Voice note", "Message vocal", "Voice note")
    case .playVoice: ("Play voice note", "Lire le message vocal", "Play the voice note")
    case .pauseVoice: ("Pause voice note", "Mettre le message vocal en pause", "Pause the voice note")
    case .voiceProgress: ("%@ of %@", "%@ sur %@", "%@ out of %@")
    }
  }
}
