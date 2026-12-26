/*
Then compares the total field goal attempts from player_box_scores and player_shot_locations and observes the discrepancy.
							We see the highest fga_diff is populated by players known for end of quarter heaves. I left out backcourt shots from my fetcher, so this can explain much of the discrepency.
							With this in mind, I am happy to continue without omitting the seasons with these discrepencies and coalescing the null entries to 0 as most can be explained by the backcourt omission.
CTE Structure:
	- season_totals: Calculates games played, total field goal attempts, total 3 point field goal attempts, total points scored by player and season
	- reconciled: Checks if any shot location has a null value stored, saves how many exist per player per season and coalesces null values to 0
	
Results: 
	Reconciling player_shot_locations against player_box_scores shows zero missing zone flags in the top discrepancy rows
	The largest FGA gaps concentrated on high-volume creators and heave-prone players, such as Nikola Jokić (+22.0 in 2024-25) and Stephen Curry (+19.0 in 2016-17)
	Because most of these positive residuals align with omitting the backcourt heave zone, I will keep these seasons in 05 and coalesce NULL zones to 0 inside analytical CTEs rather than dropping rows to avoid needlessly shrinking my sample size
*/

WITH season_totals AS (
    SELECT
        PLAYER_ID,
        SEASON,
        COUNT(*) AS games,
        SUM(FGA) AS box_fga,
        SUM(FG3A) AS box_fg3a,
        SUM(PTS) AS box_pts
    FROM player_box_scores
    GROUP BY PLAYER_ID, SEASON
),
reconciled AS (
    SELECT
        s.SEASON,
        s.PLAYER_ID,
        s.PLAYER_NAME,
        CASE
            WHEN s.RESTRICTED_AREA_FGA IS NULL
              OR s.IN_THE_PAINT_NON_RA_FGA IS NULL
              OR s.MID_RANGE_FGA IS NULL
              OR s.LEFT_CORNER_3_FGA IS NULL
              OR s.RIGHT_CORNER_3_FGA IS NULL
              OR s.ABOVE_THE_BREAK_3_FGA IS NULL
            THEN 1 ELSE 0
        END AS has_null_zone,
        (
            COALESCE(s.RESTRICTED_AREA_FGA, 0)
            + COALESCE(s.IN_THE_PAINT_NON_RA_FGA, 0)
            + COALESCE(s.MID_RANGE_FGA, 0)
            + COALESCE(s.LEFT_CORNER_3_FGA, 0)
            + COALESCE(s.RIGHT_CORNER_3_FGA, 0)
            + COALESCE(s.ABOVE_THE_BREAK_3_FGA, 0)
        ) AS zone_fga,
        (
            COALESCE(s.LEFT_CORNER_3_FGA, 0)
            + COALESCE(s.RIGHT_CORNER_3_FGA, 0)
            + COALESCE(s.ABOVE_THE_BREAK_3_FGA, 0)
        ) AS zone_fg3a,
        b.games,
        b.box_fga,
        b.box_fg3a,
        b.box_pts,
        COALESCE(b.box_fga, 0) - (
            COALESCE(s.RESTRICTED_AREA_FGA, 0)
            + COALESCE(s.IN_THE_PAINT_NON_RA_FGA, 0)
            + COALESCE(s.MID_RANGE_FGA, 0)
            + COALESCE(s.LEFT_CORNER_3_FGA, 0)
            + COALESCE(s.RIGHT_CORNER_3_FGA, 0)
            + COALESCE(s.ABOVE_THE_BREAK_3_FGA, 0)
        ) AS fga_diff
    FROM player_shot_locations AS s
    LEFT JOIN season_totals AS b
        ON s.PLAYER_ID = b.PLAYER_ID
       AND s.SEASON = b.SEASON
)
SELECT
    SEASON,
    PLAYER_ID,
    PLAYER_NAME,
    has_null_zone,
    games,
    box_fga,
    zone_fga,
    fga_diff,
    box_fg3a,
    zone_fg3a
FROM reconciled
WHERE box_fga IS NULL
   OR ABS(fga_diff) > 2
   OR ABS(COALESCE(box_fg3a, 0) - zone_fg3a) > 2
ORDER BY ABS(fga_diff) DESC, SEASON, PLAYER_NAME;