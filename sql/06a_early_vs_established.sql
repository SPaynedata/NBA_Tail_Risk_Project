/*
Compares early season volatility with established season games in order to check if team changes / role changes influence early season tail risk

CTE Structure:
	- shot_zones_clean: Calculates zone field goal totals 
	- player_archetypes: Places player seasons into archetype buckets based on the prior calculated field goal totals
	- game_base: Finds my points and games played rolling averages and numbers games by season depth to analyse the cold-start problem soon
	- conditioned: Prepares the eligible, leak-free via unmatched season, game-level shocks and tags each one with  archetype, in-season timing bucket, and raw scoring surprise for the early vs established season comparison
	- ranked: Orders points shocks by archetype and season window (early vs rest of season)
					  Also counts number of observations by archetype and season window
	- cutoffs: Calculates the cutoff for bottom 5% of observations
	
Results: 
	Splitting games into early-season (06_15_early) versus established (16_plus_established) windows confirms that the archetype ordering holds in both regimes:
		HYBRID (-12.16 early / -12.39 established) and
		MID_RANGE_CREATOR (-11.52 / -12.23) 
	still show the deepest raw point drops, while 
	PERIMETER_3PT (-10.15 / -10.68) and 
	RIM_PAINT (-10.00 / -10.54) stay slightly milder
	Early-season mean shocks sit higher across all core archetypes while ES_95 is slightly less negative, indicating a mild cold-start/baseline-reset effect rather than a distortion that flips the main 05c conclusions,
	so I will keep season scoped windows in 05-07 and treat the early-season gap as a minor cold-start effect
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
        ROW_NUMBER() OVER (
            PARTITION BY b.PLAYER_ID, b.SEASON
            ORDER BY b.GAME_DATE, b.GAME_ID
        ) AS season_game_num,
        AVG(b.PTS * 1.0) OVER (
            PARTITION BY b.PLAYER_ID, b.SEASON
            ORDER BY b.GAME_DATE, b.GAME_ID
            ROWS BETWEEN 10 PRECEDING AND 1 PRECEDING
        ) AS prior_10_avg_pts,
        COUNT(b.PTS) OVER (
            PARTITION BY b.PLAYER_ID, b.SEASON
            ORDER BY b.GAME_DATE, b.GAME_ID
            ROWS BETWEEN 10 PRECEDING AND 1 PRECEDING
        ) AS prior_10_n
    FROM player_box_scores AS b
    WHERE b.PTS IS NOT NULL
),
conditioned AS (
    SELECT
        COALESCE(a.archetype, 'UNMATCHED_SEASON') AS archetype,
        CASE
            WHEN g.season_game_num BETWEEN 6 AND 15 THEN '06_15_early'
            WHEN g.season_game_num >= 16 THEN '16_plus_established'
        END AS season_window,
        (g.PTS - g.prior_10_avg_pts) AS pts_shock
    FROM game_base AS g
    LEFT JOIN player_archetypes AS a
        ON g.PLAYER_ID = a.PLAYER_ID
       AND g.SEASON = a.SEASON
    WHERE g.prior_10_n >= 5
      AND g.prior_10_avg_pts > 0
      AND g.season_game_num >= 6
),
ranked AS (
    SELECT
        archetype,
        season_window,
        pts_shock,
        ROW_NUMBER() OVER (PARTITION BY archetype, season_window ORDER BY pts_shock ASC) AS rn,
        COUNT(*) OVER (PARTITION BY archetype, season_window) AS n_obs
    FROM conditioned
),
cutoffs AS (
    SELECT DISTINCT
        archetype,
        season_window,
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
    r.archetype,
    r.season_window,
    c.n_obs AS conditioned_games,
    ROUND(AVG(r.pts_shock), 2) AS mean_pts_shock,
    ROUND(AVG(CASE WHEN r.rn <= c.es_rank THEN r.pts_shock END), 2) AS ES_95_pts_shock
FROM ranked AS r
JOIN cutoffs AS c
    ON r.archetype = c.archetype
   AND r.season_window = c.season_window
GROUP BY r.archetype, r.season_window, c.n_obs
ORDER BY r.archetype, r.season_window;