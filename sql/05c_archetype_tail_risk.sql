/*
Counts unique player-season combinations per archetype
Finds average scoring shock across conditioned games in the bucket and a volume weighted relative center so low-scoring games don't distort the average.
Finds the 5th percentile threshold of points shocks (VaR) and finds the average within this threshold (ES)
Calculates average relative drop inside that same worst-5% tail
Finds the steepest relative collapse observed in that archetype. An outlier check rather than a typical tail expectation

CTE Structure:
	- shot_zones_clean: Counts total field goal attempts for all zones after coalescing null to 0
	- shot_shares: Calculates more broad zones of shot selection in order to create archetypes
	- player_archetypes: Classifies 5 player archetypes based on shot selection
	- game_base: Calculates my 10 game rolling averages for points and games played for my baseline
	- game_shocks: Calculates points shocks from a players rolling baseline then finds the percentage shock from the baseline
	- joined_shocks: Joins archetype and game shocks views
	- ranked: Ranks points shocks from lowest to highest by archetype and counts observations per archetype
	- tail_cutoffs: Same as 03, calculates the cutoff for bottom 5% of observations
	
Results:
	Across 671,781 conditioned games, HYBRID (-12.36 ES_95) and MID_RANGE_CREATOR (-12.11 ES_95) show the steepest raw point collapses,
	while PERIMETER_3PT (-0.7880) drops harder relative to its rolling baseline than the main shot-creator buckets and LOW_VOLUME (-5.07 ES_95) stays compressed as a fringe control
	LOW_VOLUME (<100 zone FGA) is kept as a fringe/partial season control rather than a playstyle archetype, so it is excluded from the core archetype deductions and 07a/07b leaderboards
	Moving forward, I will find and run targeted sensitivity checks (06a–06d) to see whether these archetype gaps hold across season timing, star minutes, 99% tails, and top-500 extremes
*/
WITH shot_zones_clean AS (
    SELECT
        s.SEASON,
        s.PLAYER_ID,
        s.PLAYER_NAME,
        COALESCE(s.RESTRICTED_AREA_FGA, 0) AS ra_fga,
        COALESCE(s.IN_THE_PAINT_NON_RA_FGA, 0) AS paint_fga,
        COALESCE(s.MID_RANGE_FGA, 0) AS mid_fga,
        COALESCE(s.LEFT_CORNER_3_FGA, 0) AS lc3_fga,
        COALESCE(s.RIGHT_CORNER_3_FGA, 0) AS rc3_fga,
        COALESCE(s.ABOVE_THE_BREAK_3_FGA, 0) AS atb3_fga,
        (
            COALESCE(s.RESTRICTED_AREA_FGA, 0)
            + COALESCE(s.IN_THE_PAINT_NON_RA_FGA, 0)
            + COALESCE(s.MID_RANGE_FGA, 0)
            + COALESCE(s.LEFT_CORNER_3_FGA, 0)
            + COALESCE(s.RIGHT_CORNER_3_FGA, 0)
            + COALESCE(s.ABOVE_THE_BREAK_3_FGA, 0)
        ) AS total_zone_fga
    FROM player_shot_locations AS s
),
shot_shares AS (
    SELECT
        SEASON,
        PLAYER_ID,
        PLAYER_NAME,
        total_zone_fga,
        (ra_fga + paint_fga) * 1.0 / NULLIF(total_zone_fga, 0) AS rim_paint_share,
        mid_fga * 1.0 / NULLIF(total_zone_fga, 0) AS mid_share,
        (lc3_fga + rc3_fga + atb3_fga) * 1.0 / NULLIF(total_zone_fga, 0) AS three_pt_share
    FROM shot_zones_clean
),
player_archetypes AS (
    SELECT
        SEASON,
        PLAYER_ID,
        PLAYER_NAME,
        total_zone_fga,
        rim_paint_share,
        mid_share,
        three_pt_share,
        CASE
            WHEN total_zone_fga < 100 THEN 'LOW_VOLUME' -- fringe / partial-season control
            WHEN three_pt_share >= 0.50 THEN 'PERIMETER_3PT'
            WHEN rim_paint_share >= 0.55 THEN 'RIM_PAINT'
            WHEN mid_share >= 0.25 THEN 'MID_RANGE_CREATOR'
            ELSE 'HYBRID'
        END AS archetype
    FROM shot_shares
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
game_shocks AS (
    SELECT
        g.PLAYER_ID,
        g.SEASON,
        g.GAME_ID,
        g.PTS,
        g.prior_10_avg_pts,
        (g.PTS - g.prior_10_avg_pts) AS pts_shock,
        (g.PTS - g.prior_10_avg_pts) * 1.0 / NULLIF(g.prior_10_avg_pts, 0) AS pct_shock
    FROM game_base AS g
    WHERE g.prior_10_n >= 5
      AND g.prior_10_avg_pts > 0
),
joined_shocks AS (
    SELECT
        COALESCE(a.archetype, 'UNMATCHED_SEASON') AS archetype,
        gs.PLAYER_ID,
        gs.SEASON,
        gs.prior_10_avg_pts,
        gs.pts_shock,
        gs.pct_shock
    FROM game_shocks AS gs
    LEFT JOIN player_archetypes AS a
        ON gs.PLAYER_ID = a.PLAYER_ID
       AND gs.SEASON = a.SEASON
),
ranked AS (
    SELECT
        archetype,
        PLAYER_ID,
        SEASON,
        prior_10_avg_pts,
        pts_shock,
        pct_shock,
        ROW_NUMBER() OVER (
            PARTITION BY archetype
            ORDER BY pts_shock ASC
        ) AS rn,
        COUNT(*) OVER (
            PARTITION BY archetype
        ) AS n_obs
    FROM joined_shocks
),
tail_cutoffs AS (
    SELECT
        archetype,
        n_obs,
        CAST(CEIL_VAL AS INTEGER) AS var_rank,
        CAST(CEIL_VAL AS INTEGER) AS es_rank
    FROM (
        SELECT
            archetype,
            n_obs,
            CASE
                WHEN (n_obs * 0.05) = CAST(CAST(n_obs * 0.05 AS INTEGER) AS REAL)
                    THEN CAST(n_obs * 0.05 AS INTEGER)
                ELSE CAST(n_obs * 0.05 AS INTEGER) + 1
            END AS CEIL_VAL
        FROM (
            SELECT DISTINCT archetype, n_obs
            FROM ranked
        ) AS distinct_archetypes
    ) AS ceil_ranks
)
SELECT
    r.archetype,
    c.n_obs AS conditioned_games,
    COUNT(DISTINCT r.PLAYER_ID || '-' || r.SEASON) AS player_seasons,
    ROUND(AVG(r.pts_shock), 2) AS mean_pts_shock,
    ROUND(SUM(r.pts_shock) * 1.0 / NULLIF(SUM(r.prior_10_avg_pts), 0), 4) AS agg_pct_shock,
    ROUND(MAX(CASE WHEN r.rn = c.var_rank THEN r.pts_shock END), 2) AS VaR_95_pts_shock,
    ROUND(AVG(CASE WHEN r.rn <= c.es_rank THEN r.pts_shock END), 2) AS ES_95_pts_shock,
    ROUND(AVG(CASE WHEN r.rn <= c.es_rank THEN r.pct_shock END), 4) AS ES_95_unweighted_pct_shock,
    ROUND(AVG(r.pct_shock), 4) AS mean_pct_shock_unweighted_audit,
    ROUND(MIN(r.pct_shock), 4) AS worst_pct_shock
FROM ranked AS r
JOIN tail_cutoffs AS c
    ON r.archetype = c.archetype
GROUP BY r.archetype, c.n_obs
ORDER BY ES_95_pts_shock ASC;