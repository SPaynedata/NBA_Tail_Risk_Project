/*
Compares VaR and ES at a 95% level of 3 different minutes regimes including 2 hard cut-offs and a rolling 10 game window.
Calculates a volatility metric, average of the points shocks compared to prior 10 games rolling window.

CTE structure:
	- ordered_games: Calculating 10 game rolling averages for MIN, PTS, games played while ensuring pts is a valid entry
	- shocks: Calculates pts_shock, the difference from the 10 game rolling average, ex-ante to avoid look-ahead bias. 
					  Filters out games with less than 5 observations in their last 10 games in order to alleviate cold-start problems
	- regime_rows: Setting up the comparison of hard cutoffs vs moving average for VaR/ES
	- ranked: Ranks shocks by regime and counts observations by regime
	- tail_cutoffs: Calculates the cutoff for bottom 5% of observations
	
Results:
	Conditioning on realized post game minutes shifts the average shock positive for both 25+ minutes (+1.47 across 356,945 games) and 15+ minutes (+0.69 across 560,938 games) 
	by censoring blowouts, foul trouble, and early exits,
	whereas the lagged 25+ minute role baseline is the only regime with a negative mean (-0.29 across 342,413 games), being closest to 0, and the deepest tail (-10.60 VaR / -13.33 ES)
	Moving forward, I will treat the lagged prior-10-minute baseline as the ex-ante risk lens for these reasons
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
shocks AS (
    SELECT
        *,
        (PTS - prior_10_avg_pts) AS pts_shock
    FROM ordered_games
    WHERE prior_10_games_played >= 5
	  AND prior_10_avg_pts > 0
),
regime_rows AS (
    SELECT 
		'A_core_rotation_25+' AS regime,
		pts_shock
    FROM shocks
    WHERE MIN >= 25

    UNION ALL

    SELECT 
		'B_rotation_15+' AS regime,
		pts_shock
    FROM shocks
    WHERE MIN >= 15

    UNION ALL

    SELECT 
		'C_lagged_25+_avg' AS regime,
		pts_shock
    FROM shocks
    WHERE prior_10_avg_min >= 25
),
ranked AS (
    SELECT
        regime,
        pts_shock,
        ROW_NUMBER() OVER (
            PARTITION BY regime
            ORDER BY pts_shock ASC
        ) AS rn,
        COUNT(*) OVER (
            PARTITION BY regime
        ) AS n_obs
    FROM regime_rows
),
tail_cutoffs AS (
    SELECT
        regime,
        n_obs,
        CAST(CEIL_VAL AS INTEGER) AS var_rank,
        CAST(CEIL_VAL AS INTEGER) AS es_rank
    FROM (
        SELECT
            regime,
            n_obs,
            CASE
                WHEN (n_obs * 0.05) = CAST(CAST(n_obs * 0.05 AS INTEGER) AS REAL)
                    THEN CAST(n_obs * 0.05 AS INTEGER)
                ELSE CAST(n_obs * 0.05 AS INTEGER) + 1
            END AS CEIL_VAL
        FROM (
            SELECT DISTINCT regime, n_obs
            FROM ranked
        ) AS distinct_regimes
    ) AS ceil_ranks
)
SELECT
    r.regime,
    c.n_obs,
    ROUND(AVG(r.pts_shock), 2) AS mean_shock,
    ROUND(MAX(CASE WHEN r.rn = c.var_rank THEN r.pts_shock END), 2) AS VaR_95_shock,
    ROUND(AVG(CASE WHEN r.rn <= c.es_rank THEN r.pts_shock END), 2) AS ES_95_shock
FROM ranked AS r
JOIN tail_cutoffs AS c
    ON r.regime = c.regime
GROUP BY r.regime, c.n_obs
ORDER BY r.regime;