# קניות לבית — liste de courses du foyer (Android)

Application Flutter de liste de courses pour un foyer, interface en hébreu, synchronisée entre
plusieurs téléphones par Firebase (Firestore + connexion e-mail), et reliée à une application de
budget qui utilise le même projet Firebase.

Ce dépôt est la **version publique** : aucun secret (pas de clé de signature, pas de configuration
Firebase, pas d'adresse e-mail). Ces éléments sont fournis au moment de la fabrication.

## Fonctions
- Sections (alimentation, ménage, hygiène, électroménager, vêtements, maison, divers) :
  renommer, ajouter, réordonner, changer l'icône ; les mêmes sections dans les trois onglets.
- **רשימת קניות** : produits à acheter par section, avec photo, quantité et note.
- Cocher un produit : magasin, prix et date facultatifs ; il passe dans **נקנו**.
- **נקנו** : « להחזיר לרשימה » remet le produit vierge dans la liste.
- **היסטוריה** : tous les achats, par section et par mois, avec totaux et recherche.
- Une photo par produit, synchronisée ; magasins proposés automatiquement.
- Fonctionne hors ligne : les changements partent au retour d'Internet.
- Un achat avec un prix devient une ligne de dépense dans le budget partagé
  (catégorie au nom du magasin si elle existe, sinon celle de la section).

## Fabriquer l'APK
```bash
flutter create --platforms=android --org com.exemple --project-name courses_mobile .
flutter pub get
python3 tool/patch_android.py
flutter build apk --release \
  --dart-define=FIREBASE_API_KEY=<clé web Firebase> \
  --dart-define=FIREBASE_PROJECT_ID=<projet Firebase> \
  --dart-define=ALLOWED_EMAILS=<adresse1>,<adresse2>
```
Sans `FIREBASE_*`, l'application fonctionne sans synchronisation. Sans `ALLOWED_EMAILS`, toutes les
adresses peuvent se connecter. Pour signer avec votre propre clé, placez `ci/upload-keystore.jks`
et `ci/key.properties` (ignorés par git) ; sinon l'APK est signé avec la clé de débogage.

Le script `ci/build_android.sh` fait tout cela (analyse, tests, APK) ; il est lancé par
`.github/workflows/android.yml` à chaque envoi.

## Organisation du code
| Fichier | Rôle |
|---|---|
| `lib/store.dart` | données locales, file d'envoi, historique, photos, lien avec le budget |
| `lib/sync.dart`, `lib/firestore.dart`, `lib/auth.dart` | synchronisation, Firestore (REST), connexion |
| `lib/config.dart` | configuration lue au moment de la fabrication (`--dart-define`) |
| `lib/ui/` | écrans : liste, נקנו, היסטוריה, sections, connexion |
| `test/` | tests des données et de la synchronisation |
