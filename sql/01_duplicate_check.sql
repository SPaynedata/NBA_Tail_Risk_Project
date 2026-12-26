/*
Results: All checks passed, no issues with null, duplicates or consistency across field goal entries
*/


-- Ensure each unique player_id appears at most once per game_id
SELECT
    GAME_ID,
    PLAYER_ID,
    COUNT(*) AS row_count
FROM player_box_scores
GROUP BY GAME_ID, PLAYER_ID
HAVING COUNT(*) > 1;

-- Ensure each unique player_id appears at most once per game_date
SELECT
    PLAYER_ID,
    GAME_DATE,
    COUNT(*) AS row_count
FROM player_box_scores
GROUP BY PLAYER_ID, GAME_DATE
HAVING COUNT(*) > 1;

-- Checking for null entries in player_box_scores
SELECT 
	COUNT(*) as row_count,
	SUM(CASE WHEN GAME_DATE IS NULL THEN 1 ELSE 0 END) AS null_game_date,
	SUM(CASE WHEN GAME_ID IS NULL THEN 1 ELSE 0 END) AS null_game_id,
	SUM(CASE WHEN PLAYER_ID IS NULL THEN 1 ELSE 0 END) AS null_player_id,
	SUM(CASE WHEN MIN IS NULL THEN 1 ELSE 0 END) AS null_min,
	SUM(CASE WHEN PTS IS NULL THEN 1 ELSE 0 END) AS null_pts
FROM player_box_scores;

/* 
Ensuring FG fields are consistent
Checking game_date format is consistent
*/
SELECT *
FROM player_box_scores
WHERE
	(FGA = 0 AND (FGM>0 OR FG_PCT IS NOT NULL))
	OR (FG3A = 0 AND (FG3M >0 OR FG3_PCT IS NOT NULL))
	OR (FTA = 0 AND (FTM > 0 OR FT_PCT IS NOT NULL))
	OR (GAME_DATE NOT GLOB '????-??-??*');
	