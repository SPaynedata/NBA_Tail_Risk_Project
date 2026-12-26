# NBA Scoring Tail-Risk & Shot-Zone Archetypes (SQLite)

A reproducible, leakage-free SQLite pipeline measuring empirical NBA scoring downside (**VaR 95% / 99%** and **Expected Shortfall**) from rolling 10-game prior baselines (`ROWS BETWEEN 10 PRECEDING AND 1 PRECEDING`) and testing whether seasonal shot-location archetypes explain tail risk across **1996–97 through partial 2026–27**.

## Summary
* **Ex-ante conditioning changes the sign (`03`):** Conditioning on realized `MIN >= 25` produces a positive mean shock (`+1.47`) due to post-game censoring (injury exits, foul trouble, blowouts), whereas lagged `prior_10_avg_min >= 25` (`C_lagged_25+_avg`) yields `-0.29` and deepens `ES_95` to `-13.33`.
* **Shot mix shifts raw downside (`05c`, `06c`):** Across 671,781 conditioned games, `HYBRID` (`ES_95 = -12.36`, `ES_99 = -16.75`) and `MID_RANGE_CREATOR` (`-12.11`, `-16.43`) carry the heaviest raw point tails, while `RIM_PAINT` overtakes `PERIMETER_3PT` at the 99% cutoff (`-14.44` vs. `-14.28`).
* **Extreme volatility concentrates in shot creators (`06d`):** Among the 500 most volatile player-seasons (`n_obs >= 30`), `MID_RANGE_CREATOR` (`47.2%`) and `HYBRID` (`29.6%`) make up `76.8%` of the cohort.
* **Stars vs. resilience flips by metric (`07a`, `07b`):** Under ex-ante `20+ PPG / 25+ MPG` and `n_obs >= 30` gates (excluding `LOW_VOLUME`), `RIM_PAINT` posts the steepest raw shock (Giannis Antetokounmpo `2022-23` at `-31.43`), whereas `PERIMETER_3PT` (Kemba Walker `2019-20` at `-95.9%`) and `MID_RANGE_CREATOR` (Joel Embiid `2019-20` at `-93.6%`) show the sharpest relative tail drops.

## Repository Layout
```text
├── docs/
│   ├── methodology.md
│   └── results_07.md
├── fetchers/
│   ├── box_score_fetcher.py
│   └── shot_location_fetcher.py
├── sql/
│   ├── 01_duplicate_check.sql
│   ├── 02_minutes_and_outliers.sql
│   ├── 03_var_es_regimes.sql
│   ├── 04_player_tail_risk_leaderboard.sql
│   ├── 05a_shot_zone_reconciliation.sql
│   ├── 05b_assert_shot_locations_grain_and_conservation.sql
│   ├── 05c_archetype_tail_risk.sql
│   ├── 06a_early_vs_established.sql
│   ├── 06b_high_min_regimes.sql
│   ├── 06c_tail_95_vs_99.sql
│   ├── 06d_500_archetypes.sql
│   ├── 07a_highest_tail_risk_per_archetype.sql
│   └── 07b_lowest_tail_risk_per_archetype.sql
├── .gitignore
└── README.md
```

## Structural Decisions by File

### Python Fetchers (`fetchers/`)
* **`box_score_fetcher.py`:** Pulls 31 regular seasons (`1996-97` through partial `2026-27`) via `LeagueGameLog`, stamps `SEASON`, and replaces `player_box_scores` in `player_data.db` (`if_exists="replace"` to prevent append-duplication).
* **`shot_location_fetcher.py`:** Pulls `LeagueDashPlayerShotLocations` (`By Zone`, `Totals`), flattens two-level headers into uppercase SQL-safe columns, validates `keep_cols`, replaces `player_shot_locations`, and indexes `(PLAYER_ID, SEASON)`.

