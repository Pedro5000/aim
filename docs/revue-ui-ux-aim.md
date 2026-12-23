# AIM · Revue des améliorations UI et UX

**À discuter · 23 décembre 2026 · Application macOS**

En ouvrant AIM, on devrait pouvoir répondre en quelques secondes à deux questions. Que vais-je perdre à la prochaine échéance ? Quel compte et quel modèle puis-je utiliser maintenant ? L’historique devrait ensuite permettre de vérifier si le gaspillage diminue.

## Décisions à prendre

La priorité 1 vise à éviter qu’un quota encore utilisable soit abandonné à cause d’un affichage trompeur.

| Priorité proposée | Décision | À valider |
| --- | --- | --- |
| 1 | Mettre les actions urgentes en tête du tableau de bord | ☐ |
| 1 | Remplir les jauges selon le solde restant | ☐ |
| 1 | Montrer la capacité réellement utilisable par modèle | ☐ |
| 2 | Réserver les couleurs d’alerte au risque de perte | ☐ |
| 2 | Simplifier la navigation et rendre les échéances lisibles | ☐ |
| 3 | Ajouter un bilan des pertes par cycle dans l’historique | ☐ |

**Point de départ.** Le [correctif du statut Claude](https://github.com/Pedro5000/aim/commit/dd15ded646d0e63d368230929c9b257743589a7a) sépare déjà l’état de l’abonnement, Fable, les crédits API et Duet. Il prévoit « Hebdo inconnu » en l’absence de relevé valable. Les propositions ci-dessous prolongent ce travail. Les chiffres sont illustratifs.

## 1. Que faut-il utiliser maintenant ?

Remplacer les quatre indicateurs en haut de la vue fournisseur par une courte liste d’actions. Afficher d’abord les soldes qui risquent de se perdre, par ordre d’échéance, puis les autres capacités disponibles. Garder les totaux de crédits et les détails des comptes dans leurs sections respectives.

| Situation | Ce qu’AIM afficherait | Action proposée |
| --- | --- | --- |
| À utiliser aujourd’hui | Duet · 270 $ expirent à 6 h | Ouvrir Duet |
| À utiliser aujourd’hui | Compte A · 7 % d’Hebdo disponibles hors Fable jusqu’à 6 h | Lancer Opus |
| Disponible | Compte B · 85 % d’Hebdo restants · Fable disponible | Lancer Fable |

Le bouton doit ouvrir le bon profil. Afficher le nom du modèle dans le bouton uniquement si AIM peut effectivement le sélectionner. Sinon, proposer « Lancer le compte A » et indiquer le modèle conseillé à côté.

**Test de revue.** Si Duet arrive à échéance dans cinq heures et qu’un autre compte dispose de 85 % pour cinq jours, l’action Duet apparaît en premier. Une réserve importante sans échéance proche reste visible sans alerte.

## 2. Lire toutes les jauges dans le même sens

La partie pleine représente la quantité restante. Un trait marque le solde attendu à ce stade du cycle si la consommation était régulière. À 75 % du temps écoulé, ce repère se trouve à 25 % de la barre.

~~~text
Hebdo      █▍··················    7 % restants
Fable      ····················    0 % restant
Duet       ███████████·········   54 % restants
API        ····················    0 $ restant
~~~

**Test de revue.** Comparer les états 0 %, 7 %, 50 %, 100 % et inconnu sur une carte et dans la barre des menus. Un solde inconnu affiche un tiret et une mention explicite. Une jauge vide signifie que le solde est effectivement nul.

## 3. Expliquer les limites propres à chaque modèle

Afficher ensemble le solde du modèle et la contrainte imposée par l’Hebdo. La dépendance doit être lisible sur la carte, y compris quand le texte d’aide est fermé.

| Relevé | Résultat attendu |
| --- | --- |
| Hebdo 7 %, Fable 0 % | « Fable épuisé · Il reste 7 % hors Fable ». Les autres modèles restent accessibles. |
| Hebdo 0 %, Fable 53 % | « Fable bloqué par l’Hebdo ». Aucune recommandation Fable avant le renouvellement. |
| Hebdo 28 %, Fable 53 % | « Fable 53 % · soumis au plafond Hebdo de 28 % ». Afficher une capacité chiffrée commune seulement si les deux bases sont connues. |
| Hebdo indisponible, API 0 $ | « Hebdo inconnu ». Si un relevé local valable existe, afficher sa provenance et son âge. |

**À vérifier avant de chiffrer la limite.** Si les deux pourcentages ont la même base, « 28 % exploitables sur 53 % restants » est exact. Si les plafonds diffèrent, il faut d’abord convertir les soldes dans une même unité. À défaut, conserver les deux chiffres séparés. Appliquer la même règle aux recommandations et au mode passif.

## 4. Distinguer l’urgence de l’épuisement

| Couleur | Sens proposé | Exemple de libellé |
| --- | --- | --- |
| Vert | Capacité disponible | Disponible |
| Bleu | Consommation conforme au rythme prévu | Dans le rythme |
| Orange | Perte probable au rythme actuel | À utiliser bientôt |
| Rouge | Perte imminente d’un solde utilisable | Expire aujourd’hui à 6 h |
| Gris | Ressource épuisée, bloquée ou sans relevé | Épuisé, Bloqué ou Inconnu, selon le cas |

**Test de revue.** En fin de cycle, un compte entièrement consommé peut rester gris tandis qu’un crédit important sur le point d’expirer passe au rouge. Le texte seul doit permettre de comprendre la différence. Les seuils d’alerte restent à définir par type de ressource.

## 5. Réduire les obstacles à la lecture

- Remplacer le défilement horizontal des occasions à saisir par une liste verticale courte avec « Tout afficher » et le nombre d’éléments masqués.
- Conserver la navigation par fournisseur dans la barre latérale. Masquer le sélecteur supérieur quand la barre latérale est visible.
- Renforcer le contraste des textes secondaires, laisser les informations essentielles passer sur deux lignes et réduire la lueur des boutons secondaires.
- Uniformiser les libellés français. Employer « En direct », « 2 disponibles » et « Renouvellement » ou « Réinitialisation » selon le cas.
- Afficher l’échéance en heure locale, par exemple « Aujourd’hui à 6 h » ou « Vendredi à 16 h ». Garder le compte à rebours comme repère complémentaire.

**Test de revue.** À la taille par défaut de la fenêtre, en modes clair et sombre, vérifier cinq occasions simultanées, un nom de compte long et une échéance après minuit. Le montant, le compte, l’heure et l’action doivent rester lisibles sans survol.

## 6. Mesurer le gaspillage évité

Ajouter à l’historique un bilan par compte et par cycle, avec une tendance sur 30 jours.

| Indicateur | Règle de lecture |
| --- | --- |
| Quota inutilisé au renouvellement | Dernier solde fiable avant la fin du cycle. Éviter de compter Fable une seconde fois dans le total Hebdo. |
| Crédits offerts expirés | Montant réellement perdu, hors crédits achetés et soldes reportés. |
| Crédits de réinitialisation perdus | Nombre de réinitialisations encore disponibles à leur expiration. |
| Taux d’utilisation sur 30 jours | Comparer les cycles terminés d’une même offre et indiquer combien sont documentés. |
| Contribution du mode passif | Mesurer la consommation attribuable aux tâches lancées. Si elle est inconnue, afficher uniquement le nombre de lancements réussis. |

**Test de revue.** Rejouer un cycle entièrement consommé, un cycle avec un reliquat et un cycle sans relevé de clôture. Le troisième doit apparaître comme « Données insuffisantes » et rester hors de la moyenne. Une estimation doit être signalée comme telle.
