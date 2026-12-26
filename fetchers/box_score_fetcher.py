import sqlite3
import time
import pandas as pd
from nba_api.stats.endpoints import leaguegamelog

frames = []
seasons = [
    "1996-97", "1997-98", "1998-99", "1999-00", "2000-01",
    "2001-02", "2002-03", "2003-04", "2004-05", "2005-06",
    "2006-07", "2007-08", "2008-09", "2009-10", "2010-11",
    "2011-12", "2012-13", "2013-14", "2014-15", "2015-16",
    "2016-17", "2017-18", "2018-19", "2019-20", "2020-21",
    "2021-22", "2022-23", "2023-24", "2024-25", "2025-26",
    "2026-27",
]

for season in seasons:
    log = leaguegamelog.LeagueGameLog(
        season = season,
        season_type_all_star = "Regular Season",
        player_or_team_abbreviation = "P",
        timeout = 60
    )

    df = log.get_data_frames()[0]
    df["SEASON"] = season
    frames.append(df)
    print(f"Fetched {season} season box scores: {len(df)} rows")
    time.sleep(1)

all_players_df = pd.concat(frames, ignore_index = True)
conn = sqlite3.connect("player_data.db")
all_players_df.to_sql("player_box_scores", conn, if_exists = 'replace', index=False)

conn.close()
print(f"Saved {len(all_players_df)} total rows to player_box_scores")