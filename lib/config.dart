/// Firebase configuration, supplied at build time (nothing secret
/// in the public repository):
///
///   flutter build apk --release \
///     --dart-define=FIREBASE_API_KEY=... \
///     --dart-define=FIREBASE_PROJECT_ID=... \
///     --dart-define=ALLOWED_EMAILS=a@example.com,b@example.com
///
/// Without these values, the app works without synchronisation (on the device only).
library;

const firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
const firebaseProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
const _allowedEmails = String.fromEnvironment('ALLOWED_EMAILS');

/// Only these addresses can use the app.
final allowedEmails = [
  for (final e in _allowedEmails.split(',')) if (e.trim().isNotEmpty) e.trim().toLowerCase()
];

/// Shared budget in Firestore: budgets/<budgetId>/…
const budgetId = String.fromEnvironment('BUDGET_ID', defaultValue: 'main');

/// Build without synchronisation.
const offlineBuild = bool.fromEnvironment('OFFLINE');

bool get syncConfigured => !offlineBuild && firebaseApiKey.isNotEmpty && firebaseProjectId.isNotEmpty;

/// Key of the Gemini AI (reading receipts and product photos), supplied at
/// build time: --dart-define=GEMINI_API_KEY=... Without a key, these features are hidden.
const geminiApiKey = String.fromEnvironment('GEMINI_API_KEY');
