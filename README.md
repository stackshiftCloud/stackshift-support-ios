# Stackshift Support for iOS

Swift Package and CocoaPods, iOS 16+ / macOS 13+. In-app calls (`StackshiftSupportCalls`) are iOS only.

### Install

Swift Package Manager: add `https://github.com/stackshiftCloud/stackshift-support-ios.git` from version `0.1.0`, then the `StackshiftSupport` product (and `StackshiftSupportCalls` for calls).

```swift
.package(url: "https://github.com/stackshiftCloud/stackshift-support-ios.git", from: "0.1.0")
```

CocoaPods: the pods are served from the StackShift spec repo, so add it to the top of your Podfile next to the CocoaPods CDN.

```ruby
source 'https://github.com/stackshiftCloud/stackshift-podspecs.git'
source 'https://cdn.cocoapods.org/'

pod 'StackshiftSupport', '~> 0.1.0'
pod 'StackshiftSupportCalls', '~> 0.1.0'
```

Calls use the WebRTC M158 binary from [stasel/WebRTC](https://github.com/stasel/WebRTC) in both (`WebRTC` 158.0.0 on SPM, `WebRTC-lib` 158.0.0 on CocoaPods).

### Use

```swift
let client = StackshiftSupportClient(
    apiOrigin: URL(string: "https://your-api.example")!,
    publishableKey: "your-publishable-key",
    deepLinkScheme: "your-app-support" // optional, defaults to stackshift-support
)
// Authenticate before presenting the messenger. Obtain assertions from your backend.
// Reuses the session stored in the Keychain when one is still valid.
_ = try await client.startAnonymous() // or identify(assertion:), or restore(session)
// SwiftUI:
SupportMessengerView(client: client, locale: .fr) // .en, .fr, .pcm; colorScheme: .light to override
// Or open an owned conversation directly:
SupportConversationView(client: client, conversationID: conversationID, locale: .en)
```

### Messenger, launcher and theme

`SupportMessengerView` is a tabbed messenger (Home, Messages, Help) built for a page sheet with a grabber. Present it yourself, or use the modifier:

```swift
@State var supportOpen = false
ContentView()
    .stackshiftSupport(isPresented: $supportOpen, client: client, locale: .en)
    .overlay(alignment: .bottomTrailing) {
        SupportLauncher(client: client, locale: .en) { supportOpen = true }
            .padding(20)
    }
```

`SupportLauncher` is an optional 52 pt floating button with the unread badge and, when `showsPreview` is true, a preview of the latest unread reply. Place it wherever suits your layout.

The messenger reads branding from `POST /support/native/v1/bootstrap` (`client.bootstrap()`): brand name, logo, accent (`messenger.primary_color`), theme, greeting, quick questions per locale and `show_attribution`. It follows the workspace theme (`dark`, `light` or `system`, where `system` follows the device) and is dark when none is set; pass `colorScheme: .light` or `.dark` to `SupportMessengerView`, `SupportLauncher` or the modifier to follow your app instead. The accent appears only on the launcher, send button, unread dots, your own message bubbles and the tab tint; text on it is black or white by contrast.

Home shows the greeting, who is available (`client.availability(locale:)`: the AI row when `ai.answers_now`, the team row with up to three people and the reply time), an Ask field that starts a conversation, a Continue card for the open conversation, quick questions that send at once and a link to Help. Help searches published articles through `client.searchKnowledge(query:locale:)` and opens them with `client.knowledgeArticle(locale:slug:)`. Conversations show day dividers, grouped bubbles, the "Checked your account" card from `ai_checks`, the handover divider with the AI's findings, the waiting strip while `ai_state` is `waiting_for_person` (headline from `handover.expected_wait_label`), an email card at handover that saves through `setProfile(email:)`, "That fixed it" and "Talk to a person" replies under the latest AI answer, an offline banner and unsent messages marked "Waiting to send". "Powered by StackShift" shows under the tab bar and composer when `show_attribution` is true. Conversation rows use `title`, falling back to the last message preview. `SupportConversation` exposes `title`, `aiState`, `handover` and `staffReadSequence`, and `SupportMessage` exposes `aiChecks` (returned on the message list; pass `locale:` to `messagePage` for translated labels). All are optional. Team members show initials.

Labels are English (`.en`, the default), French (`.fr`) or Nigerian Pidgin (`.pcm`); user content and server-written system messages are shown as sent. To follow a language tag such as the device locale, pass `SupportLocale(identifier: Locale.current.identifier)`: `fr-*` maps to French, `pcm-*` to Pidgin and anything else to English.

The ready-made messenger includes a paged conversation list with unread counts, last-message previews and creation, paged transcript with Older/Latest controls, visible-tail read tracking, realtime updates while visible and active, foreground refresh, scan-gated file selection and attachment downloads through the system share sheet. Messages retain sender, sequence, AI and redaction metadata. Resolved conversations explain that a new message reopens them. Loading, empty, offline, expired and denied states remain visible. System typography adapts to Dynamic Type; controls use native semantics and SF Symbols.

Drafts remain in memory, scoped to conversation and client identity. Failed sends retain an immutable body/attachment/key intent; **Retry original message** resends exactly that intent. Newer text survives successful retry, and already-linked attachments are removed. Definitive 400/404/422 failures release the intent for correction. Closing a composer does not erase its draft. Session changes clear all messenger data and drafts; destroy is terminal. Do not reuse a destroyed client.

`conversationPage(cursor:limit:)` and `messagePage(conversationID:before:after:limit:)` return typed cursor pages. `conversation(id:)` validates the destination via the server. Existing `conversations()` and `messages(conversationID:)` remain first-page convenience methods; use page methods for complete history. `SupportMessage.body` is now optional to represent redaction correctly. `createConversation` and `send` accept `attachmentIDs` without requiring text.

Attachments expose `reserveAttachment`, `uploadAttachment`, `completeAttachment`, `attachmentStatus` and `downloadAttachment`. The `attach(data:filename:contentType:)` convenience method calculates SHA-256, uses only the returned HTTPS PUT URL/headers, completes the upload, and polls actual scan status for up to two minutes. It returns only a ready file; rejection/timeout stays an error. After a timeout, headless callers can retain the reservation ID and continue status checks using the individual operations. API calls time out after 30 seconds and upload requests after 120 seconds. Storage requests never include the Support bearer token. The ready-made picker accepts at most five files, 10 MiB each (JPEG, PNG, WebP, PDF, plain text, MP4, QuickTime and WebM); server policy remains authoritative.

The composer records voice notes (AAC in an M4A file, up to five minutes) and sends them through `attach(data:filename:contentType:voice:)`, which uses the `/audio` routes. Add `NSMicrophoneUsageDescription` to the host app's Info.plist; without it iOS stops the app when recording starts.

Sessions persist across launches. By default the client stores the session ID, access and refresh tokens, their expiry times and whether the session is identified in the Keychain (`SupportKeychainSessionStorage`, this-device-only, available after first unlock), keyed by API origin and publishable key. `startAnonymous()` reuses a stored anonymous session until its absolute expiry instead of creating a new contact on every launch. `identify(assertion:)` reuses a stored identified session only when the assertion's `sub` claim matches the one stored with it; a different user always gets a new session. The SDK reads `sub` without verifying it and uses it for nothing else. `restoreStoredSession()` restores a stored session without a network call. Pass `sessionStorage: SupportMemorySessionStorage()` to keep tokens in memory only, or your own `SupportSessionStorage` implementation. Sessions you supply with `restore(_:)` stay host-managed: the SDK does not store them and removes any session it stored for that key.

Refresh tokens rotate and the server treats reuse as replay. Concurrent expired-access requests share one refresh, and the rotated tokens are written to storage in a single write before they are used. If the server rejects a refresh or a request after refresh, the session and its stored copy are cleared. `logout()` and `destroy()` clear stored tokens. `sessionChanges()` yields identity generations and rotation notifications. Restoring, identifying, starting anonymous, logout and destroy cancel outstanding work and prevent older responses from restoring a session. Logout clears local state before best-effort server revocation; a network outage can leave remote credentials valid until server expiry.

Forward APNs token changes with `registerPush(deviceToken:bundleID:)`. Push delivery requires your configured server/provider credentials and is not simulated by the SDK. Forward foreground push/reconnect signals with:

```swift
NotificationCenter.default.post(
    name: .stackshiftSupportRefresh,
    object: nil,
    userInfo: ["conversation_id": conversationID]
)
```

Push payloads carry `conversation_id` (and `deep_link` for older apps). When the user taps a notification, call `client.handleNotification(response.notification.request.content.userInfo)`; `SupportMessengerView` then opens that conversation, including when it appears after the tap. `conversationID(fromNotification:)` reads `conversation_id` first and falls back to `deep_link`. `SupportMessengerView` also handles `<deepLinkScheme>://conversation/<UUID>` through `onOpenURL` and always accepts the legacy `stackshift-support://conversation/<UUID>` link. Register your scheme in the host app; `deepLink(conversationID:)` builds links with it. Headless hosts can use `conversationID(from:)` and `SupportMessengerStore.notificationReceived(conversationID:)`; only the authorized server response supplies content. The host remains responsible for push permission prompts, notification routing and sign-in UI.

While the messenger or a conversation is visible and the app is active, the store keeps one server-sent event stream open (`GET /support/native/v1/events`) and refreshes only what changed: new messages in an open conversation are fetched with `after_sequence`, redactions refetch the latest page, conversation changes refresh that conversation, `case.updated` refreshes only that conversation's procedure case, and the conversation list refreshes unread counts and previews. Ticket events increment `SupportMessengerStore.ticketRevision` for hosts that show tickets. There is no fixed polling interval: the store polls every 30 seconds only while the stream is disconnected and stops once it reconnects. Reconnects use exponential backoff with jitter capped at 30 seconds and resume from the last event ID for the rest of the app session; a `resync_required` event refetches everything visible. The stream closes when the app leaves the foreground or the SDK views disappear. `connected` reports the stream state.

Qualification: run `swift test --package-path .`. `Tests/SimulatorDemo` is a synthetic fixture app for real simulator screenshots, with no provider or production calls. Simulator coverage does not establish APNs delivery, real storage/scanner operation, physical-device accessibility or production release readiness.

### Procedure case progress

`caseStatus(conversationID:)` returns only the customer case projection and exact persisted action confirmations. `confirmCaseAction(conversationID:receiptID:revision:)` sends the displayed receipt revision in `If-Match`, without accepting operation names or arguments. The ready-made conversation view loads progress with the conversation, refreshes it when a `case.updated` event arrives for that conversation (and on resync or disconnected fallback polling), displays English/French/Pidgin state, questions and exact action arguments, and offers pending/error/reload states. Confirmation does not mean the external effect succeeded; completion is shown only from server case state. Session replacement clears cached progress and late responses cannot cross sessions.

Requires the matching native case API and server procedure/case migrations. Host tests cover request shape, stale revision handling, scope rejection and session isolation. New case UI has not been qualified on a simulator or device. No provider delivery or business action execution is simulated as success.

### Engineering progress

Case status optionally includes `engineering_status`: `preparing`, `engineering`, `waiting_deployment`, `verified`, `failed`, or `cancelled`. The existing case panel renders localized English/French/Pidgin progress and updates it on `case.updated` events. No repository IDs, diagnostic proofs, customer facts or credentials are returned. A draft PR is not a verified fix. Requires a matching API; native device rendering is not yet verified.
