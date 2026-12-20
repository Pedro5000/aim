# AIM — AI Meter / AI Monitor

Application native **macOS 14+ (Apple Silicon)** vivant dans la barre des menus avec fenêtre principale SwiftUI + Swift `Charts`. Elle centralise tous tes quotas IA, tes **crédits API offerts & clés API regroupés par organisation**, leurs **dates de validité / expiration**, et fait remonter au bon moment les **projets et tâches à lancer en mode passif** avant que tes quotas ou crédits ne périment.

## Couverture complète

### Anthropic (multi-profils)
- **Profils** : un profil `claude` (`~/.claude`) par défaut. Chaque compte supplémentaire s'ajoute dans Réglages › Anthropic avec son identifiant (ex. `claude-work`), son nom d'organisation Console et son dossier de configuration Claude Code (`~/.claude-work`, passé via `CLAUDE_CONFIG_DIR`).
- **Abonnements & Claude Code** : relevés en parallèle via CodexBar (`--source web` ou `--source cli` avec `CLAUDE_CONFIG_DIR`), incluant **Hebdo**, **Fable**, **Extra usage**, **Crédits de reset** (et date d'expiration), et **date de renouvellement**. Les sous-quotas dépendants comme **Fable** sont automatiquement plafonnés par le quota **Hebdo** parent (et bloqués / exclus des marges et alertes passives dès que l'Hebdo est épuisé).
- **Crédits API offerts & prépayés par organisation** : lecture en direct de la Console Anthropic (`codexbar --provider claudeplatform`). L'organisation active est rattachée au bon profil par son e-mail ou son nom, mise en cache SQLite par organisation (changer d'org dans la Console synchronise chaque org sans écraser les autres), avec séparation stricte entre **crédits offerts** (restant / dépensé / date d'expiration) et **prépayé acheté**.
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
- **API Gemini · 100 $/mois & Google Cloud Credits** : validation `/v1beta/models`, détection des clés locales (dossier `.env` configuré), suivi sur plafond 100 $/mois et lecture live `codexbar --provider googledeveloper`.

### OpenAI, xAI / Grok & Autres outils
- **ChatGPT / Codex** (`codexbar --provider codex` avec repli `~/.codex/sessions`) : quota Hebdo en direct, solde de crédits et **crédit de réinitialisation complète gratuit** avec sa date d'expiration.
- **API OpenAI** (section *Clés payées*) : validation live `/v1/models` (`OPENAI_API_KEY`), dépenses mensuelles optionnelles via `/v1/organization/costs` (`OPENAI_ADMIN_KEY`), détection locale `.env` et suivi du solde prépayé.
- **Grok / Grok Build** (`grok usage --json`) : quota Hebdo, plan, suivi `payAsYouGo` et calcul de marge.
- **API xAI** (section *Clés payées*) : validation live (`XAI_API_KEY`), solde prépayé Management API (`XAI_MANAGEMENT_KEY`) et budget mensuel.
- **ElevenLabs** : lecture en direct via `/v1/user/subscription` (`ELEVENLABS_API_KEY` ou `XI_API_KEY`) — plan, crédits restants et date exacte de renouvellement.
- **Mammouth AI** (optionnel, Réglages › Budgets & Outils) : suivi d'abonnement (plan, % utilisé, date de reset et validité, crédits API inclus), validation `/v1/models` (`MAMMOUTH_API_KEY`) ou sonde shell personnalisée.

## Affichage, Échéances & Mode passif au bon moment
- **Focus hebdomadaire par défaut** : les quotas courts `5 h` (sessions) sont masqués par défaut pour concentrer les cartes, la barre des menus, les *Top marges* et le *Mode passif* sur les quotas hebdomadaires et mensuels (réactivable dans Réglages › Général).
- **Lancement natif dans iTerm2 Hotkey** : par défaut, lancer une session ouvre un nouvel onglet directement dans la fenêtre Hotkey iTerm2 (ou la fenêtre active) au lieu d'empiler de nouvelles fenêtres.
- **Onglet Échéances** : vue chronologique de toutes les dates de validité, fins d'essai, renouvellements de crédits et prochains resets.
- **File Mode Passif** : capture en 1 ligne depuis la barre des menus (`Entrée`), ou scan lecture seule des dossiers projets configurés (`~/Coding` par défaut) (`REPRISE.md`, `TACHES.md`, `ROADMAP.md`, `TODO.md`, `IDEES.md`, projets dormants, `FIXME`/`BUG`).
- **Moteur d'opportunités + notifications macOS** : détecte quand un quota/crédit/essai approche de son reset ou expiration avec du reste inutilisé, associe la meilleure tâche passive (selon affinité et effort), l'affiche en bandeau et peut envoyer une notification macOS native dédupliquée.
- **Auto-pilote anti-gâchis (optionnel)** : quand activé, lance automatiquement les tâches explicitement cochées **Auto** dans un nouvel onglet de ta fenêtre Hotkey iTerm2 avec le brief envoyé directement au CLI (`claude`, `codex`, `grok`, `agy`, `gemini`) dès qu'un quota hebdomadaire approche son reset (par défaut `≤ 12 h` et `≥ 15 %` restant), limité à 1 lancement par compte et par cycle, avec historique persistant et notification macOS.

## Secrets

- **Où vivent les clés** : dans le Trousseau macOS, service `com.aim.monitor`, une entrée par clé (Réglages › Clés API). AIM ne les écrit jamais en clair : ni dans SQLite, ni dans `quotas.json`, ni dans les fichiers `.env`. Le lancement d'une session lit la clé au trousseau au moment du lancement.
- **Sources de repli** : une clé absente du trousseau est cherchée dans les variables d'environnement héritées par l'app (`OPENAI_API_KEY`, `ELEVENLABS_API_KEY`…), puis dans le fichier `env` du dossier configuré. Les autres `*.env` du dossier ne servent qu'à afficher l'indice masqué.
- **Trousseau uniquement** (Réglages › Clés API, désactivé par défaut) : AIM ne lit plus ni l'environnement ni aucun fichier du dossier `.env`. Utile si l'app est lancée depuis un terminal dont l'environnement contient des clés qu'on ne veut pas lui confier. Diagnostic indique le mode actif.
- **Importer dans le trousseau** : une clé trouvée dans l'environnement ou un `.env` se copie au trousseau d'un clic (Réglages › Clés API, ou l'icône de clé dans la liste des clés locales). La valeur n'est jamais affichée et la source n'est pas modifiée : retire ensuite la variable ou le fichier toi-même. Une clé Admin Anthropic doit d'abord être rattachée à son profil ; une valeur différente déjà au trousseau n'est pas écrasée.

## Prérequis

- macOS 14+ sur Apple Silicon, Swift 5.9+.
- [CodexBar](https://github.com/steipete/CodexBar) pour la plupart des relevés ; les CLI `agy`, `grok` et `gh` sont facultatives. Sans aucune source disponible, l'app affiche des données de démonstration.

## Compiler, tester et installer

```bash
swift test
./scripts/build-app.sh --install
```
