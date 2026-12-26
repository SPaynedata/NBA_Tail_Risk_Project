/*
Start with a quick uniqueness check for player_shot_locations
Ensures consistency between tables for total valid observations

Results:
	The uniqueness check on player_shot_locations returned zero duplicate rows, confirming a clean 1:1 season-grain join key
	The conservation query returned 671,781 eligible game_shocks_rows (matching the 05c archetype conditioned_games total)
*/
SELECT
    PLAYER_ID,
    SEASON,
    COUNT(*) AS dup_rows
FROM player_shot_locations
GROUP BY PLAYER_ID, SEASON
HAVING COUNT(*) > 1;

WITH game_base AS (
    SELECT
        b.PLAYER_ID,
        b.SEASON,
        b.PTS,
        COUNT(b.PTS) OVER (
            PARTITION BY b.PLAYER_ID, b.SEASON
            ORDER BY b.GAME_DATE, b.GAME_ID
            ROWS BETWEEN 10 PRECEDING AND 1 PRECEDING
        ) AS prior_10_n,
        AVG(b.PTS * 1.0) OVER (
            PARTITION BY b.PLAYER_ID, b.SEASON
            ORDER BY b.GAME_DATE, b.GAME_ID
            ROWS BETWEEN 10 PRECEDING AND 1 PRECEDING
        ) AS prior_10_avg_pts
    FROM player_box_scores AS b
    WHERE b.PTS IS NOT NULL
)
SELECT COUNT(*) AS game_shocks_rows
FROM game_base
WHERE prior_10_n >= 5
  AND prior_10_avg_pts > 0;