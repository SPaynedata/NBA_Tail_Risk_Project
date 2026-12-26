/*
Finds the 500 player seasons with the highest tail risk and buckets them by archetype

CTE Structure:
	- shot_zones_clean: Calculates zone field goal totals 
	- player_archetypes: Places player seasons into archetype buckets based on the prior calculated field goal totals
	- game_base: Same as 06c, calculates rolling 10 game averages for points and games played
	- ps_shocks: Calculates points shocks by player season
	- ps_ranked: Orders points shocks by player season
							Also counts number of observations by player season
	- ps_cutoffs: Calculates the cutoff for bottom 5% of observations
							Also ensures a minimum games per player season of 30 or more
	- ps_es: Calculates season grain ES at the 95%-level in order to find the 500 highest tail risk seasons
	- top_500: Takes player season points shock ES from ps_es and attaches the archetype of that player, limiting results to the 500 players with the highest season grain tail risk
	
Results: 
	Among the 500 most volatile player-seasons with 30 or more observations, MID_RANGE_CREATOR (236 seasons, 47.2%) and HYBRID (148 seasons, 29.6%) make up over 3/4 of the cohort, with RIM_PAINT (80, 16.0%) and PERIMETER_3PT (36, 7.2%)
	Average ES_95 inside that top-500 slice sits tightly across all four archetypes (-17.52 to -17.80 points), showing that the starkest difference is how frequently shot creators populate the high volatility tier rather than how severe their drops are once they qualify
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
ps_shocks AS (
    SELECT
        g.PLAYER_ID,
        g.SEASON,
        (g.PTS - g.prior_10_avg_pts) AS pts_shock
    FROM game_base AS g
    WHERE g.prior_10_n >= 5
      AND g.prior_10_avg_pts > 0
),
ps_ranked AS (
    SELECT
        PLAYER_ID,
        SEASON,
        pts_shock,
        ROW_NUMBER() OVER (PARTITION BY PLAYER_ID, SEASON ORDER BY pts_shock ASC) AS rn,
        COUNT(*) OVER (PARTITION BY PLAYER_ID, SEASON) AS n_obs
    FROM ps_shocks
),
ps_cutoffs AS (
    SELECT DISTINCT
        PLAYER_ID,
        SEASON,
        n_obs,
        CAST(
            CASE
                WHEN (n_obs * 0.05) = CAST(CAST(n_obs * 0.05 AS INTEGER) AS REAL)
                    THEN n_obs * 0.05
                ELSE CAST(n_obs * 0.05 AS INTEGER) + 1
            END AS INTEGER
        ) AS es_rank
    FROM ps_ranked
    WHERE n_obs >= 30
),
ps_es AS (
    SELECT
        r.PLAYER_ID,
        r.SEASON,
        AVG(CASE WHEN r.rn <= c.es_rank THEN r.pts_shock END) AS es_95_pts_shock
    FROM ps_ranked AS r
    JOIN ps_cutoffs AS c
        ON r.PLAYER_ID = c.PLAYER_ID
       AND r.SEASON = c.SEASON
    GROUP BY r.PLAYER_ID, r.SEASON
),
top_500 AS (
    SELECT
        e.PLAYER_ID,
        e.SEASON,
        e.es_95_pts_shock,
        COALESCE(a.archetype, 'UNMATCHED_SEASON') AS archetype
    FROM ps_es AS e
    LEFT JOIN player_archetypes AS a
        ON e.PLAYER_ID = a.PLAYER_ID
       AND e.SEASON = a.SEASON
    ORDER BY e.es_95_pts_shock ASC, e.PLAYER_ID ASC, e.SEASON ASC
    LIMIT 500
)
SELECT
    archetype,
    COUNT(*) AS top_500_count,
    ROUND(100.0 * COUNT(*) / (SELECT COUNT(*) FROM top_500), 2) AS pct_of_top_500,
    ROUND(AVG(es_95_pts_shock), 2) AS avg_es_95_in_top_500
FROM top_500
GROUP BY archetype
ORDER BY top_500_count DESC, archetype ASC;