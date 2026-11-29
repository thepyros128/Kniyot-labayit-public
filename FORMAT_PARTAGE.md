# Contrat de données partagé avec l'application de budget

L'application de budget (dépôt `Budget-Online`, ex `Budget-mobile`) utilise les mêmes données
Firebase que « קניות לבית », dans `budgets/main/…`. **Avant toute modification qui touche aux
magasins, aux achats ou aux catégories, respecter ce contrat.**

## Documents partagés
- `settings/store_<id>` (écrit par les deux, lu par les deux) : `type='shop_store'`, `name`, `order` (nombre), `deleted`
- `items/shop_<produit>_<n>` (écrit par les courses, lu par le budget) : `ym` ('AAAA-MM'), `categoryId`,
  `day` (1-31 ou null), `note` ('produit – magasin' ou 'produit'), `agorot` (entier), `store`,
  `source='courses'`, `deleted`
- `items/<id>` (achats saisis dans le budget, lus par les courses pour les totaux) : `ym`, `categoryId`,
  `day`, `note`, `agorot`, `store`, `deleted`
- `entries/<ym>_<catégorie>` (écrit par le budget ; les courses seulement pour reprendre un montant déjà
  saisi) : `ym`, `categoryId`, `agorot` (ou null), `deleted`
- `categories/<id>` (écrit par le budget, lecture seule pour les courses) : `name`, `kind`
  ('income'/'expense'), `order`, `archived`, `deleted`
- `settings/shop_sec_*`, `shop_p_*`, `shop_img_*`, `shop_h_*` : propres aux courses. Le budget lit
  seulement le champ `store` des `shop_product`.
- `settings/tab_*` et `settings/labels` : propres au budget, ne pas y toucher.
- Catégorie « קניות » : id `def_exp_05` (le budget la reconnaît aussi par son nom). Une catégorie du
  budget qui porte le nom d'un magasin reçoit directement les achats de ce magasin.

## Règles
1. Ne jamais renommer ni supprimer un champ ou un identifiant existant (`shop_store`, `source='courses'`,
   `store`, `def_exp_05`, préfixes `store_` et `shop_…`). Un nouveau champ est permis seulement s'il est
   facultatif.
2. Supprimer = `deleted: true`, jamais effacer le document.
3. Modifier = réécrire tout le document en gardant ses autres champs (`{...ancien, changement}`).
4. Montants en agorot (entiers), mois au format AAAA-MM, noms de magasins sans espaces au début ni à la fin.
5. `updatedAt` est rempli par le serveur (REQUEST_TIME) : ne jamais l'écrire à la main. La dernière
   écriture gagne, document par document.
6. Chaque application ignore les types inconnus dans `settings` et les champs inconnus.
7. Le montant d'une case = somme de ses achats s'il y en a, sinon `entries`. Avant d'ajouter le premier
   achat dans une case qui a déjà un montant, ce montant devient une ligne d'achat.
8. Les versions hors ligne du budget n'ont aucune synchronisation : ce contrat ne les concerne pas.

## Avant de publier
- Les tests doivent passer.
- Vérifier : un magasin ajouté dans chaque application apparaît dans l'autre ; un achat envoyé depuis
  les courses apparaît dans le מחשבון de קניות du budget, sous le bon magasin.
- Si le contrat doit changer (nouveau champ partagé), prévenir le propriétaire pour mettre à jour la
  fiche FORMAT_PARTAGE.md du projet Dépense.
