# AIM — AI Meter / AI Monitor

Application native **macOS 14+ (Apple Silicon)** vivant dans la barre des menus avec fenêtre principale SwiftUI + Swift `Charts`. Elle centralise tous tes quotas IA, tes **crédits API offerts & clés API regroupés par organisation**, leurs **dates de validité / expiration**, et fait remonter au bon moment les **projets et tâches à lancer en mode passif** avant que tes quotas ou crédits ne périment.

## Couverture complète

### Anthropic (multi-profils)
- **Profils** : un profil `claude` (`~/.claude`) par défaut. Chaque compte supplémentaire s'ajoute dans Réglages › Anthropic avec son identifiant (ex. `claude-work`), son nom d'organisation Console et son dossier de configuration Claude Code (`~/.claude-work`, passé via `CLAUDE_CONFIG_DIR`).
- **Abonnements & Claude Code** : relevés en parallèle via CodexBar (`--source web` ou `--source cli` avec `CLAUDE_CONFIG_DIR`), incluant **Hebdo**, **Fable**, **Extra usage**, **Crédits de reset** (et date d'expiration), et **date de renouvellement**.
- **Crédits API offerts & prépayés par organisation** : lecture en direct de la Console Anthropic (`codexbar --provider claudeplatform`). L'organisation active est rattachée au bon profil par son e-mail ou son nom, mise en cache SQLite par organisation (changer d'org dans la Console synchronise chaque org sans écraser les autres), avec séparation stricte entre **crédits offerts** (restant / dépensé / date d'expiration) et **prépayé acheté**.
- **API Admin Anthropic par organisation (optionnel)** : une clé `sk-ant-admin…` par profil (trousseau, ou variables `ANTHROPIC_ADMIN_KEY` pour `claude` et `ANTHROPIC_ADMIN_KEY_<SUFFIXE>` pour `claude-<suffixe>`) récupère toutes les clés actives (`/v1/organizations/api_keys`), les workspaces/scopes (`/v1/organizations/workspaces`) et les coûts par workspace (`/v1/organizations/cost_report`).
- **Essai Claude Duet par compte** : suivi dédié avec date de fin d'essai et ouverture directe de `Claude Duet.app`.
- **Lancement natif par profil** : injecte automatiquement `CLAUDE_CONFIG_DIR` pour les profils supplémentaires.

### Clés API & Export JSON pour agents (`~/.local/share/AIM/quotas.json`)
- **Onglet Clés & Crédits API** : regroupe pour chaque organisation ses crédits offerts, son prépayé et le tableau complet de ses clés (nom, indice masqué `sk-ant-…`, compte lié, scope, expiration, date de création, coût et solde du pool).
- **Détection locale lecture seule** : repère les clés présentes dans les fichiers `env` et `*.env` d'un dossier configurable (`~/.config/aim` par défaut, Réglages › Projets & Passif), n'en garde que l'indice masqué et permet de les associer en un clic à leur organisation. Le fichier `env` de ce dossier sert aussi de source de repli pour les clés API.
- **Export live sans secret** : écrit atomiquement `~/.local/share/AIM/quotas.json` (`0600`) à chaque actualisation afin que n'importe quel outil ou script connaisse le pool recommandé, le solde restant, la date d'expiration et le fichier `.env` associé (aucune clé brute n'est jamais écrite).

### Google & Gemini
- **Antigravity (`agy usage --json`)** : sépare *Antigravity · Gemini* (5 h + Hebdo) et *Antigravity · Claude / GPT* (5 h + Hebdo).
- **Gemini Web** (`codexbar --provider gemini --source web`) : quotas 5 h + Hebdo en direct.
- **Gemini · OpenClaw** : suivi dédié distinct d'Antigravity et Web (édition rapide % / cycle / date de reset / date de validité / sonde shell).
- **API Gemini · 100 $/mois & Google Cloud Credits** : validation `/v1beta/models`, détection des clés locales (dossier `.env` configuré), suivi sur plafond 100 $/mois et lecture live `codexbar --provider googledeveloper`.

### OpenAI & xAI / Grok
- **ChatGPT / Codex** (`codexbar --provider codex` avec repli `~/.codex/sessions`) : quota Hebdo en direct, solde de crédits et **crédit de réinitialisation complète gratuit** avec sa date d'expiration.
- **Grok / Grok Build** (`grok usage --json`) : quota Hebdo, plan, suivi `payAsYouGo` et calcul de marge.
- **API xAI** : clé, Management prepaid balance et budget mensuel.

## Échéances & Mode passif au bon moment
- **Onglet Échéances** : vue chronologique de toutes les dates de validité, fins d'essai, renouvellements de crédits et prochains resets.
- **File Mode Passif** : capture en 1 ligne depuis la barre des menus (`Entrée`), ou scan lecture seule des dossiers projets configurés (`~/Coding` par défaut) (`REPRISE.md`, `TACHES.md`, `ROADMAP.md`, `TODO.md`, `IDEES.md`, projets dormants, `FIXME`/`BUG`).
- **Moteur d'opportunités + notifications macOS** : détecte quand un quota/crédit/essai approche de son reset ou expiration avec du reste inutilisé, associe la meilleure tâche passive (selon affinité et effort), l'affiche en bandeau et peut envoyer une notification macOS native dédupliquée.

## Prérequis

- macOS 14+ sur Apple Silicon, Swift 5.9+.
- [CodexBar](https://github.com/steipete/CodexBar) pour la plupart des relevés ; les CLI `agy`, `grok` et `gh` sont facultatives. Sans aucune source disponible, l'app affiche des données de démonstration.

## Compiler, tester et installer

```bash
swift test
./scripts/build-app.sh --install
```
