# Infos système

Script AutoHotkey pour Windows : un tableau de bord s'affiche par-dessus l'écran tant que tu maintiens un raccourci.

- **CPU** (avec l'appli qui en prend le plus), **GPU**, **température CPU**, **RAM** : valeur + courbe de la dernière minute
- **Réseau** : débits montant / descendant, signal Wi-Fi
- **Batterie** : %, watts, temps restant, santé, cycles
- **Applis** qui prennent le plus de RAM
- **Stockage** : anneau par catégorie (système, applis, jeux, images, vidéos, musique, documents, téléchargements), tous les disques internes réunis
- **Claude** (optionnel) : utilisation de la session de 5 h et de la semaine, si Claude Code est installé et connecté

## Installation

1. Installe **AutoHotkey v2** : https://www.autohotkey.com
2. Télécharge ce dépôt (**Code > Download ZIP**) et décompresse-le où tu veux.
3. Double-clique sur `infos-systeme.ahk`. Une icône **H** apparaît près de l'horloge et un `config.ini` est créé.
4. Pour qu'il se lance avec Windows : clic droit sur l'icône **H** > **Lancer au démarrage**.

## Bon à savoir

- Le détail du **stockage** par catégorie a besoin de **PowerShell 7** (`winget install Microsoft.PowerShell`). L'analyse tourne en tâche de fond 1 min après le lancement puis toutes les 6 h. Sans PowerShell 7, seuls l'espace libre et l'espace total s'affichent.
- La **température CPU** dépend de ce que le PC expose à Windows : sur certains PC elle reste vide.
- La carte **Claude** lit le jeton de Claude Code (`%USERPROFILE%\.claude\.credentials.json`) sans le modifier. Quand il expire, le script lance `claude` caché quelques secondes pour le renouveler. Pour la masquer : `claude=non` dans `config.ini`.
- Rien n'est envoyé ailleurs que vers l'API d'Anthropic (carte Claude).

## Choisir le raccourci

Clic droit sur l'icône **H** > **Modifier la config**, change `raccourci=`, enregistre, puis clic droit > **Reload Script**.

| Touche(s) | À écrire |
|---|---|
| Win + Maj + I | `#+i` (par défaut) |
| Ctrl + Maj + F1 | `^+F1` |
| Verr. Maj + I | `CapsLock & i` |
| Touche Copilot | `+#F23` |
| AltGr + Copilot | `<^>!+#F23` |

Symboles : `#` Win, `+` Maj, `^` Ctrl, `!` Alt, `<^>!` AltGr. Liste des noms de touches : https://www.autohotkey.com/docs/v2/KeyList.htm

`mode=maintenir` : visible tant que tu gardes la touche enfoncée. `mode=basculer` : un appui affiche, un autre cache. Échap ferme toujours.

## Licence

MIT
