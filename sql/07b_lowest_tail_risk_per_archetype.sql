/*
This file Finds the lowest tail risk player seasons by archetype where valid observations >= 30


CTE Structure:
	- All identical to 07a except archetype_ranked has the rank order flipped to view the players with the smallest tail risk
	
Results: 
	Flipping the ranking to find the lowest tail risk core stars highlights which playstyles hold the firmest floor: the smallest raw drops belong to MID_RANGE_CREATOR and RIM_PAINT scorers like Jerry Stackhouse (1996-97, -8.87 ES_95), Shareef Abdur-Rahim (1998-99, -8.97), and Kevin Garnett (three MID_RANGE_CREATOR seasons),
	while Kawhi Leonard (2025-26, -9.60 ES_95, -30.5%) sets the strongest relative floor in the table
	Even among the lowest risk seasons inside PERIMETER_3PT, the floor is noticeably looser than the other three buckets (LaMelo Ball 2025-26 at -10.45 and -49.9%, down to Jordan Poole 2024-25 at -14.25 and -60.2%), reinforcing that heavy 3PT reliance carries a higher baseline floor of volatility even for its steadiest stars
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
player_names AS (
    SELECT
        PLAYER_ID,
        SEASON,
        MAX(PLAYER_NAME) AS PLAYER_NAME
    FROM player_box_scores
    GROUP BY PLAYER_ID, SEASON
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
ps_shocks AS (
    SELECT
        g.PLAYER_ID,
        g.SEASON,
        g.prior_10_avg_pts,
        (g.PTS - g.prior_10_avg_pts) AS pts_shock,
        (g.PTS - g.prior_10_avg_pts) * 1.0 / NULLIF(g.prior_10_avg_pts, 0) AS pct_shock
    FROM game_base AS g
    WHERE g.prior_10_n >= 5
      AND g.prior_10_avg_min >= 25
      AND g.prior_10_avg_pts >= 20
),
ps_ranked AS (
    SELECT
        PLAYER_ID,
        SEASON,
        prior_10_avg_pts,
        pts_shock,
        pct_shock,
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
        c.n_obs,
        AVG(r.prior_10_avg_pts) AS avg_baseline_pts,
        AVG(CASE WHEN r.rn <= c.es_rank THEN r.pts_shock END) AS es_95_pts_shock,
        AVG(CASE WHEN r.rn <= c.es_rank THEN r.pct_shock END) AS es_95_tail_pct_shock
    FROM ps_ranked AS r
    JOIN ps_cutoffs AS c
        ON r.PLAYER_ID = c.PLAYER_ID
       AND r.SEASON = c.SEASON
    GROUP BY r.PLAYER_ID, r.SEASON, c.n_obs
),
archetype_ranked AS (
    SELECT
        COALESCE(a.archetype, 'UNMATCHED_SEASON') AS archetype,
        COALESCE(pn.PLAYER_NAME, CAST(e.PLAYER_ID AS TEXT)) AS PLAYER_NAME,
        e.PLAYER_ID,
        e.SEASON,
        e.n_obs,
        ROUND(e.avg_baseline_pts, 2) AS avg_baseline_pts,
        ROUND(e.es_95_pts_shock, 2) AS es_95_pts_shock,
        ROUND(100.0 * e.es_95_tail_pct_shock, 1) AS es_95_pct_of_tail_baseline,
        ROW_NUMBER() OVER (
            PARTITION BY COALESCE(a.archetype, 'UNMATCHED_SEASON')
            ORDER BY e.es_95_pts_shock DESC, e.PLAYER_ID ASC, e.SEASON ASC
        ) AS arch_rank
    FROM ps_es AS e
    LEFT JOIN player_archetypes AS a
        ON e.PLAYER_ID = a.PLAYER_ID
       AND e.SEASON = a.SEASON
    LEFT JOIN player_names AS pn
        ON e.PLAYER_ID = pn.PLAYER_ID
       AND e.SEASON = pn.SEASON
    WHERE COALESCE(a.archetype, 'UNMATCHED_SEASON') != 'LOW_VOLUME'
)
SELECT
    archetype,
    arch_rank,
    PLAYER_NAME,
    SEASON,
    n_obs,
    avg_baseline_pts,
    es_95_pts_shock,
    es_95_pct_of_tail_baseline
FROM archetype_ranked
WHERE arch_rank <= 5
ORDER BY archetype ASC, arch_rank ASC;