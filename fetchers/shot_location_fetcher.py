import sqlite3
import time
import pandas as pd
from nba_api.stats.endpoints import leaguedashplayershotlocations

DB_PATH = "player_data.db"

seasons = [
    "1996-97", "1997-98", "1998-99", "1999-00", "2000-01",
    "2001-02", "2002-03", "2003-04", "2004-05", "2005-06",
    "2006-07", "2007-08", "2008-09", "2009-10", "2010-11",
    "2011-12", "2012-13", "2013-14", "2014-15", "2015-16",
    "2016-17", "2017-18", "2018-19", "2019-20", "2020-21",
    "2021-22", "2022-23", "2023-24", "2024-25", "2025-26",
    "2026-27",
]

keep_cols = [
    "SEASON",
    "PLAYER_ID",
    "PLAYER_NAME",
    "RESTRICTED_AREA_FGA",
    "RESTRICTED_AREA_FGM",
    "IN_THE_PAINT_NON_RA_FGA",
    "IN_THE_PAINT_NON_RA_FGM",
    "MID_RANGE_FGA",
    "MID_RANGE_FGM",
    "LEFT_CORNER_3_FGA",
    "LEFT_CORNER_3_FGM",
    "RIGHT_CORNER_3_FGA",
    "RIGHT_CORNER_3_FGM",
    "ABOVE_THE_BREAK_3_FGA",
    "ABOVE_THE_BREAK_3_FGM",
]

frames = []
for season in seasons:
    resp = leaguedashplayershotlocations.LeagueDashPlayerShotLocations(
        season=season,
        season_type_all_star="Regular Season",
        distance_range="By Zone",
        per_mode_detailed="Totals",
        timeout=60,
    )
    df = resp.get_data_frames()[0]

    df.columns = [
        sub.upper()
        if top == ""
        else (
            f"{top.upper().replace(' ', '_').replace('(', '').replace(')', '').replace('-', '_')}"
            f"_{sub.upper()}"
        )
        for top, sub in df.columns
    ]
    df["SEASON"] = season

    missing_cols = [col for col in keep_cols if col not in df.columns]
    if missing_cols:
        raise ValueError(f"{season}: missing expected columns {missing_cols}")

    frames.append(df[keep_cols])
    print(f"Fetched {season} shot locations: {len(df)} rows")
    time.sleep(1.5)

shot_df = pd.concat(frames, ignore_index=True)

with sqlite3.connect(DB_PATH) as conn:
    shot_df.to_sql("player_shot_locations", conn, if_exists="replace", index=False)
    conn.execute(
        "CREATE INDEX IF NOT EXISTS idx_shots_player_season "
        "ON player_shot_locations (PLAYER_ID, SEASON);"
    )

print(f"Saved {len(shot_df)} total rows to player_shot_locations in {DB_PATH}")