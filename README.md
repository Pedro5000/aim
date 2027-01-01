# AIM — AI Meter / AI Monitor

Application native **macOS 14+ (Apple Silicon)** vivant dans la barre des menus avec fenêtre principale SwiftUI + Swift `Charts`. Elle centralise tous tes quotas IA, tes **crédits API offerts & clés API regroupés par organisation**, leurs **dates de validité / expiration**, et fait remonter au bon moment les **projets et tâches à lancer en mode passif** avant que tes quotas ou crédits ne périment.

## Couverture complète

### Anthropic (multi-profils)
- **État de Claude Code** — Le badge du compte et la jauge suivent le quota Hebdo. Si Fable est épuisé, les autres modèles peuvent encore utiliser le solde hebdomadaire. Les crédits API et Duet ont leurs propres soldes.
- **Si le quota hebdomadaire manque sur le web**, AIM interroge Claude Code via CodexBar avec la configuration du profil concerné. Les autres comptes conservent leur relevé web. Une session web expirée reste à renouveler dans CodexBar pour les crédits Duet.
- **Si les deux sources échouent**, AIM peut afficher le dernier relevé local du même profil pendant 24 h au maximum, jusqu’au prochain reset. La carte indique sa provenance et son âge. Ce relevé ne déclenche aucun lancement automatique. Sans relevé valable, la carte affiche « Hebdo inconnu ».
- **Profils** : un profil `claude` (`~/.claude`) par défaut. Chaque compte supplémentaire s'ajoute dans Réglages › Anthropic avec son identifiant (ex. `claude-work`), son nom d'organisation Console et son dossier de configuration Claude Code (`~/.claude-work`, passé via `CLAUDE_CONFIG_DIR`).
- **Abonnements & Claude Code** : relevés en parallèle via CodexBar (`--source web` ou `--source cli` avec `CLAUDE_CONFIG_DIR`), incluant **Hebdo**, **Fable**, **Extra usage**, **Crédits de reset** (et date d'expiration), et **date de renouvellement**. Les sous-quotas dépendants comme **Fable** sont automatiquement plafonnés par le quota **Hebdo** parent (et bloqués / exclus des marges et alertes passives dès que l'Hebdo est épuisé).
- **Crédits API offerts & prépayés par organisation** : lecture en direct de la Console Anthropic (`codexbar --provider claudeplatform`) sur plusieurs navigateurs en parallèle (Firefox, Safari, Chrome) ainsi que par cookie `sessionKey` optionnel par profil dans Réglages › Anthropic (trousseau ou `ANTHROPIC_CONSOLE_COOKIE[_SUFFIXE]`). Chaque organisation détectée est rattachée au bon profil et mise en cache SQLite séparément, avec séparation stricte entre **crédits offerts** (restant / dépensé / date d'expiration) et **prépayé acheté**.
- **API Admin Anthropic par organisation (optionnel)** : une clé `sk-ant-admin…` par profil (trousseau, ou variables `ANTHROPIC_ADMIN_KEY` pour `claude` et `ANTHROPIC_ADMIN_KEY_<SUFFIXE>` pour `claude-<suffixe>`) récupère toutes les clés actives (`/v1/organizations/api_keys`), les workspaces/scopes (`/v1/organizations/workspaces`) et les coûts par workspace (`/v1/organizations/cost_report`).
- **Essai Claude Duet par compte** : suivi dédié avec date de fin d'essai et ouverture directe de `Claude Duet.app`.
- **Lancement natif par profil** : injecte automatiquement `CLAUDE_CONFIG_DIR` pour les profils supplémentaires.

### Clés API & Export JSON pour agents (`~/.local/share/AIM/quotas.json`)
- **Onglet Clés & Crédits API** : sépare clairement les **Crédits offerts** à consommer avant expiration (regroupés par organisation avec le tableau complet de leurs clés) et la section **Clés payées (prépayé)** (OpenAI, xAI, Gemini payé) suivies à part sans gonfler les totaux promotionnels ni déclencher d'alertes de dépense.
- **Détection locale lecture seule** : repère les clés présentes dans les fichiers `env` et `*.env` d'un dossier configurable (`~/.config/aim` par défaut, Réglages › Projets & Passif), n'en garde que l'indice masqué et permet de les associer en un clic à leur pool. Le fichier `env` de ce dossier sert aussi de source de repli pour les clés API.
- **Export live sans secret** : écrit atomiquement `~/.local/share/AIM/quotas.json` (`0600`) à chaque actualisation (schéma v2 avec `api_credit_pools` offerts et `paid_api_keys` séparés) afin que n'importe quel outil ou script connaisse le pool promotionnel recommandé, le solde restant, la date d'expiration et le fichier `.env` associé (aucune clé brute n'est jamais écrite).

### Google & Gemini
- **Antigravity (`agy usage --json`)** : sépare *Antigravity · Gemini* (5 h + Hebdo) et *Antigravity · Claude / GPT* (5 h + Hebdo).
- **Gemini Web** (`codexbar --provider gemini --source web`) : quotas 5 h + Hebdo en direct.
- **Gemini · OpenClaw** : suivi dédié distinct d'Antigravity et Web (édition rapide % / cycle / date de reset / date de validité / sonde shell).
- **Google Cloud Credits & API Gemini** : lecture en direct via `codexbar --provider googledeveloper` (`me.developers.google.com/benefits`), validation `/v1beta/models` et détection des clés locales. Quand les crédits Google Cloud Developer remontent en direct, les clés locales Gemini y sont rattachées sans doublon avec le compteur manuel `100 $/mois`, tandis que le solde prépayé AI Studio reste suivi séparément.

### OpenAI, xAI / Grok & Autres outils
- **ChatGPT / Codex** (`codexbar --provider codex` avec repli `~/.codex/sessions`, et comptes secondaires OpenClaw) : quota Hebdo en direct, solde de crédits et **crédit de réinitialisation complète gratuit** avec sa date d'expiration.
- **Organisations API OpenAI (multi-comptes, crédits abonnement & prépayé)** : chaque compte ChatGPT Pro / Business peut rattacher son organisation API (`openai-api`, `openai-openclaw`…) avec lecture en direct des **crédits accordés (`credit_grants`)** depuis les sessions navigateur **Firefox** et **Safari** (séparation exacte entre crédits offerts/abonnement multi-tranches et solde prépayé acheté, dates d'expiration exactes), validation `/v1/models` (`OPENAI_API_KEY` / `OPENAI_API_KEY_<SUFFIXE>`), lecture des dépenses et clés projets via `/v1/organization/costs` et `/v1/organization/projects` (`OPENAI_ADMIN_KEY` / `OPENAI_ADMIN_KEY_<SUFFIXE>`), échéances et export dans `api_credit_pools` de `quotas.json`.
- **Grok / Grok Build** (`grok usage --json`) : quota Hebdo, plan, suivi `payAsYouGo` et calcul de marge.
- **API xAI** (section *Clés payées*) : validation live (`XAI_API_KEY`), solde prépayé Management API (`XAI_MANAGEMENT_KEY`) et budget mensuel.
- **ElevenLabs** : lecture en direct via `/v1/user/subscription` (`ELEVENLABS_API_KEY` ou `XI_API_KEY`) — plan, crédits restants et date exacte de renouvellement.
- **Mammouth AI** (optionnel, Réglages › Budgets & Outils) : suivi d'abonnement (plan, % utilisé, date de reset et validité, crédits API inclus), validation `/v1/models` (`MAMMOUTH_API_KEY`) ou sonde shell personnalisée.

## Affichage, Échéances & Mode passif au bon moment
- **À utiliser maintenant** affiche les soldes qui risquent d’être perdus, par ordre d’échéance. Le bouton « Voir les suggestions » dévoile les autres capacités disponibles. Chaque action ouvre le profil concerné.
- **Lecture des quotas**. Chaque jauge indique le pourcentage restant et l’écart en points par rapport au solde attendu. Le survol donne le détail du calcul. Hebdo et Fable partagent une seule date de réinitialisation quand elles coïncident.
- **Comptes et crédits**. Survolez un nom de compte ou une adresse e-mail pour copier l’identifiant ou l’adresse. Un solde indisponible est indiqué par « Non relevé ». La barre latérale affiche le temps écoulé depuis la dernière collecte.
- **Jauges dans un seul sens** : la partie pleine est ce qui reste, le trait marque le solde attendu à ce stade du cycle avec une consommation régulière. Un solde inconnu affiche un tiret.
- **Couleurs réservées au risque de perte** : rouge pour une perte imminente (moins de 24 h), orange pour une perte probable au rythme actuel, vert pour une capacité disponible, bleu pour une consommation dans le rythme, gris pour un quota épuisé, bloqué ou sans relevé.
- **Bilan des cycles** (Historique) : part de quota restée inutilisée à chaque réinitialisation sur 30 jours, par compte ; un cycle sans relevé de clôture est marqué « données insuffisantes » et reste hors de la moyenne.
- **Focus hebdomadaire par défaut** : les quotas courts `5 h` (sessions) sont masqués par défaut pour concentrer les cartes, la barre des menus, les *Top marges* et le *Mode passif* sur les quotas hebdomadaires et mensuels (réactivable dans Réglages › Général).
- **Lancement natif dans iTerm2 Hotkey** : par défaut, lancer une session ouvre un nouvel onglet directement dans la fenêtre Hotkey iTerm2 (ou la fenêtre active) au lieu d'empiler de nouvelles fenêtres.
- **Onglet Échéances** : vue chronologique de toutes les dates de validité, fins d'essai, renouvellements de crédits et prochains resets.
- **File Mode Passif & Studio Review** : capture en 1 ligne depuis la barre des menus (`Entrée`), lecture directe sans écriture des tâches `a_faire` et `a_l_arret` de Studio Review (`~/.local/share/studio-review/` et `~/.config/studio-review/studio-review.toml`, hors vidéos publiées), et scan lecture seule des dossiers projets configurés (`~/Coding` par défaut) (`REPRISE.md`, `TACHES.md`, `ROADMAP.md`, `TODO.md`, `IDEES.md`, projets dormants, `FIXME`/`BUG`).
- **Moteur d'opportunités + notifications macOS** : détecte quand un quota/crédit/essai approche de son reset ou expiration avec du reste inutilisé, associe la meilleure tâche passive (notes manuelles ou chantiers Studio Review, selon affinité et effort), l'affiche en bandeau et peut envoyer une notification macOS native dédupliquée.
- **Auto-pilote anti-gâchis (optionnel)** : quand activé, lance automatiquement les tâches explicitement cochées **Auto** dans un nouvel onglet de ta fenêtre Hotkey iTerm2 avec le brief envoyé directement au CLI (`claude`, `codex`, `grok`, `agy`, `gemini`) dès qu'un quota hebdomadaire approche son reset (par défaut `≤ 12 h` et `≥ 15 %` restant), limité à 1 lancement par compte et par cycle, avec historique persistant et notification macOS.

## Prérequis

- macOS 14+ sur Apple Silicon, Swift 5.9+.
- [CodexBar](https://github.com/steipete/CodexBar) pour la plupart des relevés ; les CLI `agy`, `grok` et `gh` sont facultatives. Sans aucune source disponible, l'app affiche des données de démonstration.

## Installer et mettre à jour

[Télécharger AIM.dmg pour Mac Apple Silicon](https://github.com/Pedro5000/aim/releases/latest/download/AIM.dmg), puis glisser AIM dans Applications. Le certificat de signature est propre à AIM et la distribution n’est pas notariée par Apple. macOS peut demander une autorisation à la première ouverture.

À partir de la version 3.1.0, AIM vérifie la dernière version stable au lancement. Le bouton en bas de la barre latérale ou la flèche dans le menu d’AIM vérifie à nouveau, installe la mise à jour disponible et relance l’application. Le téléchargement et l’installation nécessitent un clic. AIM vérifie la signature du DMG et celle de l’application avant de remplacer la version en cours.

Pour publier, incrémenter les deux versions dans `scripts/build-app.sh`, lancer `swift test` puis `scripts/package-release.sh` avec le certificat de distribution d’origine. Joindre `dist/AIM.dmg` et `dist/version.txt` à la release stable GitHub portant le tag `vX.Y.Z` correspondant à la version du bundle.

## Compiler, tester et installer

```bash
swift test
./scripts/build-app.sh --install
```
