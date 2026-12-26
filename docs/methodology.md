# Methodology, Guards & File Decisions

## Ingestion (`fetchers/`)
* **`box_score_fetcher.py`:** Fetches 31 regular seasons (`1996-97` through partial `2026-27`), stamps `SEASON`, and replaces `player_box_scores` (`if_exists="replace"`) to prevent append duplicates.
* **`shot_location_fetcher.py`:** Fetches `LeagueDashPlayerShotLocations` (`By Zone`, `Totals`), flattens MultiIndex headers, validates `keep_cols` (raising on missing columns instead of silently zero-filling), replaces `player_shot_locations`, and indexes `(PLAYER_ID, SEASON)`.

## SQL Design Decisions (`sql/`)
* **`01` & `02`:** Key/null/date sanity audits and minute/outlier spot checks (including Wembanyama `PTS >= 25` checks).
* **`03`:** Career-continuous `PARTITION BY PLAYER_ID` rolling 10-game baselines (`ROWS BETWEEN 10 PRECEDING AND 1 PRECEDING`, `prior_10_n >= 5`). Uses `UNION ALL` (not `UNION`) so overlapping exposure regimes are not deduplicated, and manual `CEIL` integer ranks because SQLite lacks `PERCENTILE_CONT`.
* **`04`:** Player-level career leaderboard (`n_obs >= 100`, ex-ante `20+ PPG / 25+ MPG`). Normalizes inside the tail (`pts_shock / NULLIF(prior_10_avg_pts, 0)`) so relative drops stay bounded at `-100%` for non-negative points.
* **`05a` & `05b`:** Season-level `FGA`/`FG3A` reconciliation (`2,042` flagged rows; e.g., Jokić `2024-25` `+22.0`, Curry `2016-17` `+19.0`), uniqueness assertion on `(PLAYER_ID, SEASON)`, and row-count conservation (`671,781`).
* **`05c`:** Maps 6-zone FGA shares to `RIM_PAINT`, `PERIMETER_3PT`, `MID_RANGE_CREATOR`, `HYBRID`, and `LOW_VOLUME` (`< 100` zone FGA). `COALESCE(..., 0)` stays inside analytical CTEs; `agg_pct_shock` is primary while `mean_pct_shock_unweighted_audit` is quarantined.
* **`06a`–`06d`:** Early vs. established season windows (`06_15_early` vs. `16_plus_established`), lagged high-minute/star regimes, 95% vs. 99% tail deepening, and archetype mix inside the top 500 volatile player-seasons (`n_obs >= 30`) with deterministic `(PLAYER_ID, SEASON)` tie-breakers.
* **`07a` & `07b`:** Ex-ante `20+ PPG / 25+ MPG` core-star rankings per archetype (excluding `LOW_VOLUME`), sorting ascending for worst shocks (`07a`) and descending for most resilient (`07b`).

## Key Caveats
* **Partition drift:** `03` and `04` use career-continuous `PLAYER_ID` windows; `05a`–`07*` reset inside `(PLAYER_ID, SEASON)` to align with seasonal shot profiles.
* **Ex-ante vs. ex-post:** Realized-minute filters censor injury exits, foul trouble, and blowouts; lagged `prior_10_avg_min` avoids look-ahead leakage.
* **Residuals:** `05a` mismatches reflect omitted backcourt heaves and tracking/rounding drift rather than broken joins.