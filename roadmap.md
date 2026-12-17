# Roadmap

## Découverte publique
- [x] Corriger le sitemap statique sans inclure les pages privées ou inexistantes
- [x] Ajouter llms.txt avec des liens vers les pages publiques
- [x] Vérifier les fichiers servis et les tests de découverte (14 pages, 4 tests réussis)

## Assistants IA (AEO)
- [x] Ajouter llms-full.txt, ouvrir robots.txt aux assistants IA sans les espaces privés
- [x] Ajouter les questions-réponses visibles sur l’accueil, alignées avec les données de la page
- [x] Créditer 2KK Technologie et les fonctions clés dans les données structurées

## Nettoyage des doublons
- [x] Vérifier et retirer les anciens composants non référencés
- [x] Regrouper le défilement par ancre identique entre l’accueil et À propos
- [x] Vérifier les tests, la navigation et l’absence d’erreurs (17 tests réussis, ancres et clic vérifiés)

## Verrouillage des notes
- [x] Verrouiller les notes en base et imposer une correction motivée par la direction
- [x] Enregistrer un audit immuable et isolé par école, avec alertes de changements suspects
- [x] Adapter la saisie, ajouter le journal de direction et la clôture de période
- [x] Tester les règles de verrouillage, d’audit et d’isolation (tests serveur réussis, dix écoles)
- [ ] Vérifier la saisie, les corrections et le journal dans une session direction (session externe indisponible)

## Terminé
- [x] Calculer les scores réels par école et par trimestre (50/25/25), avec palmarès annuel au 3e trimestre
- [x] Publier uniquement le Top 10 par trimestre et par pays, avec badges officiels
- [x] Créer `/palmares` et l’ajouter à la navigation, au pied de page et au plan du site
- [x] Ajouter le module privé du directeur : score sur 100, rangs, critères et conseils
- [x] Actualiser les classements chaque nuit et enregistrer les bulletins générés
- [x] Vérifier les calculs, les droits publics et les parcours publics sur ordinateur et mobile

## Attente utilisateur
- [ ] Tester le module privé dans l’aperçu avec une session directeur
- [ ] Confirmer la pondération du score (50/25/25 utilisée en attendant)

## Archivage des élèves — Project monitoring
- [x] Contrôler la limite du forfait lors des restaurations, y compris les modifications directes
- [x] Exclure les archivés des listes actives, des classes, de la saisie et des compteurs
- [x] Vérifier les six règles de restauration en base (changements de test annulés), les 24 tests existants et les listes dans le navigateur avec des données simulées
- [ ] Vérifier ces parcours avec une session direction réelle (connexion externe indisponible)
