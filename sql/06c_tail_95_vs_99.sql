/*
Calculates how many games each archetype is conditioned on and compares the VaR and ES at the 95% and 99% level, obvserving the non-normalised difference

CTE Structure:
	- shot_zones_clean: Same as 06a, calculates zone field goal totals 
	- player_archetypes: Same as 06a, places player seasons into archetype buckets based on the prior calculated field goal totals
	- game_base: Calculates rolling 10 game averages for points and games played
	- joined_shocks: Calculates points shocks
								   Left joins the archetypes CTE 
								   Ensures games played >= 5 in the last 10
	- ranked: Orders points shocks by archetype
					  Also counts number of observations by archetype
	- tail_cutoffs: Calculates the cutoff for bottom 5% of observations and bottom 1% of observations
	
Results: 
	Moving from the 95% to the 99% cutoff preserves the archetype ordering on both thresholds and tail averages, HYBRID and MID_RANGE_CREATOR 
	remain the most severe, while RIM_PAINT overtakes PERIMETER_3PT at 1%, showing that the 95% ranking is not just a cutoff artifact and interior scorers carry slightly fatter rare drops
	The 99-minus-95 deepening gap scales with each bucket's scoring footprint, so wider 99% spreads reflect volume scale rather than a distinct playstyle effect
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
joined_shocks AS (
    SELECT
        COALESCE(a.archetype, 'UNMATCHED_SEASON') AS archetype,
        (g.PTS - g.prior_10_avg_pts) AS pts_shock
    FROM game_base AS g
    LEFT JOIN player_archetypes AS a
        ON g.PLAYER_ID = a.PLAYER_ID
       AND g.SEASON = a.SEASON
    WHERE g.prior_10_n >= 5
      AND g.prior_10_avg_pts > 0
),
ranked AS (
    SELECT
        archetype,
        pts_shock,
        ROW_NUMBER() OVER (PARTITION BY archetype ORDER BY pts_shock ASC) AS rn,
        COUNT(*) OVER (PARTITION BY archetype) AS n_obs
    FROM joined_shocks
),
tail_cutoffs AS (
    SELECT
        archetype,
        n_obs,
        CAST(
            CASE WHEN (n_obs * 0.05) = CAST(CAST(n_obs * 0.05 AS INTEGER) AS REAL)
                 THEN n_obs * 0.05 ELSE CAST(n_obs * 0.05 AS INTEGER) + 1 END
            AS INTEGER
        ) AS rank_95,
        CAST(
            CASE WHEN (n_obs * 0.01) = CAST(CAST(n_obs * 0.01 AS INTEGER) AS REAL)
                 THEN n_obs * 0.01 ELSE CAST(n_obs * 0.01 AS INTEGER) + 1 END
            AS INTEGER
        ) AS rank_99
    FROM (SELECT DISTINCT archetype, n_obs FROM ranked)
)
SELECT
    r.archetype,
    c.n_obs AS conditioned_games,
    ROUND(MAX(CASE WHEN r.rn = c.rank_95 THEN r.pts_shock END), 2) AS VaR_95,
    ROUND(AVG(CASE WHEN r.rn <= c.rank_95 THEN r.pts_shock END), 2) AS ES_95,
    ROUND(MAX(CASE WHEN r.rn = c.rank_99 THEN r.pts_shock END), 2) AS VaR_99,
    ROUND(AVG(CASE WHEN r.rn <= c.rank_99 THEN r.pts_shock END), 2) AS ES_99,
    ROUND(
        AVG(CASE WHEN r.rn <= c.rank_99 THEN r.pts_shock END)
        - AVG(CASE WHEN r.rn <= c.rank_95 THEN r.pts_shock END),
        2
    ) AS tail_deepening_99_minus_95
FROM ranked AS r
JOIN tail_cutoffs AS c
    ON r.archetype = c.archetype
GROUP BY r.archetype, c.n_obs
ORDER BY ES_99 ASC;