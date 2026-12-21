# Infusion

Garde votre Mac éveillé, bouge la souris et suit vos horaires.

Infusion est une app de barre des menus pour macOS 13 et plus, réécrite en Swift à partir de [Caffeine](https://github.com/domzilla/Caffeine). Elle ajoute deux fonctions :

- **Bouger la souris** : un mouvement minuscule, aller-retour, quand vous êtes inactif, pour que Teams, Slack ou une session à distance ne vous indiquent pas comme absent.
- **Programmation** : des plages horaires (par ex. 9 h → 18 h, du lundi au vendredi) pendant lesquelles Infusion s'active toute seule.

## Utilisation

- **Clic** sur la tasse : active ou désactive Infusion (tasse pleine = active, tasse fumante = active et bouge la souris).
- **Clic droit** (ou ⌃/⌥-clic) : menu avec « Activer pendant… », « Bouger la souris », « Suivre la programmation », Réglages.

### Réglages

| Onglet | Options |
| --- | --- |
| Général | ouverture à la connexion, activation au lancement, durée d'un clic, laisser l'écran s'éteindre |
| Souris | activer, délai (15 s → 4 min), amplitude (1 à 20 px), seulement quand vous êtes absent, autorisation, test |
| Programmation | activer, plages multiples (heure de début, de fin, jours), plages de nuit (22 h → 6 h) |

### Règles de la programmation

- Au début d'une plage, Infusion s'active ; à la fin, elle se désactive si c'est la plage qui l'avait activée.
- Si vous la désactivez pendant une plage, elle reste désactivée jusqu'à la plage suivante.
- Si vous l'activez vous-même, elle reste active après la fin de la plage.
- Une minuterie en cours n'est remplacée par une plage que si la plage se termine plus tard.
- Une plage dont la fin est avant le début se termine le lendemain ; début = fin signifie 24 h.

## Fonctionnement

- Éveil : assertion IOKit `PreventUserIdleDisplaySleep` (ou `PreventUserIdleSystemSleep` si l'écran peut s'éteindre) et `IOPMAssertionDeclareUserActivity` toutes les 10 s, comme Caffeine.
- Souris : `CGEvent` `mouseMoved` posté sur le flux HID, puis retour à la position d'origine. Jamais pendant un glisser-déposer. Nécessite une autorisation (voir Compilation).
- Quand l'écran est verrouillé ou éteint, l'économiseur d'écran actif ou une autre session utilisateur au premier plan : la souris ne bouge plus et l'écran peut s'éteindre, mais le Mac reste éveillé.
- Notifications distribuées `com.fredou77.infusion.activation` / `.deactivation`.

## Compilation

Ouvrir `Infusion.xcodeproj` dans Xcode 16 ou plus et choisir votre équipe dans *Signing & Capabilities*. Avec une signature stable, macOS garde l'autorisation de contrôle entre deux compilations.

Sur macOS 27.3 et plus, l'autorisation de bouger la souris se donne dans Réglages Système › Confidentialité et sécurité › **Ignorer les protections du système et des apps** (avant 27.3 : **Accessibilité**).

## Tests

`swift test` vérifie le calcul des plages horaires. GitHub compile l'app et lance ces tests à chaque modification.

## Confidentialité

Infusion ne collecte aucune donnée et ne se connecte pas à Internet. Voir la [politique de confidentialité](https://fredou77.github.io/infusion/privacy.html).

L'app est en bac à sable (App Sandbox), comme l'exige le Mac App Store.

## Licence

MIT. Basée sur Caffeine, © 2006-2018 Tomas Franzén (Lighthead Software), © 2018 Michael Jones (IntelliScape Computer Solutions).
