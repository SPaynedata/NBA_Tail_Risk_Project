/*
Using the minutes regime selected from 03, this file calculates VaR and ES at the 95% level for each player who meets the following requirements:
	- Has a rolling average of 20+ points per game in the 10 game rolling window ex-ante
	- Has a rolling average of 25+ minutes per game in the 10 game rolling window ex-ante
	- Has over 100 observations fitting the above 2 requirements
	
Also uses the 10 game prior average points as a baseline for each player in order to normalise the VaR and ES figures in order to find players with the highest tail risk compared to their baseline

CTE Structure:
	- ordered_games: Same as 03, Calculating 10 game rolling averages for MIN, PTS, games played while ensuring pts is a valid entry
	- ex_ante_shocks: Chosen the rolling average regime from 03 to implement here.
									   Filters to moderate to high scoring players involved in the core rotations of their team via minutes and points requirements
	- ranked: Same as 03, Ranks shocks by regime and counts observations by regime
	- tail_cutoffs: Similar to 03, Calculates the cutoff for bottom 5% of observations
							  Also includes a minimum observations of 100 to filter out noise from small samples
							  
Results:
	Among core rotation scorers downside severity depends heavily on whether you measure raw point drops or relative baseline collapses
	High usage guards and creators like Jamal Crawford (-85.59%), Derrick Rose (-82.82%), and Anfernee Simons (-81.53%) top the relative tail board, while frontcourt anchors like Anthony Davis (-21.09 ES_95) absorb heavier absolute point swings
	With the ex-ante player leaderboard established, the next step is grouping games by seasonal shot-location archetypes (05) to test whether playstyle, not just scoring volume or role, drives those tail collapses
*/
WITH
ordered_games AS (
    SELECT
        GAME_DATE,
        GAME_ID,
        PLAYER_ID,
        PLAYER_NAME,
        PTS,
        MIN,
        AVG(MIN * 1.0) OVER (
            PARTITION BY PLAYER_ID
            ORDER BY GAME_DATE, GAME_ID
            ROWS BETWEEN 10 PRECEDING AND 1 PRECEDING
        ) AS prior_10_avg_min,
        COUNT(PTS) OVER (
            PARTITION BY PLAYER_ID
            ORDER BY GAME_DATE, GAME_ID
            ROWS BETWEEN 10 PRECEDING AND 1 PRECEDING
        ) AS prior_10_games_played,
        AVG(PTS * 1.0) OVER (
            PARTITION BY PLAYER_ID
            ORDER BY GAME_DATE, GAME_ID
            ROWS BETWEEN 10 PRECEDING AND 1 PRECEDING
        ) AS prior_10_avg_pts
    FROM player_box_scores
    WHERE PTS IS NOT NULL
),
ex_ante_shocks AS (
    SELECT
        (PTS - prior_10_avg_pts) AS pts_shock,
        PLAYER_ID,
        PLAYER_NAME,
        PTS,
        prior_10_avg_pts
    FROM ordered_games
    WHERE prior_10_games_played >= 5
      AND prior_10_avg_pts >= 20
      AND prior_10_avg_min >= 25
),
ranked AS (
    SELECT
        PLAYER_ID,
        PLAYER_NAME,
        prior_10_avg_pts,
        pts_shock,
        ROW_NUMBER() OVER (
            PARTITION BY PLAYER_ID
            ORDER BY pts_shock ASC
        ) AS rn,
        COUNT(*) OVER (
            PARTITION BY PLAYER_ID
        ) AS n_obs
    FROM ex_ante_shocks
),
tail_cutoffs AS (
    SELECT
        PLAYER_ID,
        n_obs,
        CAST(CEIL_VAL AS INTEGER) AS var_rank,
        CAST(CEIL_VAL AS INTEGER) AS es_rank
    FROM (
        SELECT
            PLAYER_ID,
            n_obs,
            CASE
                WHEN (n_obs * 0.05) = CAST(CAST(n_obs * 0.05 AS INTEGER) AS REAL)
                    THEN CAST(n_obs * 0.05 AS INTEGER)
                ELSE CAST(n_obs * 0.05 AS INTEGER) + 1
            END AS CEIL_VAL
        FROM (
            SELECT DISTINCT PLAYER_ID, n_obs
            FROM ranked
            WHERE n_obs >= 100
        ) AS eligible_players
    ) AS ceil_ranks
)
SELECT
    r.PLAYER_ID,
    r.PLAYER_NAME,
    c.n_obs,
    ROUND(AVG(r.prior_10_avg_pts), 2) AS avg_baseline_pts,
    ROUND(AVG(r.pts_shock), 2) AS mean_shock,
    ROUND(MAX(CASE WHEN r.rn = c.var_rank THEN r.pts_shock END), 2) AS VaR_95_shock,
    ROUND(AVG(CASE WHEN r.rn <= c.es_rank THEN r.pts_shock END), 2) AS ES_95_shock,
    ROUND(100.0 * AVG(CASE WHEN r.rn <= c.es_rank THEN r.pts_shock / NULLIF(r.prior_10_avg_pts, 0) END), 2) AS ES_95_pct_of_tail_baseline
FROM ranked AS r
JOIN tail_cutoffs AS c
    ON r.PLAYER_ID = c.PLAYER_ID
GROUP BY r.PLAYER_ID, r.PLAYER_NAME, c.n_obs
ORDER BY ES_95_pct_of_tail_baseline ASC
LIMIT 100;