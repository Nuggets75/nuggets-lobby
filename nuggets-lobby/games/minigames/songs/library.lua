-- Lag Clicker song library (Minigames addition).
--
-- The first entry, Off, is the original endless mode. The selector cycles through this
-- list in order.
--
-- To add a song:
--   1. put its map in   songs/<id>.lua next to this file   (Easy / Normal / Hard, generated)
--   2. put its audio in the mod's sounds folder             (XACT .xwb + .xsb, unique bank name)
--   3. add an entry here
--
--   bank, cue : the XACT sound bank and cue that play the song (sounds/<bank>.xsb/.xwb).
--               NuggetsLagClickerOne's cue names end in _normal_clicks from the conversion,
--               but the audio in it is the plain song (no clicks).
--               The banks are the Minigames mod's LagClickerOne / Two under names of their
--               own: FAF does not mount a mod's sounds folder when a .xwb in it has the same
--               file name as one of another mod, so with the Minigames mod installed none of
--               this lobby's sounds (Block Drop's either) would play.
--   artist    : optional
--   offset    : seconds the audio starts late after it is triggered. Raise it if the
--               circles feel early compared to the music, lower it if they feel late.

Songs = {
    { id = 'off', title = 'Off' },
    {
        id = 'circle_the_halls', title = 'circle the halls', artist = 'nekodex',
        bank = 'NuggetsLagClickerOne', cue = 'circle_the_halls_normal_clicks', offset = 0,
    },
    {
        id = 'circles', title = 'circles!', artist = 'nekodex',
        bank = 'NuggetsLagClickerOne', cue = 'circles_normal_clicks', offset = 0,
    },
    {
        id = 'triangles', title = 'triangles', artist = 'cYsmix',
        bank = 'NuggetsLagClickerOne', cue = 'triangles_normal_clicks', offset = 0,
    },
    {
        id = 'future_battlefield', title = 'The Future Battlefield',
        bank = 'NuggetsLagClickerTwo', cue = 'Hardstyle_The_Future_Battlefield', offset = 0,
    },
    {
        id = 'one_planet', title = 'One Planet at a Time',
        bank = 'NuggetsLagClickerTwo', cue = 'Electrified_One_Planet_at_a_time', offset = 0,
    },
}
