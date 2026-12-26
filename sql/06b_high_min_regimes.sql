/*
Compares baseline, mean points shocks and ES of the archetypes separated into core rotation players and star scorers (20+ points average of the rolling window)

CTE Structure:
	- shot_zones_clean: Same as 06a, calculates zone field goal totals 
	- player_archetypes: Same as 06a, places player seasons into archetype buckets based on the prior calculated field goal totals
	- game_base: Finds points minutes and games played rolling averages from prior 10 games
	- eligible_shocks: Calculates the points shock against the rolling 10 game average as a baseline and ensures at least 5 of last 10 games were played in to alleviate cold-start problem
	- regime_shocks: Establishes leak-free buckets to compare core rotation players with star scorers within their archetypes
	- ranked: Orders points shocks by archetype and minutes regime
					  Also counts number of observations by archetype and minutes regime
	- cutoffs: Same as 06a, calculates the cutoff for bottom 5% of observations
	
Results: 
	Under core rotation minutes (A_core_min_25+), the baseline archetype ordering still holds, HYBRID and MID_RANGE_CREATOR take the hardest raw point hits, while PERIMETER_3PT remains the most fragile relative to its rolling baseline
	Once you restrict the sample to star scorers (B_star_pts20_min25+), that hierarchy flips:
	high usage 3PT shooters absorb the deepest raw collapses while relative losses compress across all archetypes, showing that playstyle risk interacts with scoring ceiling rather than acting as a fixed ranking
*/

WITH shot_zones_clean AS (
    SELECT
        s.SEASON,
        s.PLAYER_ID,
        COALESCE(s.RESTRICTED_AREA_FGA, 0)
            + COALESCE(s.IN_THE_PAINT_NON_RA_FGA, 0)
            + COALESCE(s.MID_RANGE_FGA, 0)
            + COALESCE(s.LEFT_CORNER_3_FGA, 0)
            + COALESCE(s.RIGHT_CORNER_3_FGA, 0)
            + COALESCE(s.ABOVE_THE_BREAK_3_FGA, 0) AS total_zone_fga,
        (COALESCE(s.RESTRICTED_AREA_FGA, 0) + COALESCE(s.IN_THE_PAINT_NON_RA_FGA, 0)) AS rim_paint_fga,
        COALESCE(s.MID_RANGE_FGA, 0) AS mid_fga,
        (COALESCE(s.LEFT_CORNER_3_FGA, 0) + COALESCE(s.RIGHT_CORNER_3_FGA, 0) + COALESCE(s.ABOVE_THE_BREAK_3_FGA, 0)) AS three_pt_fga
    FROM player_shot_locations AS s
),
player_archetypes AS (
    SELECT
        SEASON,
        PLAYER_ID,
        CASE
            WHEN total_zone_fga < 100 THEN 'LOW_VOLUME'
            WHEN three_pt_fga * 1.0 / NULLIF(total_zone_fga, 0) >= 0.50 THEN 'PERIMETER_3PT'
            WHEN rim_paint_fga * 1.0 / NULLIF(total_zone_fga, 0) >= 0.55 THEN 'RIM_PAINT'
            WHEN mid_fga * 1.0 / NULLIF(total_zone_fga, 0) >= 0.25 THEN 'MID_RANGE_CREATOR'
            ELSE 'HYBRID'
        END AS archetype
    FROM shot_zones_clean
),
game_base AS (
    SELECT
        b.PLAYER_ID,
        b.SEASON,
        b.GAME_ID,
        b.GAME_DATE,
        b.PTS,
        b.MIN,
        AVG(b.PTS * 1.0) OVER (
            PARTITION BY b.PLAYER_ID, b.SEASON
            ORDER BY b.GAME_DATE, b.GAME_ID
            ROWS BETWEEN 10 PRECEDING AND 1 PRECEDING
        ) AS prior_10_avg_pts,
        AVG(b.MIN * 1.0) OVER (
            PARTITION BY b.PLAYER_ID, b.SEASON
            ORDER BY b.GAME_DATE, b.GAME_ID
            ROWS BETWEEN 10 PRECEDING AND 1 PRECEDING
        ) AS prior_10_avg_min,
        COUNT(b.PTS) OVER (
            PARTITION BY b.PLAYER_ID, b.SEASON
            ORDER BY b.GAME_DATE, b.GAME_ID
            ROWS BETWEEN 10 PRECEDING AND 1 PRECEDING
        ) AS prior_10_n
    FROM player_box_scores AS b
    WHERE b.PTS IS NOT NULL
),
eligible_shocks AS (
    SELECT
        g.PLAYER_ID,
        g.SEASON,
        g.prior_10_avg_pts,
        g.prior_10_avg_min,
        (g.PTS - g.prior_10_avg_pts) AS pts_shock
    FROM game_base AS g
    WHERE g.prior_10_n >= 5
      AND g.prior_10_avg_pts > 0
),
regime_shocks AS (
    SELECT
        'A_core_min_25+' AS regime,
        COALESCE(a.archetype, 'UNMATCHED_SEASON') AS archetype,
        e.prior_10_avg_pts,
        e.pts_shock
    FROM eligible_shocks AS e
    LEFT JOIN player_archetypes AS a
        ON e.PLAYER_ID = a.PLAYER_ID
       AND e.SEASON = a.SEASON
    WHERE e.prior_10_avg_min >= 25

    UNION ALL

    SELECT
        'B_star_pts20_min25+' AS regime,
        COALESCE(a.archetype, 'UNMATCHED_SEASON') AS archetype,
        e.prior_10_avg_pts,
        e.pts_shock
    FROM eligible_shocks AS e
    LEFT JOIN player_archetypes AS a
        ON e.PLAYER_ID = a.PLAYER_ID
       AND e.SEASON = a.SEASON
    WHERE e.prior_10_avg_min >= 25
      AND e.prior_10_avg_pts >= 20
),
ranked AS (
    SELECT
        regime,
        archetype,
        prior_10_avg_pts,
        pts_shock,
        ROW_NUMBER() OVER (PARTITION BY regime, archetype ORDER BY pts_shock ASC) AS rn,
        COUNT(*) OVER (PARTITION BY regime, archetype) AS n_obs
    FROM regime_shocks
),
cutoffs AS (
    SELECT DISTINCT
        regime,
        archetype,
        n_obs,
        CAST(
            CASE
                WHEN (n_obs * 0.05) = CAST(CAST(n_obs * 0.05 AS INTEGER) AS REAL)
                    THEN n_obs * 0.05
                ELSE CAST(n_obs * 0.05 AS INTEGER) + 1
            END AS INTEGER
        ) AS es_rank
    FROM ranked
)
SELECT
    r.regime,
    r.archetype,
    c.n_obs AS conditioned_games,
    ROUND(AVG(r.prior_10_avg_pts), 2) AS avg_baseline_pts,
    ROUND(AVG(r.pts_shock), 2) AS mean_pts_shock,
    ROUND(AVG(CASE WHEN r.rn <= c.es_rank THEN r.pts_shock END), 2) AS ES_95_pts_shock,
    ROUND(
        100.0 * AVG(
            CASE WHEN r.rn <= c.es_rank THEN r.pts_shock / NULLIF(r.prior_10_avg_pts, 0) END
        ),
        2
    ) AS ES_95_pct_of_baseline
FROM ranked AS r
JOIN cutoffs AS c
    ON r.regime = c.regime
   AND r.archetype = c.archetype
GROUP BY r.regime, r.archetype, c.n_obs
ORDER BY r.regime, ES_95_pts_shock ASC;