### SQL Pipeline (`sql/`)
* **`01_duplicate_check.sql`:** Validates grain uniqueness (`GAME_ID, PLAYER_ID` and `PLAYER_ID, GAME_DATE`), null counts, shooting-stat consistency, and `YYYY-MM-DD` date ordering.
* **`02_minutes_and_outliers.sql`:** Buckets minutes and checks high-scoring/low-minute outliers before imposing strict minute cutoffs.
* **`03_var_es_regimes.sql`:** Compares post-game minute regimes against lagged `prior_10_avg_min >= 25` using `UNION ALL` (so overlapping games aren't dropped) and career-continuous `PARTITION BY PLAYER_ID` windows.
* **`04_player_tail_risk_leaderboard.sql`:** Ranks career-windowed players (`n_obs >= 100`, `prior_10_avg_min >= 25`, `prior_10_avg_pts >= 20`) with row-level `NULLIF` baseline normalization to avoid `< -100%` hot-streak ratio artifacts.
* **`05a_shot_zone_reconciliation.sql`:** Audits season `FGA`/`FG3A` residuals between `player_box_scores` and `player_shot_locations` (flagging `box_fga IS NULL` or `ABS(diff) > 2`), documenting omitted backcourt heaves and tracking drift rather than dropping rows.
* **`05b_assert_shot_locations_grain_and_conservation.sql`:** Verifies 1:1 `(PLAYER_ID, SEASON)` uniqueness on `player_shot_locations` and confirms the `671,781` conditioned-shock conservation count.
* **`05c_archetype_tail_risk.sql`:** Classifies season shot-zone archetypes (`RIM_PAINT`, `PERIMETER_3PT`, `MID_RANGE_CREATOR`, `HYBRID`, plus `LOW_VOLUME` as a fringe/partial-season control), joins to `(PLAYER_ID, SEASON)` shocks, and quarantines unweighted ratio diagnostics.
* **`06a_early_vs_established.sql`:** Splits season shocks into `06_15_early` vs. `16_plus_established` to confirm baseline resets do not flip archetype rankings.
* **`06b_high_min_regimes.sql`:** Tests archetype ordering under lagged `A_core_min_25+` and `B_star_pts20_min25+`.
* **`06c_tail_95_vs_99.sql`:** Compares `VaR_95`/`ES_95` against `VaR_99`/`ES_99` and computes `tail_deepening_99_minus_95`.
* **`06d_500_archetypes.sql`:** Computes season-level `ES_95` (`n_obs >= 30`), takes the top 500 with deterministic `(PLAYER_ID, SEASON)` tie-breakers, and summarizes archetype share.
* **`07a_highest_tail_risk_per_archetype.sql` & `07b_lowest_tail_risk_per_archetype.sql`:** Core-star (`20+ PPG / 25+ MPG`, `n_obs >= 30`) top-5 most fragile and most resilient seasons per archetype, excluding `LOW_VOLUME`.

## Verified Run Snapshots

### 01, 02, 05a & 05b - Audits & Conservation
* **01 sanity query:** 0 anomalous rows returned.
* **02 Wembanyama spot check (`PTS >= 25`):** 101 rows returned.
* **05a reconciliation:** 2,042 flagged rows (largest visible `fga_diff`: Nikola Jokić `2024-25` `+22.0`, Stephen Curry `2016-17` `+19.0`).
* **05b conservation check:** `671,781` conditioned shock rows.

### 03 - Rotation Regimes
| Regime | n_obs | mean_shock | VaR_95_shock | ES_95_shock |
| --- | ---: | ---: | ---: | ---: |
| `A_core_rotation_25+` | 356,945 | 1.47 | -8.9 | -11.69 |
| `B_rotation_15+` | 560,938 | 0.69 | -8.9 | -11.57 |
| `C_lagged_25+_avg` | 342,413 | -0.29 | -10.6 | -13.33 |

### 04 - Player Tail-Risk Leaderboard (Top 5)
| RANK | PLAYER_NAME | n_obs | avg_baseline_pts | mean_shock | VaR_95_shock | ES_95_shock | ES_95_pct_of_tail_baseline |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | Jamal Crawford | 172 | 21.69 | -3.27 | -18.3 | -19.46 | -85.59 |
| 2 | Derrick Rose | 210 | 23.33 | -1.06 | -16.2 | -19.74 | -82.82 |
| 3 | Anfernee Simons | 128 | 22.73 | -1.36 | -17.7 | -20.36 | -81.53 |
| 4 | Fred VanVleet | 101 | 21.83 | -2.43 | -14.5 | -17.55 | -81.42 |
| 5 | Tony Parker | 176 | 22.08 | -2.40 | -14.5 | -17.86 | -81.03 |

### 05c - Shot-Zone Archetypes (Conservation Total: 671,781)
| Archetype | conditioned_games | player_seasons | mean_pts_shock | agg_pct_shock | VaR_95_pts_shock | ES_95_pts_shock | ES_95_unweighted_pct_shock | mean_pct_shock_unweighted_audit | worst_pct_shock |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `HYBRID` | 109,027 | 1,998 | 0.12 | 0.0098 | -9.5 | -12.36 | -0.7006 | 0.0842 | -1.0 |
| `MID_RANGE_CREATOR` | 219,590 | 3,761 | 0.07 | 0.0057 | -9.3 | -12.11 | -0.6943 | 0.0789 | -1.0 |
| `PERIMETER_3PT` | 96,787 | 1,845 | 0.15 | 0.0170 | -8.3 | -10.59 | -0.7880 | 0.1183 | -1.0 |
| `RIM_PAINT` | 201,773 | 3,574 | 0.15 | 0.0153 | -8.0 | -10.45 | -0.6985 | 0.0941 | -1.0 |
| `LOW_VOLUME` | 44,604 | 2,983 | 0.16 | 0.0649 | -3.9 | -5.07 | -0.9463 | 0.3951 | -1.0 |

### 06a - Early vs. Established Season Windows
| Archetype | season_window | conditioned_games | mean_pts_shock | ES_95_pts_shock |
| --- | --- | ---: | ---: | ---: |
| `HYBRID` | `06_15_early` | 19,911 | 0.26 | -12.16 |
| `HYBRID` | `16_plus_established` | 89,116 | 0.08 | -12.39 |
| `LOW_VOLUME` | `06_15_early` | 23,422 | 0.15 | -5.43 |
| `LOW_VOLUME` | `16_plus_established` | 21,182 | 0.17 | -4.58 |
| `MID_RANGE_CREATOR` | `06_15_early` | 37,534 | 0.16 | -11.52 |
| `MID_RANGE_CREATOR` | `16_plus_established` | 182,056 | 0.05 | -12.23 |
| `PERIMETER_3PT` | `06_15_early` | 18,412 | 0.39 | -10.15 |
| `PERIMETER_3PT` | `16_plus_established` | 78,375 | 0.09 | -10.68 |
| `RIM_PAINT` | `06_15_early` | 35,640 | 0.27 | -10.00 |
| `RIM_PAINT` | `16_plus_established` | 166,133 | 0.12 | -10.54 |

### 06b - Lagged High-Minute & Star Regimes
| Regime | Archetype | conditioned_games | avg_baseline_pts | mean_pts_shock | ES_95_pts_shock | ES_95_pct_of_baseline |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `A_core_min_25+` | `HYBRID` | 60,426 | 15.89 | -0.19 | -13.95 | -70.69 |
| `A_core_min_25+` | `MID_RANGE_CREATOR` | 127,239 | 16.75 | -0.19 | -13.58 | -70.58 |
| `A_core_min_25+` | `PERIMETER_3PT` | 39,043 | 12.63 | -0.29 | -12.49 | -77.26 |
| `A_core_min_25+` | `RIM_PAINT` | 90,043 | 14.19 | -0.16 | -12.34 | -70.38 |
| `A_core_min_25+` | `LOW_VOLUME` | 249 | 6.84 | -1.19 | -10.23 | -90.42 |
| `B_star_pts20_min25+` | `PERIMETER_3PT` | 2,732 | 24.85 | -1.43 | -18.22 | -70.38 |
| `B_star_pts20_min25+` | `HYBRID` | 14,109 | 24.38 | -1.05 | -17.41 | -69.15 |
| `B_star_pts20_min25+` | `MID_RANGE_CREATOR` | 28,327 | 24.00 | -1.03 | -17.00 | -68.27 |
| `B_star_pts20_min25+` | `RIM_PAINT` | 13,290 | 23.61 | -1.05 | -16.43 | -67.08 |

### 06c - 95% vs. 99% Tail Deepening
| Archetype | conditioned_games | VaR_95 | ES_95 | VaR_99 | ES_99 | tail_deepening_99_minus_95 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `HYBRID` | 109,027 | -9.5 | -12.36 | -14.2 | -16.75 | -4.40 |
| `MID_RANGE_CREATOR` | 219,590 | -9.3 | -12.11 | -13.8 | -16.43 | -4.32 |
| `RIM_PAINT` | 201,773 | -8.0 | -10.45 | -12.0 | -14.44 | -3.99 |
| `PERIMETER_3PT` | 96,787 | -8.3 | -10.59 | -12.0 | -14.28 | -3.69 |
| `LOW_VOLUME` | 44,604 | -3.9 | -5.07 | -5.8 | -6.86 | -1.79 |

### 06d - Archetype Mix in Top 500 Most Volatile Player-Seasons (`n_obs >= 30`)
| Archetype | top_500_count | pct_of_top_500 | avg_es_95_in_top_500 |
| --- | ---: | ---: | ---: |
| `MID_RANGE_CREATOR` | 236 | 47.2 | -17.54 |
| `HYBRID` | 148 | 29.6 | -17.52 |
| `RIM_PAINT` | 80 | 16.0 | -17.71 |
| `PERIMETER_3PT` | 36 | 7.2 | -17.80 |

* Full `07a` and `07b` tables live in [`docs/results_07.md`](docs/results_07.md), and the pipeline contract lives in [`docs/methodology.md`](docs/methodology.md).

## Guardrails & Caveats
* **Partitioning & `UNMATCHED_SEASON`:** `03`–`04` use `PLAYER_ID`; `05a`–`07b` use `(PLAYER_ID, SEASON)`. `UNMATCHED_SEASON` is an ad-hoc safety fallback and should fail release checks if non-zero after `05a`/`05b`.
* **Export units & partial seasons:** Keep relative exports consistently scaled (`0–100` with `_pct`), and flag mid-cycle rows (`2026-27`) as a partial season.


## Next Steps
1. **Future extensions:** Add parametric vs. empirical tail benchmarks, slump-clustering (autocorrelation) tests, and charts from frozen CSV exports.
2. **Era & pre/post-Curry 3PT boom analysis:** Bucket seasons into eras (and specifically pre vs. post Stephen Curry 3PT boom) in `ordered_games` / `game_base`, then partition `ranked` and `tail_cutoffs` by `(era, archetype)` to compare mean shocks, `VaR_95`, `ES_95`, and `ES_99`, checking whether shooting volatility increased alongside the hypothesised increase in fg3a and general game pace.