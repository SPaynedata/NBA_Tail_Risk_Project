/*
Establishes minutes buckets to help with choosing a sample of the data that is both interesting and has enough observations to smooth out noise
Also checks a star players (Current season MVP race leader) low minute-high points performances to get a scope of a minutes barrier that doesn't omit relevant entries from blowout games (the star gets benched early after a dominant start)

Results: 
	Found there are plenty of observations in buckets C and D, so could move forward and omit low minute (<15) games to avoid low minute noise in the outlier spot check
	Found that star players can score in high volume in few minutes by analysing the current MVP race leader, Victor Wembanyama. Hence why i'm not blindly omitting games with < 25 minutes
*/
SELECT 
	CASE 
		WHEN MIN IS NULL THEN '_null entry'
		WHEN MIN = 0 THEN 'A_0'
		WHEN MIN <15 THEN 'B_1_to_14'
		WHEN MIN <25 THEN 'C_15_to_24'
		ELSE 'D_25_plus'
	END AS min_bucket,
	COUNT(*) AS rows_in_bucket,
    ROUND(100.0 * COUNT(*) / (SELECT COUNT(*) FROM player_box_scores), 2) AS pct_of_total,
    ROUND(AVG(PTS), 2) AS avg_pts,
    MIN(PTS) AS min_pts,
    MAX(PTS) AS max_pts
FROM player_box_scores
GROUP BY min_bucket
ORDER BY min_bucket;

SELECT 
	PTS,
	PLAYER_NAME,
	GAME_DATE,
	MIN
FROM player_box_scores
WHERE PLAYER_NAME like '%Wembanyama%' AND PTS >= 25
ORDER BY MIN ASC;