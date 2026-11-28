# Retirer un élève noté sans effacer ses notes

## Problème confirmé
Le verrouillage des notes interdit toute suppression de note. Supprimer un élève qui a des notes échoue donc toujours, alors que le message de confirmation promet de supprimer ses notes.

Autoriser la suppression effacerait les notes et leur historique. Cela rouvrirait la porte à la manipulation des notes.

## Ce qui sera fait
- Les élèves qui ont des notes seront **archivés** au lieu d'être supprimés. Archiver retire l'élève des listes, des classes et du nombre d'élèves de votre forfait. Ses notes et leur historique sont conservés.
- Les élèves sans aucune note pourront toujours être supprimés définitivement, comme aujourd'hui.
- Sur la fiche d'un élève noté, le bouton « Supprimer » deviendra « Archiver », avec un message clair. Un filtre « Archivés » permettra de retrouver ces élèves et de les restaurer.

## Détails techniques
- Migration : ajout de `students.archived_at timestamptz` et de `archived_by` ; ajout de la fonction RPC `archive_student(_id)` en SECURITY DEFINER (vérifications : admin de l'école, `search_path = public`) ; exclusion des élèves archivés dans `enforce_student_plan_limit`.
- Students.tsx : filtre `archived_at is null` par défaut ; DeleteConfirmButton conservé pour les élèves sans notes, bouton d'archivage pour les autres.
- Relancer scripts/test-rls.sh ; ajouter un test : la suppression d'un élève noté reste refusée, son archivage réussit.
