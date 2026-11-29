/// Configuration Firebase, fournie au moment de la fabrication (rien de secret
/// dans le dépôt public) :
///
///   flutter build apk --release \
///     --dart-define=FIREBASE_API_KEY=... \
///     --dart-define=FIREBASE_PROJECT_ID=... \
///     --dart-define=ALLOWED_EMAILS=a@exemple.com,b@exemple.com
///
/// Sans ces valeurs, l'application fonctionne sans synchronisation (sur l'appareil seulement).
library;

const firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
const firebaseProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
const _allowedEmails = String.fromEnvironment('ALLOWED_EMAILS');

/// Seules ces adresses peuvent utiliser l'application.
final allowedEmails = [
  for (final e in _allowedEmails.split(',')) if (e.trim().isNotEmpty) e.trim().toLowerCase()
];

/// Budget partagé dans Firestore : budgets/<budgetId>/…
const budgetId = String.fromEnvironment('BUDGET_ID', defaultValue: 'main');

/// Version sans synchronisation.
const offlineBuild = bool.fromEnvironment('OFFLINE');

bool get syncConfigured => !offlineBuild && firebaseApiKey.isNotEmpty && firebaseProjectId.isNotEmpty;
