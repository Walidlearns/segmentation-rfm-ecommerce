# Segmentation RFM d'une base clients e-commerce

**SQL (DuckDB) · Power BI · DAX**

**22 % des clients génèrent 68 % du chiffre d'affaires.** À partir d'un million de lignes de vente brutes, ce projet nettoie les données en SQL, note chaque client selon sa récence, sa fréquence et son montant d'achat (RFM), puis présente 7 segments dans un tableau de bord Power BI interactif.

![Démonstration du tableau de bord : un clic sur un segment filtre toute la page](images/demo_interactive.gif)

*Un clic sur un segment met à jour les indicateurs, le graphique et la table.*

[Télécharger le rapport Power BI (.pbix)](powerbi/segmentation_rfm.pbix) ·  [Voir le rapport en PDF](powerbi/segmentation_rfm.pdf) ·  [Lire le script SQL](sql/segmentation_rfm.sql)

## Résultats

| Segment | Clients | Part des clients | Part du CA | CA moyen |
| --- | ---: | ---: | ---: | ---: |
| Champions | 1 278 | 21,8 % | 68,0 % | 9 080 £ |
| Fidèles | 702 | 12,0 % | 10,7 % | 2 612 £ |
| À risque | 831 | 14,2 % | 9,4 % | 1 923 £ |
| À potentiel | 641 | 11,0 % | 4,6 % | 1 231 £ |
| Dormants | 1 511 | 25,8 % | 3,6 % | 411 £ |
| À surveiller | 522 | 8,9 % | 2,8 % | 927 £ |
| Nouveaux | 367 | 6,3 % | 0,8 % | 380 £ |

Deux segments sont proposés pour une action, chacune mesurée contre un groupe témoin :

- **À risque, à reconquérir** : 14 % des clients et 9 % du CA, mais un dernier achat qui date d'environ un an (médiane de 373 jours).
- **À potentiel, à développer** : des clients récents qui commandent encore peu.

## Le tableau de bord Power BI

### Page 1 : les segments

![Page Segmentation RFM](images/segmentation.png)

### Page 2 : la qualité des données

![Page Qualité des données](images/qualite_donnees.png)

### Mesures DAX

La part de chaque segment compare le segment affiché au total de la table. `ALL` retire le filtre du segment pour obtenir ce total :

```dax
Nb clients = COUNTROWS(segments_rfm)

CA total = SUM(segments_rfm[revenue])

CA moyen = DIVIDE([CA total], [Nb clients])

Part clients = DIVIDE([Nb clients], CALCULATE([Nb clients], ALL(segments_rfm)))

Part CA = DIVIDE([CA total], CALCULATE([CA total], ALL(segments_rfm)))
```

## La démarche en SQL

1. **Mesurer les anomalies** du fichier brut : 23 % des lignes n'ont pas d'identifiant client, et une même ligne peut cumuler plusieurs anomalies.
2. **Nettoyer** : de 1 067 371 à 776 596 lignes (−27 %). Les codes qui ne sont pas des produits (frais de port, remises, tests) sont exclus après vérification, car certains vrais produits ont aussi un code atypique.
3. **Résumer** chaque client en une ligne : nombre de commandes, CA et récence.
4. **Noter** de 1 à 5 avec `NTILE(5)`, avec un critère de départage pour un résultat reproductible.
5. **Segmenter** avec un `CASE WHEN`, où la première règle vraie l'emporte :

| Segment | Règle |
| --- | --- |
| Champions | R ≥ 4, F ≥ 4 et M ≥ 4 |
| Nouveaux | 1 seule commande, il y a 90 jours ou moins |
| Fidèles | F ≥ 4 et R ≥ 3 |
| À risque | R ≤ 2 et F ≥ 3 |
| Dormants | R ≤ 2 |
| À potentiel | R ≥ 4 et F ≤ 3 (hors Nouveaux) |
| À surveiller | R = 3 et F ≤ 3 (hors Nouveaux) |

## Limites

- **Clients anonymes exclus** : les lignes sans identifiant représentent 15,4 % du CA hors annulations.
- **Annulations non déduites** : les factures d'annulation sont retirées, mais pas l'achat d'origine. Le CA est donc surestimé d'environ 6 %.
- **Un client atypique** : 21 % du CA d'« À potentiel » vient d'un seul achat, annulé 12 minutes plus tard (client 16446).
- **Notes relatives** : `NTILE` crée des groupes de même taille. Des clients à une seule commande reçoivent donc F = 1 ou F = 2.
- **Taux de contact supposés** : les 60 % et 70 % de clients joignables affichés dans le rapport sont des hypothèses.

## Reproduire le projet

1. Télécharger [Online Retail II](https://archive.ics.uci.edu/dataset/502/online+retail+ii) et réunir ses deux feuilles dans un seul fichier `data/online_retail_II.csv`.
2. Lancer `sql/segmentation_rfm.sql` avec [DuckDB](https://duckdb.org) depuis la racine du projet : il recrée `data/segments_rfm.csv`.
3. Ouvrir `powerbi/segmentation_rfm.pbix` avec Power BI Desktop. Pour actualiser les données, indiquer le nouveau chemin du CSV dans **Paramètres de la source de données**.

## Contexte et source

Projet réalisé dans le cadre du MSc 2 Manager en Data Marketing. 

Données : Chen, D. (2012). *Online Retail II*. UCI Machine Learning Repository. https://doi.org/10.24432/C5CG6D, licence CC BY 4.0. Le fichier `data/segments_rfm.csv` en est dérivé.
