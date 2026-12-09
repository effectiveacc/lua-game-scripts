--[[===========================================================================
  QUIZ HOST + SPLEEF ARENA                      Lucifer Lua (v2.86 API)

  >> SneakyAnimals, cutefat, Knatic, botvinnik and dinoguest give orders with
  >> a ! prefix in world chat.  Three are internal to this script:
  >>    !start          - begin a spleef round now, ignore the 5-player minimum
  >>    !skip           - throw away the current question, ask the next one
  >>    !reset Dog      - wipe Dog's 5/5 daily cap and 3-round cooldown
  >> Everything else is relayed straight to the game as a slash command, so
  >> whatever Growtopia accepts after / works after !:
  >>    !ban Dog        -> /ban Dog
  >>    !kick Dog       -> /kick Dog
  >>    !pull Dog       -> /pull Dog
  >>    !fa             -> /fa
  >>    !msg Dog hello  -> /msg Dog hello
  >>    !fav list       -> /fav list
  >> See START_WHITELIST below.

  Normal state is quiz host: a question every minute, 1 Diamond Lock to the
  first correct answer, 5 wins per player per 24 h.

  Every SPLEEF_EVERY_S the bot runs a full spleef round instead, and keeps
  asking quiz questions while the floor drops.  An in-round correct answer
  pays NO Diamond Lock - it buys the winner REENTRY_SECONDS to reach the
  portal, after which everyone still standing in 43-57 at y 13 is kicked.
  The spleef winner is still paid a Diamond Lock at 53,13.
=============================================================================]]

----------------------------------------------------------------------------
-- SECTION 0:  CONTROLS
----------------------------------------------------------------------------

-- ---- who can give orders ----
local START_WHITELIST    = { "SneakyAnimals", "SneakyAnimal", "cutefat", "Knatic",
                             "botvinnik", "dinoguest" }
local CMD_PREFIX         = "!"       -- every order must start with this
local START_WORD         = "start"   -- !start - internal, not a game command
local SKIP_WORD          = "skip"    -- !skip  - internal, not a game command
local RESET_WORD         = "reset"   -- !reset Dog - clears Dog's win ledger
-- Anything else after ! is relayed as a slash command: !kick Dog -> /kick Dog.
local CMD_BLOCKLIST      = {         -- commands the bot refuses to relay
  -- "unaccess", "secureaccount", "trade",   -- uncomment any you want blocked
}
local CMD_GAP_MS         = 400       -- min gap between two relayed commands

-- ---- the schedule ----
local SPLEEF_EVERY_S     = 300       -- a spleef round every 5 minutes
local QUIZ_HOME_X        = 50        -- where the bot hosts the quiz from
local QUIZ_HOME_Y        = 18

-- ---- the quiz ----
local QUESTION_EVERY_S   = 60        -- one question a minute
local FIRST_QUESTION_S   = 10        -- first question this long after gates start
local QUESTION_WINDOW_S  = 50        -- how long an unanswered question stands
local SAFETY_GAP_S       = 8         -- quiet gap before the next question
local PRIZE_ITEM         = 1796      -- Diamond Lock
local QUIZ_PRIZE_COUNT   = 6         -- Diamond Locks for a quiz win
local SPLEEF_PRIZE_COUNT = 20        -- Diamond Locks for winning a spleef
local MAX_WINS_PER_PLAYER= 5         -- quiz wins per 24 h (0 = no cap)
local MAX_SPLEEF_WINS    = 3         -- spleef wins per 24 h, counted separately
local WIN_WINDOW_S       = 86400     -- 24 hours
local WIN_LOCKOUT_S      = 86400
local WIN_COOLDOWN_S     = 180       -- a quiz winner sits out this long
local SPLEEF_SITOUT      = 3         -- spleef rounds a spleef winner sits out
local SAY_GAP_MS         = 1500      -- quiet gap between two bot lines
local PULL_WAIT_MS       = 500       -- after /pull, before the drop
local PICKUP_WAIT_MS     = 8000      -- before the bot takes an unclaimed prize back
local KICK_WINNER        = true

-- ---- quiz prizes DURING a spleef round ----
-- In-round quiz wins buy a way back into the arena, not a Diamond Lock.
local SPLEEF_QUIZ_PRIZE  = false     -- true = pay a DL in-round like before
local REENTRY_SECONDS    = 3         -- head start to reach the portal
local SWEEP_ENABLED      = true      -- then kick whoever is still in the strip
local SWEEP_X1, SWEEP_X2 = 43, 57    -- the dead-players strip under the arena
local SWEEP_Y            = 13
local SWEEP_SPARE_WINNER = false     -- true = never kick the quiz winner
local SWEEP_KICK_GAP_MS  = 300       -- gap between kicks so it isn't spam
local PRIZE_DROP_X       = 53        -- the bot hands prizes over here during spleef
local PRIZE_DROP_Y       = 13

-- ---- the arena ----
local FLOOR_Y            = 11
local GATE_GROUPS = {
  { stand = { 44, 13 }, gates = { 42, 43, 44, 45, 46 } },
  { stand = { 49, 13 }, gates = { 47, 48, 49, 50, 51 } },
  { stand = { 54, 13 }, gates = { 52, 53, 54, 55, 56 } },
  { stand = { 56, 13 }, gates = { 55, 56, 57, 58 } },
}
local ENTRANCES = {
  { name = "left",  stand = { 40, 10 }, gate = { 41, 10 } },
  { name = "right", stand = { 60, 10 }, gate = { 59, 10 } },
}
local BOX_X1, BOX_Y1     = 42, 0
local BOX_X2, BOX_Y2     = 58, 11
local MIN_PLAYERS        = 5
local GATE_OPEN_FLAG     = 64        -- bit set in tile.flags = gate is OPEN

local JOIN_SECONDS       = 30
local JOIN_REMINDER      = true
local COLLAPSE_INTERVAL_S= 4
local COLLAPSE_SKIP_CHANCE= 2
local PHASE2_INTERVAL_S  = 5
local DOUBLE_OPEN_CHANCE = 3
local ENDGAME_INTERVAL_S = 10
local WIN_CHECK_DELAY_S  = 20
local WIN_CHECK_EVERY_S  = 5
local WIN_CONFIRM_CHECKS = 3
local EMPTY_ABORT_CHECKS = 3
local ROUND_GAP_S        = 5
local SPLEEF_MAX_S       = 420       -- give up on a round after this long

-- ---- mechanics ----
local PUNCH_GAP_MS       = 300
local POSITION_SETTLE_MS = 200
local ENTRANCE_DELAY_MS  = 500
local VERIFY_DELAY_MS    = 250
local PUNCH_TRIES        = 3
local PATHFIND_TRIES     = 8
local PATH_RETRY_MS      = 1000
local SHOW_MSG_INDEX     = true
local DEBUG_BOX          = false
local DEBUG_CHAT         = true      -- logs every chat line + the name read from it

-- ---- saving ----
local SAVE_ENABLED       = true
local SAVE_DIR           = "C:\\Users\\thepo\\Downloads\\Lucifer v2.89"
local SAVE_FILE          = "quiz_wins.txt"
local GATE_FILE          = "spleef_gates.txt"
local SAVE_EVERY_S       = 600

----------------------------------------------------------------------------
-- SECTION 1:  CHAT LINES   (one is picked at random each time)
----------------------------------------------------------------------------

local JOIN_MESSAGES = {
  "`2Spleef is OPEN! `030 seconds to join",
  "`4[`eSPLEEF`4] `0Open - `e30s `0to join",
  "`6>> `eSPLEEF OPEN `6<< `030 seconds to join",
  "`eSPLEEF IS OPEN `4- `e30 SECONDS TO JOIN",
  "`7--- `2SPLEEF `7--- `0join now, `e30s",
  "`2Spleef open. 30s to join.",
  "`eJOIN NOW `7| `0Spleef starts in `430 seconds",
  "`2S`4P`2L`4E`2E`4F `0is open `7- `e30s to join",
  "`6[!] `eSpleef is open `6[!] `030 seconds",
  "`7[`2SPLEEF`7] `0Doors open for `e30 `0seconds",
}

local CLOSING_MESSAGES = {
  "`4GATES CLOSING! `0No more entries.",
  "`4[`eCLOSING`4] `0Gates shut - good luck!",
  "`6>> `eGATES CLOSING `6<< `0last chance gone",
  "`4CLOSING GATES `0- `elast one standing wins!",
  "`7--- `4GATES CLOSING `7---",
  "`4Gates closing. Good luck.",
}

-- Shown when a round ends with nobody left standing.
local ABANDON_MESSAGES = {
  "`4Round over `7- `0nobody left in the arena. Back to the quiz.",
  "`6[!] `0Spleef cancelled `7- `0the arena emptied out.",
  "`7--- `4ROUND ABANDONED `7--- `0no one standing",
  "`4No winner this round. `0Quiz is back on - next spleef soon.",
}

local NEED_PLAYERS_MESSAGES = {
  "`4Need `e5 `4players to start! `7Only %d in.",
  "`6[!] `0Not enough players - need `e5`0, got `e%d",
  "`7--- `4NEED 5 PLAYERS `7--- `0currently `e%d",
  "`eWAITING `7| `0Spleef needs `e5 `0players, `e%d `0inside",
}

-- %s = winner name
local SPLEEF_WIN_MESSAGES = {
  "`2>> CONGRATULATIONS `e%s`2 <<  `0you win!",
  "`6[!] `e%s `0wins the Spleef! `6[!]",
  "`4>>> `eWINNER `4<<< `0%s `7- last one standing",
  "`2Congrats `e%s`0! Diamond Lock incoming.",
  "`7--- `2WINNER`7: `e%s `7---",
}

-- %s = winner name, %d = seconds
local REENTRY_MESSAGES = {
  "`2CORRECT `e%s`2! `0You have `e%ds `0to reach the portal - everyone else is OUT.",
  "`6[!] `e%s `0got it! `e%ds `0to get back in. `4Anyone left below is kicked.",
  "`2>> `e%s `2<< `0back in the game! `7%ds to the portal, the rest are out.",
  "`4CLEARING THE FLOOR `7- `e%s `0has `e%ds `0to reach the portal.",
}

local MSG_RESET = "`7[`2RESET`7] `e%s `0is clear - wins and cooldown wiped."

-- %s = blocked winner, %s = why, %s = who gets it instead
local MSG_SITOUT_PASS = "`e%s `0won but is `4%s `7- prize goes to `e%s"
local MSG_SITOUT_NONE = "`e%s `0won but is `4%s `7- no prize this round."

-- %s = name, %d = wins so far, %d = cap
local QUIZ_WIN_MESSAGES = {
  "`2>> CORRECT `e%s`2 <<  `7[%d/%d wins]",
  "`6[!] `e%s `0got it! `7[%d/%d wins]",
  "`4>>> `eWINNER `4<<< `0%s `7[%d/%d]",
  "`2Nice one `e%s`0! `7[%d/%d wins]",
  "`7--- `2CORRECT`7: `e%s `7[%d/%d] ---",
}

-- %s = name, %d/%d = cap, %s = time left
local QUIZ_MAXED_MESSAGES = {
  "`4>> %s  %d/%d WINS <<  `0Back in `e~%s`0 - let others have a turn!",
  "`6[!] `e%s `0hit `e%d/%d`0 wins. Back in `e~%s",
  "`7--- `4%s %d/%d `7--- `0come back in `e~%s",
}

local QUIZ_SKIP_MESSAGES = {
  "`7Question skipped. Next one coming up.",
  "`6[!] `0Skipped - new question shortly.",
}

-- %s = the answer the bot was looking for.
local QUIZ_TIMEOUT_MESSAGES = {
  "`7Answer was: `e%s`7. Nobody got it, next one coming up.",
  "`0Answer: `e%s`0. `7No winner that time - next question soon.",
  "`6[!] `0It was `e%s`0. `7Nobody got it, next one coming up.",
}

-- Words that get coloured when the bot reads a question out.
local COLOUR_WORDS = {
  good = "`2", best = "`2", reward = "`2", rewards = "`2", charity = "`2",
  kind = "`2", kindness = "`2", blessing = "`2", deed = "`2", deeds = "`2",
  patience = "`2", honest = "`2", thank = "`2", help = "`2",
  sin = "`4", sins = "`4", avoid = "`4", forbids = "`4", forbidden = "`4",
  never = "`4", bad = "`4", wrong = "`4", quit = "`4", quitting = "`4",
  quran = "`9", prophet = "`9", islam = "`9", muslim = "`9", muslims = "`9",
  ramadan = "`9", mecca = "`9", medina = "`9", prayer = "`9", mosque = "`9",
  name = "`6", which = "`6", what = "`6", who = "`6", when = "`6", how = "`6",
}

local MSG_ASK      = "`0Q: %s  `7(first correct wins)"
local MSG_ASK_PICK = "`0Q: %s  `7(I picked ONE answer - guess it)"

-- QUESTIONS
----------------------------------------------------------------------------
-- Two kinds of entry.
--
--   pick = true  -> an OPEN question. `a` is a list of GROUPS, one group per
--   valid answer, holding every spelling of it. Each round the bot secretly
--   chooses ONE group; only that answer wins, and any spelling in the group
--   counts, so "bohong" and "lying" are the same answer and never split a
--   winner. You still have to know a real answer, but knowing twenty of them
--   is no advantage over knowing one - which is what lets new players win.
--
--   no pick     -> a FACTUAL question. One answer, every listed spelling wins.
--
-- Matching is whole-word and case-insensitive, so "jawabannya sabar" and
-- "SABAR!!" both count. Keep questions under ~90 characters.
-- To drop a category, comment out its addAll(...) line at the bottom.

local Q_ISLAM_OPEN = {
  { q = "Name one of the five pillars of Islam.", pick = true, a = {
      { "shahada", "shahadah", "syahadat" },
      { "salah", "salat", "sholat", "solat", "prayer", "sembahyang" },
      { "zakat", "zakah" },
      { "sawm", "saum", "puasa", "fasting" },
      { "hajj", "haji", "hajji" },
  } },
  { q = "Name one good deed you can do today.", pick = true, a = {
      { "smile", "senyum" },
      { "sadaqah", "sedekah", "charity" },
      { "help", "tolong", "membantu" },
      { "dua", "doa" },
      { "salam" },
      { "forgive", "maaf", "forgiveness" },
      { "quran" },
      { "dhikr", "zikir" },
      { "visit the sick", "jenguk" },
      { "feed", "beri makan" },
      { "istighfar" },
      { "clean", "bersih" },
  } },
  { q = "Name one sin a Muslim should avoid.", pick = true, a = {
      { "lying", "lie", "bohong", "dusta" },
      { "backbiting", "ghibah", "gibah", "gossip" },
      { "stealing", "steal", "mencuri", "curi" },
      { "arrogance", "pride", "sombong" },
      { "envy", "jealousy", "hasad", "iri", "dengki" },
      { "anger", "marah", "amarah" },
      { "cheating", "curang" },
      { "gambling", "judi" },
      { "alcohol", "khamr", "miras" },
      { "riba", "usury", "interest" },
      { "zina", "adultery" },
      { "slander", "fitnah" },
      { "lust", "nafsu" },
  } },
  { q = "Name a prophet mentioned in the Quran.", pick = true, a = {
      { "adam" },
      { "nuh", "noah" },
      { "ibrahim", "abraham" },
      { "ismail", "ishmael" },
      { "ishaq", "isaac" },
      { "yaqub", "jacob" },
      { "yusuf", "joseph" },
      { "musa", "moses" },
      { "harun", "aaron" },
      { "dawud", "david" },
      { "sulaiman", "solomon" },
      { "ayyub", "job" },
      { "yunus", "jonah" },
      { "zakariya" },
      { "yahya" },
      { "isa", "jesus" },
      { "muhammad" },
      { "idris" },
      { "hud" },
      { "salih" },
      { "lut", "lot" },
      { "shuaib" },
      { "ilyas", "elias" },
  } },
  { q = "Name one of the 99 beautiful names (Asmaul Husna).", pick = true, a = {
      { "ar rahman", "rahman" },
      { "ar rahim", "rahim" },
      { "al malik", "malik" },
      { "as salam" },
      { "al aziz", "aziz" },
      { "al ghafur", "ghafur" },
      { "al wadud", "wadud" },
      { "al latif", "latif" },
      { "al karim", "karim" },
      { "al hakim", "hakim" },
      { "al khaliq", "khaliq" },
      { "ar razzaq", "razzaq" },
      { "al quddus", "quddus" },
  } },
  { q = "Name any surah of the Quran.", pick = true, a = {
      { "fatihah", "fatiha" },
      { "baqarah" },
      { "imran" },
      { "nisa" },
      { "maidah" },
      { "yusuf" },
      { "kahf" },
      { "maryam" },
      { "taha" },
      { "yasin" },
      { "rahman" },
      { "waqiah" },
      { "mulk" },
      { "nuh" },
      { "ikhlas" },
      { "falaq" },
      { "nas" },
      { "kawthar", "kautsar" },
      { "asr" },
      { "fil" },
      { "quraysh" },
      { "maun" },
      { "lahab" },
      { "nasr" },
      { "duha" },
      { "qadr" },
  } },
  { q = "Name one thing you can give as sadaqah.", pick = true, a = {
      { "money", "uang" },
      { "food", "makanan" },
      { "water", "air" },
      { "smile", "senyum" },
      { "time", "waktu" },
      { "knowledge", "ilmu" },
      { "clothes", "baju", "pakaian" },
      { "help", "tolong" },
      { "book", "buku" },
  } },
  { q = "Name one quality of a good Muslim.", pick = true, a = {
      { "honest", "honesty", "jujur" },
      { "kind", "kindness", "baik" },
      { "patient", "patience", "sabar" },
      { "generous", "generosity", "dermawan" },
      { "humble", "humility", "rendah hati" },
      { "trustworthy", "amanah" },
      { "merciful", "mercy", "penyayang" },
      { "forgiving", "pemaaf" },
      { "grateful", "syukur" },
      { "respectful", "sopan" },
  } },
  { q = "Name one way to be good to your parents.", pick = true, a = {
      { "obey", "patuh" },
      { "help", "tolong" },
      { "respect", "hormat" },
      { "dua", "doa" },
      { "listen", "dengar" },
      { "visit", "kunjungi" },
      { "serve", "layani" },
      { "kind words", "kata baik" },
      { "patience", "sabar" },
      { "money", "uang" },
  } },
  { q = "Name something that is charity even with no money.", pick = true, a = {
      { "smile", "senyum" },
      { "good word", "kind word", "kata baik" },
      { "salam" },
      { "help", "tolong" },
      { "dua", "doa" },
      { "advice", "nasihat" },
      { "teaching", "ajar", "ilmu" },
      { "removing harm", "singkirkan duri" },
      { "listening", "dengar" },
  } },
  { q = "Which meat is forbidden in Islam?", a = { "pork", "pig", "babi" } },
  { q = "Which two weekdays are sunnah to fast?", a = { "monday", "thursday", "senin", "kamis" } },
  { q = "Name one right your neighbour has over you.", pick = true, a = {
      { "kindness", "baik" },
      { "safety", "aman" },
      { "food", "makanan" },
      { "help", "tolong" },
      { "greeting", "salam" },
      { "no harm", "not harming", "tidak menyakiti" },
      { "respect", "hormat" },
      { "visit", "kunjungi" },
  } },
  { q = "Name one deed that earns reward without spending money.", pick = true, a = {
      { "dhikr", "zikir" },
      { "dua", "doa" },
      { "smile", "senyum" },
      { "salam" },
      { "istighfar" },
      { "prayer", "sholat" },
      { "helping", "tolong" },
      { "fasting", "puasa" },
      { "quran" },
      { "patience", "sabar" },
      { "forgiving", "maaf" },
  } },
  { q = "Name one thing that increases your reward in Ramadan.", pick = true, a = {
      { "quran" },
      { "charity", "sadaqah", "sedekah" },
      { "prayer", "sholat" },
      { "taraweeh", "tarawih" },
      { "dua", "doa" },
      { "tahajud" },
      { "fasting", "puasa" },
      { "feeding", "beri makan" },
      { "itikaf" },
      { "dhikr", "zikir" },
  } },
  { q = "Name one blessing you can be thankful for right now.", pick = true, a = {
      { "health", "sehat", "kesehatan" },
      { "family", "keluarga" },
      { "food", "makanan" },
      { "water", "air" },
      { "islam" },
      { "iman", "faith" },
      { "eyes", "mata" },
      { "life", "hidup" },
      { "parents", "orang tua" },
      { "home", "rumah" },
  } },
  { q = "Name one way to control your anger.", pick = true, a = {
      { "wudu", "wudhu", "ablution" },
      { "silence", "diam" },
      { "sit down", "duduk" },
      { "walk away", "pergi" },
      { "dua", "doa" },
      { "istighfar" },
      { "water", "air" },
      { "patience", "sabar" },
  } },
  { q = "Name one thing that protects you from shaitan.", pick = true, a = {
      { "dua", "doa" },
      { "dhikr", "zikir" },
      { "quran" },
      { "ayatul kursi", "ayat kursi" },
      { "istighfar" },
      { "prayer", "sholat" },
      { "wudu", "wudhu" },
      { "bismillah" },
      { "salam" },
  } },
  { q = "What is the sunnah tooth-cleaning twig called?", a = { "siwak", "miswak" } },
  { q = "What do Muslims say on hearing bad news?", a = { "inna lillah", "innalillahi", "innalillah" } },
  { q = "Name something a Muslim should never say about others.", pick = true, a = {
      { "lies", "lie", "lying", "bohong" },
      { "backbiting", "ghibah", "gibah" },
      { "gossip" },
      { "slander", "fitnah" },
      { "insult", "hinaan" },
      { "mocking", "ejek" },
      { "cursing", "swearing" },
  } },
  { q = "Name one way to earn reward even after you die.", pick = true, a = {
      { "sadaqah jariyah", "jariyah" },
      { "knowledge", "ilmu" },
      { "righteous child", "anak" },
      { "dua", "doa" },
      { "well", "sumur" },
      { "mosque", "masjid" },
      { "book", "buku" },
      { "charity", "sedekah" },
      { "tree", "pohon" },
  } },
  { q = "Name one good thing to do on a Friday.", pick = true, a = {
      { "jumuah", "jumat", "jumaat" },
      { "ghusl", "mandi" },
      { "surah kahf", "kahf" },
      { "salawat", "sholawat" },
      { "dua", "doa" },
      { "come early", "awal" },
      { "clean clothes", "baju bersih" },
      { "perfume", "parfum" },
  } },
  { q = "Name one person you should be especially kind to.", pick = true, a = {
      { "parents", "orang tua" },
      { "mother", "ibu" },
      { "father", "ayah" },
      { "neighbour", "neighbor", "tetangga" },
      { "orphan", "yatim" },
      { "the poor", "miskin" },
      { "family", "keluarga" },
      { "teacher", "guru" },
      { "elderly", "lansia" },
      { "guest", "tamu" },
      { "wife", "istri" },
      { "husband", "suami" },
      { "animals", "hewan" },
  } },
  { q = "Name one thing the Prophet loved to do.", pick = true, a = {
      { "pray", "sholat" },
      { "fast", "puasa" },
      { "help", "tolong" },
      { "smile", "senyum" },
      { "honey", "madu" },
      { "miswak", "siwak" },
      { "charity", "sedekah" },
      { "dua", "doa" },
      { "forgive", "maaf" },
      { "visit the sick", "jenguk" },
  } },
  { q = "In which prayer position is a person closest in supplication?", a = { "sujud", "sujood", "prostration" } },
  { q = "Name something you can do for someone who has died.", pick = true, a = {
      { "dua", "doa" },
      { "sadaqah", "sedekah", "charity" },
      { "quran" },
      { "yasin" },
      { "hajj" },
      { "forgive", "maaf" },
      { "pay their debt", "hutang" },
  } },
  { q = "Name one thing that increases love between people.", pick = true, a = {
      { "salam" },
      { "gift", "hadiah" },
      { "smile", "senyum" },
      { "forgiveness", "maaf" },
      { "visiting", "silaturahmi" },
      { "dua", "doa" },
      { "honesty", "jujur" },
      { "kind words", "kata baik" },
      { "sharing", "berbagi" },
  } },
  { q = "Name a bad habit worth quitting.", pick = true, a = {
      { "smoking", "rokok" },
      { "gossip", "ghibah" },
      { "lying", "bohong" },
      { "laziness", "malas" },
      { "gambling", "judi" },
      { "staying up late", "begadang" },
      { "wasting time", "buang waktu" },
      { "anger", "marah" },
      { "overeating" },
  } },
  { q = "Name one thing to do before you sleep.", pick = true, a = {
      { "wudu", "wudhu" },
      { "dua", "doa" },
      { "ayatul kursi", "ayat kursi" },
      { "ikhlas" },
      { "istighfar" },
      { "forgive", "maaf" },
      { "siwak", "brush teeth", "sikat gigi" },
      { "quran" },
  } },
  { q = "Name a way to show respect to your teacher.", pick = true, a = {
      { "listen", "dengar" },
      { "greet", "salam" },
      { "thank", "terima kasih" },
      { "attention", "perhatian" },
      { "humble", "rendah hati" },
      { "dua", "doa" },
      { "quiet", "diam" },
      { "study", "belajar" },
      { "on time", "tepat waktu" },
  } },
  { q = "Which phrase means \"glory be to the Most High\"?", a = { "subhanallah", "subhanalloh" } },
}

local Q_ISLAM_FACT = {
  { q = "How many surahs (chapters) are in the Quran?", a = { "114" } },
  { q = "Which surah opens the Quran?", a = { "al fatihah", "alfatihah", "fatihah", "fatiha" } },
  { q = "How many obligatory prayers does a Muslim pray daily?", a = { "5", "lima", "five" } },
  { q = "In which month do Muslims fast?", a = { "ramadan", "ramadhan" } },
  { q = "What is the pilgrimage to Mecca called?", a = { "hajj", "haji", "hajji" } },
  { q = "Which angel brought the revelation to the Prophet?", a = { "jibril", "jibreel", "gabriel", "jibrail" } },
  { q = "In which city was the Prophet Muhammad born?", a = { "mecca", "makkah", "mekah", "mekkah" } },
  { q = "Which city did the Prophet migrate to?", a = { "medina", "madinah", "madina" } },
  { q = "The Islamic calendar counts from which event?", a = { "hijrah", "hijra", "hijrat" } },
  { q = "Over how many years was the Quran revealed?", a = { "23" } },
  { q = "Which prophet is named most often in the Quran?", a = { "musa", "moses" } },
  { q = "Which woman is mentioned by name in the Quran?", a = { "maryam", "mary", "maria" } },
  { q = "What is Jesus called in the Quran?", a = { "isa" } },
  { q = "What is the longest surah in the Quran?", a = { "al baqarah", "albaqarah", "baqarah" } },
  { q = "What was the first word revealed of the Quran?", a = { "iqra", "read", "bacalah", "baca" } },
  { q = "Zakat on savings is what percentage?", a = { "2.5" } },
  { q = "What is the direction of prayer called?", a = { "qibla", "qiblah", "kiblat" } },
  { q = "What is the cube-shaped building in Mecca called?", a = { "kaaba", "kabah", "kaba", "ka bah" } },
  { q = "How many names are in the Asmaul Husna?", a = { "99" } },
  { q = "What is the declaration of faith called?", a = { "shahada", "shahadah", "syahadat", "sahadat" } },
  { q = "Which prophet was swallowed by a great fish?", a = { "yunus", "jonah" } },
  { q = "Into how many juz is the Quran divided?", a = { "30" } },
  { q = "What is the Arabic word for patience?", a = { "sabr", "sabar", "shabr" } },
  { q = "What is the Arabic word for gratitude?", a = { "shukr", "syukur", "shukur" } },
  { q = "What is the Arabic word for backbiting?", a = { "ghibah", "gibah", "gheebah" } },
  { q = "What is the Arabic word for trustworthiness?", a = { "amanah", "amana" } },
  { q = "How many rakahs are in the Maghrib prayer?", a = { "3", "tiga", "three" } },
  { q = "How many rakahs are in the Fajr prayer?", a = { "2", "dua", "two" } },
  { q = "What is the call to prayer called?", a = { "adhan", "azan", "adzan", "athan" } },
  { q = "What is the pre-dawn meal in Ramadan called?", a = { "suhoor", "sahur", "sahoor", "sehri" } },
  { q = "What is the meal that breaks the fast called?", a = { "iftar", "ifthar", "buka puasa", "berbuka" } },
  { q = "Who was the Prophet's first wife?", a = { "khadijah", "khadija" } },
  { q = "What is the name of the famous well in Mecca?", a = { "zamzam", "zam zam" } },
  { q = "Which scholar's name gave us the word algorithm?", a = { "al khwarizmi", "alkhwarizmi", "khwarizmi" } },
  { q = "The word algebra comes from which Arabic word?", a = { "al jabr", "aljabr", "jabr" } },
  { q = "The House of Wisdom library was in which city?", a = { "baghdad" } },
  { q = "What do Muslims say when they greet each other?", a = { "salam", "assalamualaikum", "assalamu alaikum", "salamualaikum" } },
  { q = "What do you say before you eat?", a = { "bismillah", "basmallah" } },
  { q = "What do you say when something good happens?", a = { "alhamdulillah", "hamdallah", "alhamdulilah" } },
  { q = "What do you say when you see something beautiful?", a = { "masha allah", "mashaallah", "masyaallah", "masyallah" } },
  { q = "What do you say to ask for forgiveness?", a = { "astaghfirullah", "astagfirullah", "istighfar" } },
  { q = "The Prophet said the strong person controls what?", a = { "anger", "marah", "amarah", "temper" } },
  { q = "The Prophet said a smile to your brother is a form of what?", a = { "charity", "sadaqah", "sedekah" } },
  { q = "Modesty (haya) is described as part of what?", a = { "faith", "iman", "belief" } },
  { q = "What should a Muslim lower to guard the heart?", a = { "gaze", "eyes", "pandangan", "mata" } },
  { q = "If you cannot say something good, what should you do?", a = { "silent", "silence", "diam", "say nothing", "quiet" } },
  { q = "What title did the Prophet earn for being trustworthy?", a = { "al amin", "alamin", "amin" } },
}

local Q_HISTORY_OPEN = {
  { q = "Which country has the most Muslims in the world?", a = { "indonesia" } },
  { q = "Which Indonesian island is Jakarta on?", a = { "java", "jawa" } },
  { q = "Which ancient civilisation built the pyramids?", a = { "egypt", "egyptians", "mesir" } },
  { q = "Which empire conquered Constantinople in 1453?", a = { "ottoman", "utsmani", "usmani" } },
  { q = "Which Muslim traveller wrote the Rihla?", a = { "ibn battuta", "battuta" } },
  { q = "Which wonder of the world is in Agra, India?", a = { "taj mahal", "tajmahal" } },
  { q = "Who worked out gravity after watching an apple fall?", a = { "newton" } },
  { q = "What is the official language of Indonesia?", a = { "indonesian", "bahasa indonesia", "bahasa" } },
  { q = "Which European country is shaped like a boot?", a = { "italy", "italia" } },
  { q = "Which is the largest continent?", a = { "asia" } },
  { q = "Which sea separates Europe from Africa?", a = { "mediterranean", "mediterania" } },
  { q = "Who led the Muslims to retake Jerusalem in 1187?", a = { "saladin", "salahuddin", "salahudin" } },
}

local Q_HISTORY_FACT = {
  { q = "In which year did Indonesia declare independence?", a = { "1945" } },
  { q = "Who was Indonesia's first president?", a = { "sukarno", "soekarno" } },
  { q = "Borobudur was built as a temple of which religion?", a = { "buddhism", "buddhist", "buddha", "budha" } },
  { q = "The Majapahit empire was centred on which island?", a = { "java", "jawa" } },
  { q = "Gajah Mada was prime minister of which empire?", a = { "majapahit" } },
  { q = "Which country colonised Indonesia before 1945?", a = { "netherlands", "dutch", "belanda", "holland" } },
  { q = "The world's oldest running university is in which country?", a = { "morocco", "maroko" } },
  { q = "In which year did World War 2 end?", a = { "1945" } },
  { q = "In which year did World War 2 begin?", a = { "1939" } },
  { q = "In which year did World War 1 begin?", a = { "1914" } },
  { q = "Constantinople was conquered in which year?", a = { "1453" } },
  { q = "Who was the first caliph after the Prophet?", a = { "abu bakr", "abubakar", "abu bakar" } },
  { q = "Who was the second caliph of Islam?", a = { "umar", "omar" } },
  { q = "Suleiman the Magnificent ruled which empire?", a = { "ottoman", "ottomans", "utsmani", "usmani" } },
  { q = "In which year did humans first land on the moon?", a = { "1969" } },
  { q = "Who was the first person to walk on the moon?", a = { "armstrong" } },
  { q = "Who was the first person in space?", a = { "gagarin" } },
  { q = "The traveller Ibn Battuta came from which country?", a = { "morocco", "maroko" } },
  { q = "Which emperor built the Taj Mahal?", a = { "shah jahan", "shahjahan" } },
  { q = "Al-Zahrawi is seen as a pioneer of which field?", a = { "surgery", "bedah", "surgeon" } },
  { q = "Ibn Sina wrote a famous book on which subject?", a = { "medicine", "kedokteran", "obat", "tibb" } },
  { q = "The Alhambra palace is in which country?", a = { "spain", "spanyol", "espana" } },
}

local Q_GENERAL_OPEN = {
  { q = "Which planet is known as the Red Planet?", a = { "mars" } },
  { q = "How many colours are in a rainbow?", a = { "7", "tujuh", "seven" } },
  { q = "What is the largest prime number under 20?", a = { "19" } },
  { q = "Which bird lays the largest egg?", a = { "ostrich", "burung unta" } },
  { q = "Which fruit is called the king of fruits?", a = { "durian" } },
  { q = "How many hours of sleep should an adult get?", a = { "8", "delapan", "eight" } },
  { q = "How many litres of water should an adult drink daily?", a = { "2", "dua", "two" } },
  { q = "What number do you call for the police in Indonesia?", a = { "110" } },
  { q = "How many players are on court in a volleyball team?", a = { "6", "enam", "six" } },
  { q = "Which ocean lies between Indonesia and Africa?", a = { "indian", "hindia", "indian ocean" } },
  { q = "Which metal is liquid at room temperature?", a = { "mercury", "merkuri", "raksa" } },
  { q = "How many sides does a pentagon have?", a = { "5", "lima", "five" } },
  { q = "Which is the largest country in Africa by area?", a = { "algeria", "aljazair" } },
  { q = "How many times a day should you brush your teeth?", a = { "2", "dua", "twice" } },
  { q = "Which vegetable is famous for helping eyesight?", a = { "carrot", "wortel" } },
  { q = "Which Indonesian instrument is made of bamboo tubes?", a = { "angklung" } },
  { q = "What is the fastest way to cross an ocean?", a = { "plane", "pesawat", "aeroplane", "airplane" } },
  { q = "Who leads the prayer in a mosque?", a = { "imam" } },
  { q = "On which day is the congregational prayer held?", a = { "friday", "jumat", "jumaat" } },
  { q = "Which is the first month of the Islamic calendar?", a = { "muharram" } },
  { q = "Name a way to avoid wasting money.", pick = true, a = {
      { "budget" },
      { "save", "menabung", "nabung" },
      { "spend less" },
      { "cook at home", "masak" },
      { "walk", "jalan" },
      { "avoid debt", "hutang" },
      { "make a list" },
      { "patience", "sabar" },
      { "no smoking", "rokok" },
  } },
  { q = "Name something that is free but valuable.", pick = true, a = {
      { "time", "waktu" },
      { "health", "sehat", "kesehatan" },
      { "family", "keluarga" },
      { "friendship", "teman" },
      { "knowledge", "ilmu" },
      { "smile", "senyum" },
      { "water", "air" },
      { "sunlight", "matahari" },
      { "dua", "doa" },
      { "peace", "damai" },
      { "faith", "iman" },
  } },
  { q = "Name a skill worth learning.", pick = true, a = {
      { "coding", "programming" },
      { "cooking", "masak" },
      { "writing", "menulis" },
      { "english", "inggris" },
      { "arabic", "arab" },
      { "swimming", "renang" },
      { "driving", "nyetir" },
      { "design" },
      { "typing" },
      { "maths", "matematika" },
      { "sewing", "jahit" },
      { "repair", "servis" },
      { "quran", "tajwid" },
  } },
  { q = "Name something you should never share online.", pick = true, a = {
      { "password" },
      { "pin" },
      { "otp" },
      { "address", "alamat" },
      { "phone number", "nomor hp" },
      { "bank details", "bank" },
      { "card number", "kartu" },
      { "id", "ktp", "nik" },
      { "location", "lokasi" },
  } },
  { q = "Name a way to stay safe online.", pick = true, a = {
      { "strong password", "password" },
      { "2fa" },
      { "antivirus" },
      { "update" },
      { "verify", "cek" },
      { "block", "blokir" },
      { "report", "lapor" },
      { "log out", "logout" },
      { "backup" },
      { "do not click", "jangan klik" },
  } },
  { q = "Name something you can recycle.", pick = true, a = {
      { "paper", "kertas" },
      { "plastic", "plastik" },
      { "glass", "kaca" },
      { "metal", "logam" },
      { "cardboard", "kardus" },
      { "bottle", "botol" },
      { "tin", "kaleng" },
      { "aluminium" },
  } },
  { q = "Name a natural disaster.", pick = true, a = {
      { "earthquake", "gempa" },
      { "flood", "banjir" },
      { "tsunami" },
      { "volcano", "gunung meletus" },
      { "landslide", "longsor" },
      { "storm", "badai" },
      { "drought", "kekeringan" },
      { "hurricane", "typhoon" },
      { "wildfire", "kebakaran" },
  } },
  { q = "Name an animal found in Indonesia.", pick = true, a = {
      { "orangutan" },
      { "komodo" },
      { "tiger", "harimau" },
      { "elephant", "gajah" },
      { "rhino", "badak" },
      { "monkey", "monyet" },
      { "snake", "ular" },
      { "anoa" },
      { "babirusa" },
      { "cendrawasih" },
      { "buffalo", "kerbau" },
      { "eagle", "elang" },
  } },
  { q = "Name something that is good for your brain.", pick = true, a = {
      { "sleep", "tidur" },
      { "reading", "baca", "membaca" },
      { "water", "air" },
      { "exercise", "olahraga" },
      { "learning", "belajar" },
      { "quran" },
      { "puzzle" },
      { "fish", "ikan" },
      { "walking", "jalan" },
      { "rest", "istirahat" },
  } },
  { q = "Name a reason to drink more water.", pick = true, a = {
      { "health", "sehat" },
      { "energy", "energi" },
      { "skin", "kulit" },
      { "kidney", "ginjal" },
      { "focus", "fokus" },
      { "thirst", "haus" },
      { "digestion", "pencernaan" },
      { "headache", "sakit kepala" },
  } },
  { q = "Name something you should do when you wake up.", pick = true, a = {
      { "dua", "doa" },
      { "wudu", "wudhu" },
      { "pray", "sholat", "subuh" },
      { "drink water", "minum" },
      { "stretch" },
      { "make the bed" },
      { "bismillah" },
      { "alhamdulillah" },
      { "brush teeth", "sikat gigi" },
  } },
  { q = "Name a way to be a good friend.", pick = true, a = {
      { "listen", "dengar" },
      { "honest", "jujur" },
      { "loyal", "setia" },
      { "help", "tolong" },
      { "forgive", "maaf" },
      { "give time", "waktu" },
      { "advice", "nasihat" },
      { "defend", "bela" },
      { "kind", "baik" },
      { "patient", "sabar" },
  } },
}

local Q_GENERAL_FACT = {
  { q = "What number do you call for any emergency in Indonesia?", a = { "112" } },
  { q = "How many minutes should you cool a burn under water?", a = { "20" } },
  { q = "How many seconds should you wash your hands with soap?", a = { "20" } },
  { q = "How many bones are in an adult human body?", a = { "206" } },
  { q = "How many hearts does an octopus have?", a = { "3", "tiga", "three" } },
  { q = "What is the largest planet in our solar system?", a = { "jupiter" } },
  { q = "How many continents are there?", a = { "7", "tujuh", "seven" } },
  { q = "Water boils at how many degrees Celsius at sea level?", a = { "100" } },
  { q = "What is the biggest ocean on Earth?", a = { "pacific", "pasifik" } },
  { q = "What is the fastest land animal?", a = { "cheetah", "citah" } },
  { q = "What is the hardest natural substance?", a = { "diamond", "berlian", "intan" } },
  { q = "What is the ambulance number in Indonesia?", a = { "118", "119" } },
  { q = "What is H2O better known as?", a = { "water", "air" } },
  { q = "How many zeros are in one million?", a = { "6", "enam", "six" } },
  { q = "Which planet is closest to the Sun?", a = { "mercury", "merkurius" } },
  { q = "What is the largest animal on Earth?", a = { "blue whale", "whale", "paus biru", "paus" } },
  { q = "What number do you call to report a fire in Indonesia?", a = { "113" } },
  { q = "Yellow plus blue makes which colour?", a = { "green", "hijau" } },
}

local function merge(a, b)
  local out = {}
  for _, e in ipairs(a) do out[#out + 1] = e end
  for _, e in ipairs(b) do out[#out + 1] = e end
  return out
end

local Q_ISLAM   = merge(Q_ISLAM_OPEN,   Q_ISLAM_FACT)
local Q_HISTORY = merge(Q_HISTORY_OPEN, Q_HISTORY_FACT)
local Q_GENERAL = merge(Q_GENERAL_OPEN, Q_GENERAL_FACT)

local QUESTIONS = {}
local function addAll(source)
  for _, entry in ipairs(source) do QUESTIONS[#QUESTIONS + 1] = entry end
end
addAll(Q_ISLAM)       -- comment out a line to drop that whole category
addAll(Q_HISTORY)
addAll(Q_GENERAL)


----------------------------------------------------------------------------
-- SECTION 3:  CORE
----------------------------------------------------------------------------

local bot = getBot()
if bot == nil then print("[host] no bot context.") return end

local save_path = (SAVE_DIR ~= "" and (SAVE_DIR .. "\\" .. SAVE_FILE)) or SAVE_FILE
local gate_path = (SAVE_DIR ~= "" and (SAVE_DIR .. "\\" .. GATE_FILE)) or GATE_FILE
local problems  = {}

local function log(t) print("[host] " .. t) end

local function now() if os and os.time then return os.time() end return 0 end
local function stamp() if os and os.date then return os.date("%Y-%m-%d %H:%M:%S") end return "?" end

-- Say one random line from a list. Extra args are formatted into it.
local function sayRandom(list, label, avoid, ...)
  if list == nil or #list == 0 then return nil end
  local index = math.random(1, #list)
  if avoid ~= nil and #list > 1 then
    while index == avoid do index = math.random(1, #list) end
  end
  local text = list[index]
  if select("#", ...) > 0 then text = string.format(text, ...) end
  bot:say(SHOW_MSG_INDEX and (text .. "  `7(" .. index .. ")") or text)
  log(string.format("%s %d: %s", label, index, text))
  return index
end

-- Growtopia hangs titles on the front of the display name - "Dr. Knatic",
-- "Sir Dog".  A GrowID never contains a space or a dot, so the id is the last
-- whitespace-separated chunk and everything before it is decoration.  This
-- covers every title without me having to keep a list of them.
local function cleanName(name)
  local n = removeColor(name or "")
  n = n:gsub("^%s+", "")
  n = n:gsub("%s+$", "")
  local last = n:match("([^%s]+)%s*$")
  if last ~= nil and last ~= "" then n = last end
  return (n:gsub("[^%w]", ""))
end

-- " padded lower case words " so " 56 " can't match inside "1567".
local function normalize(text)
  local t = removeColor(text or "")
  t = t:lower()
  t = t:gsub("[^%w%s]", " ")
  t = t:gsub("%s+", " ")
  t = t:gsub("^ ", "")
  t = t:gsub(" $", "")
  return " " .. t .. " "
end

local function formatDuration(seconds)
  seconds = math.floor(seconds)
  local hours = math.floor(seconds / 3600)
  local mins  = math.floor((seconds % 3600) / 60)
  if hours > 0 then return string.format("%dh %dm", hours, mins) end
  if mins > 0 then return string.format("%dm", mins) end
  return "a moment"
end

-- Tints keywords inside a question so it reads better in world chat.
local function colourise(text)
  return (text:gsub("(%a+)", function(word)
    local colour = COLOUR_WORDS[word:lower()]
    if colour then return colour .. word .. "`0" end
    return word
  end))
end

local function hasBit(value, bit)
  if value == nil then return false end
  return math.floor(value / bit) % 2 == 1
end

----------------------------------------------------------------------------
-- SECTION 4:  TILES, MOVEMENT, GATES
----------------------------------------------------------------------------

local function isClosed(x, y)
  local world = bot:getWorld()
  if world == nil then return nil end
  local t = world:getTile(x, y)
  if t == nil then return nil end
  return not hasBit(t.flags, GATE_OPEN_FLAG)
end

local function flagsOf(x, y)
  local world = bot:getWorld()
  if world == nil then return "?" end
  local t = world:getTile(x, y)
  if t == nil then return "?" end
  return tostring(t.flags)
end

local function goTo(x, y)
  if not bot:isInTile(x, y) then
    for attempt = 1, PATHFIND_TRIES do
      if bot:isInTile(x, y) then break end
      local path = bot:getPath(x, y)
      if path ~= nil and #path > 0 then
        bot:findPath(x, y)
        sleep(400)
        if bot:isInTile(x, y) then break end
      else
        log(string.format("no path to %d,%d (try %d)", x, y, attempt))
      end
      sleep(PATH_RETRY_MS)
    end
  end
  if not bot:isInTile(x, y) then
    log(string.format("FAILED to reach %d,%d", x, y))
    return false
  end
  sleep(POSITION_SETTLE_MS)
  return true
end

local function setGate(x, y, want_closed)
  local label = want_closed and "closed" or "open"
  local state = isClosed(x, y)
  if state == nil then
    log(string.format("%d,%d unreadable", x, y))
    problems[#problems + 1] = string.format("%d,%d unreadable", x, y)
    return "failed"
  end
  if state == want_closed then return "already" end

  for attempt = 1, PUNCH_TRIES do
    bot:hit(x, y)
    sleep(VERIFY_DELAY_MS)
    if isClosed(x, y) == want_closed then
      log(string.format("%d,%d -> %s", x, y, label))
      return "changed"
    end
    log(string.format("%d,%d did not move (try %d, flags=%s)", x, y, attempt, flagsOf(x, y)))
  end
  log(string.format("%d,%d FAILED to go %s (flags=%s)", x, y, label, flagsOf(x, y)))
  problems[#problems + 1] = string.format("%d,%d stuck", x, y)
  return "failed"
end

local function prizeOnGround()
  local world = bot:getWorld()
  if world == nil then return 0 end
  local total = 0
  for _, obj in ipairs(world:getObjects()) do
    if obj.id == PRIZE_ITEM then total = total + (obj.count or 0) end
  end
  return total
end

----------------------------------------------------------------------------
-- SECTION 5:  WIN LEDGER  (saved to file)
----------------------------------------------------------------------------

local wins = {}
local save_dirty, save_last, save_broken = false, 0, false

local function winRecord(name)
  local key = name:lower()
  local r = wins[key]
  if r == nil then
    r = { count = 0, first_win = 0, locked_until = 0, cooldown_until = 0,
          spleef_until = 0, spleef_round = 0,
          s_count = 0, s_first = 0, s_locked = 0, last_told = 0 }
    wins[key] = r
  end
  if r.locked_until > 0 and now() >= r.locked_until then
    r.count, r.locked_until, r.first_win = 0, 0, 0
    save_dirty = true
  elseif r.count > 0 and r.first_win > 0 and (now() - r.first_win) >= WIN_WINDOW_S then
    r.count, r.first_win = 0, 0
    save_dirty = true
  end
  return r
end

local function isLockedOut(name)
  if MAX_WINS_PER_PLAYER <= 0 then return false, 0 end
  local r = winRecord(name)
  if r.locked_until > 0 and now() < r.locked_until then
    return true, r.locked_until - now()
  end
  return false, 0
end

-- How many spleef rounds have actually started since the script launched.
local spleef_round_no = 0

-- Roll the 24 h spleef window over if it has expired.
local function spleefRecord(name)
  local r = winRecord(name)                 -- also handles the quiz window
  if r.s_locked > 0 and now() >= r.s_locked then
    r.s_count, r.s_locked, r.s_first = 0, 0, 0
    save_dirty = true
  elseif r.s_count > 0 and r.s_first > 0 and (now() - r.s_first) >= WIN_WINDOW_S then
    r.s_count, r.s_first = 0, 0
    save_dirty = true
  end
  return r
end

-- Why this player may not take a spleef prize, as text, or nil if they may.
-- Two brakes: SPLEEF_SITOUT rounds after a win, and MAX_SPLEEF_WINS per 24 h.
-- Rounds are the accurate measure of the sit-out but reset when the script
-- restarts, so a wall-clock estimate is stored alongside and either can bite.
local function spleefBlock(name)
  local r = wins[name:lower()]
  if r == nil then return nil end

  if SPLEEF_SITOUT > 0 then
    local by_round = (r.spleef_round or 0) - spleef_round_no
    if by_round > 0 then
      return string.format("sitting out %d more round(s)", by_round)
    end
    if (r.spleef_until or 0) > now() then
      local left = math.ceil(((r.spleef_until or 0) - now()) / SPLEEF_EVERY_S)
      if left < 1 then left = 1 end
      return string.format("sitting out %d more round(s)", left)
    end
  end

  if MAX_SPLEEF_WINS > 0 and (r.s_locked or 0) > now() then
    return string.format("capped at %d/%d spleef wins, ~%s left",
      MAX_SPLEEF_WINS, MAX_SPLEEF_WINS, formatDuration(r.s_locked - now()))
  end
  return nil
end

local function onCooldown(name)
  if WIN_COOLDOWN_S <= 0 then return false end
  local r = wins[name:lower()]
  return r ~= nil and r.cooldown_until > now()
end

local function loadWins()
  if not SAVE_ENABLED then return end
  local data = read(save_path)
  if (data == nil or data == "") and save_path ~= SAVE_FILE then
    data = read(SAVE_FILE)
    if data ~= nil and data ~= "" then save_path = SAVE_FILE end
  end
  if data == nil or data == "" then
    log("no win file yet - one will be created at " .. save_path)
    return
  end
  local loaded = 0
  for line in data:gmatch("[^\r\n]+") do
    if line:sub(1, 1) ~= "#" then
      local n, c, f, l, cd, sp, sc, sf, sl = line:match(
        "^([^|]+)|(%d+)|(%d+)|(%d+)|(%d+)|?(%d*)|?(%d*)|?(%d*)|?(%d*)%s*$")
      if n then
        wins[n:lower()] = { count = tonumber(c), first_win = tonumber(f),
          locked_until = tonumber(l), cooldown_until = tonumber(cd),
          spleef_until = tonumber(sp) or 0, spleef_round = 0,
          s_count = tonumber(sc) or 0, s_first = tonumber(sf) or 0,
          s_locked = tonumber(sl) or 0, last_told = 0 }
        loaded = loaded + 1
      end
    end
  end
  log("loaded " .. loaded .. " win record(s)")
end

local function saveWins(force)
  if not SAVE_ENABLED or save_broken then return end
  if not force and not save_dirty then return end
  if not force and (now() - save_last) < SAVE_EVERY_S then return end

  local out = { "# wins - growid|quiz_wins|first_win|locked_until|cooldown_until"
                .. "|spleef_until|spleef_wins|spleef_first|spleef_locked" }
  local kept = 0
  for key, r in pairs(wins) do
    local live = (r.count > 0 and r.first_win > 0 and (now() - r.first_win) < WIN_WINDOW_S)
    local s_live = ((r.s_count or 0) > 0 and (r.s_first or 0) > 0
                    and (now() - r.s_first) < WIN_WINDOW_S)
    if live or s_live or r.locked_until > now() or r.cooldown_until > now()
       or (r.spleef_until or 0) > now() or (r.s_locked or 0) > now() then
      out[#out + 1] = string.format("%s|%d|%d|%d|%d|%d|%d|%d|%d", key,
        r.count, r.first_win, r.locked_until, r.cooldown_until,
        r.spleef_until or 0, r.s_count or 0, r.s_first or 0, r.s_locked or 0)
      kept = kept + 1
    else
      wins[key] = nil
    end
  end
  local ok = write(save_path, table.concat(out, "\n") .. "\n")
  if ok == false and save_path ~= SAVE_FILE then
    save_path = SAVE_FILE
    ok = write(save_path, table.concat(out, "\n") .. "\n")
  end
  if ok == false then save_broken = true; log("SAVE FAILED - memory only"); return end
  save_dirty, save_last = false, now()
  log("saved " .. kept .. " win record(s)")
end

----------------------------------------------------------------------------
-- SECTION 6:  WATCHING THE ARENA BOX
----------------------------------------------------------------------------

local function toTile(value, limit)
  if value == nil then return nil end
  if limit ~= nil and value > limit then return math.floor(value / 32) end
  return math.floor(value)
end

-- Everyone standing inside a tile rectangle, the bot itself excluded.
local function playersInRegion(x1, y1, x2, y2, label)
  local world = bot:getWorld()
  if world == nil then return {} end
  local me = world:getLocal()
  local my_netid = me and me.netid or -1
  local inside = {}
  for _, p in ipairs(world:getPlayers()) do
    if p.netid ~= my_netid and not p.isLocalPlayer then
      local px, py = toTile(p.posx, world.x), toTile(p.posy, world.y)
      local in_box = px ~= nil and py ~= nil
        and px >= x1 and px <= x2 and py >= y1 and py <= y2
      if DEBUG_BOX then
        log(string.format("  %s: %s raw %s,%s -> tile %s,%s  %s", label or "scan",
          tostring(p.name), tostring(p.posx), tostring(p.posy),
          tostring(px), tostring(py), in_box and "IN" or "out"))
      end
      if in_box then inside[#inside + 1] = p.name end
    end
  end
  return inside
end

local function playersInBox()
  return playersInRegion(BOX_X1, BOX_Y1, BOX_X2, BOX_Y2, "scan")
end

local spleef_running   = false
local match_started_at = 0
local spleef_winner    = nil
local abandoned        = false
local last_count_at, same_player, single_streak, empty_streak = 0, nil, 0, 0
local force_start      = false

-- Who was in the box last poll, and who has dropped out since, oldest first.
-- The tail of fall_order is the runner-up if the winner has to sit out.
local roster, fall_order = {}, {}
local abandon_reason = nil

local function resetWatch()
  spleef_winner, abandoned = nil, false
  match_started_at, last_count_at, same_player, single_streak, empty_streak = 0, 0, nil, 0, 0
  roster, fall_order = {}, {}
  abandon_reason = nil
end

-- Compare this poll's roster with the last one and log anyone who vanished.
local function noteFallers(inside)
  local present = {}
  for _, n in ipairs(inside) do present[n] = true end
  for _, n in ipairs(roster) do
    if not present[n] then fall_order[#fall_order + 1] = n end
  end
  roster = inside
end

local function pollBox()
  if match_started_at == 0 or spleef_winner ~= nil or abandoned then return end
  if (now() - match_started_at) < WIN_CHECK_DELAY_S then return end
  if (now() - last_count_at) < WIN_CHECK_EVERY_S then return end
  last_count_at = now()

  local inside = playersInBox()
  noteFallers(inside)
  if #inside == 1 then
    empty_streak = 0
    if same_player == inside[1] then single_streak = single_streak + 1
    else same_player, single_streak = inside[1], 1 end
    log(string.format("box: 1 player (%s) - confirm %d/%d", same_player,
      single_streak, WIN_CONFIRM_CHECKS))
    if single_streak >= WIN_CONFIRM_CHECKS then
      spleef_winner = same_player
      log("SPLEEF WINNER CONFIRMED: " .. spleef_winner)
    end
  elseif #inside == 0 then
    same_player, single_streak = nil, 0
    empty_streak = empty_streak + 1
    log(string.format("box: 0 players - empty %d/%d", empty_streak,
      EMPTY_ABORT_CHECKS))
    if empty_streak >= EMPTY_ABORT_CHECKS then
      abandoned = true
      abandon_reason = string.format("arena empty for %ds",
        EMPTY_ABORT_CHECKS * WIN_CHECK_EVERY_S)
      log("ABANDONING: " .. abandon_reason)
    end
  else
    same_player, single_streak, empty_streak = nil, 0, 0
    log("box: " .. #inside .. " players")
  end
end

local spleef_deadline = 0
local function matchOver()
  if spleef_winner ~= nil or abandoned then return true end
  if spleef_deadline > 0 and now() >= spleef_deadline then
    abandoned = true
    abandon_reason = string.format("ran past the %ds limit with no winner",
      SPLEEF_MAX_S)
    log("ABANDONING: " .. abandon_reason)
    return true
  end
  return false
end

----------------------------------------------------------------------------
-- SECTION 7:  THE QUIZ
----------------------------------------------------------------------------

local deck, deck_pos = {}, 0

local function shuffleDeck()
  local previous = (deck_pos > 0) and deck[#deck] or nil
  deck = {}
  for i = 1, #QUESTIONS do deck[i] = i end
  for i = #deck, 2, -1 do
    local j = math.random(1, i)
    deck[i], deck[j] = deck[j], deck[i]
  end
  if previous ~= nil and #deck > 1 and deck[1] == previous then
    deck[1], deck[2] = deck[2], deck[1]
  end
  deck_pos = 0
end

local function nextQuestion()
  if deck_pos >= #deck then shuffleDeck() end
  deck_pos = deck_pos + 1
  return QUESTIONS[deck[deck_pos]]
end

-- Open questions keep their answers grouped by meaning; the bot secretly
-- picks one group, and any spelling inside it wins.
local function chooseAnswers(entry)
  if not entry.pick then return entry.a, false end
  return entry.a[math.random(1, #entry.a)], true
end

local quiz_allowed   = true     -- false during the spleef join window
local quiz_active    = false
local quiz_answers   = {}
local quiz_deadline  = 0
local quiz_next_at   = 0
local quiz_winner    = nil
local quiz_answer_text = ""     -- what to reveal if nobody gets it
local skip_question  = false

local function endQuestion()
  quiz_active, quiz_answers, quiz_winner, skip_question = false, {}, nil, false
  quiz_next_at = now() + SAFETY_GAP_S
end

local function askQuestion()
  local entry = nextQuestion()
  local answers, is_open = chooseAnswers(entry)
  quiz_answers = {}
  for _, a in ipairs(answers) do quiz_answers[#quiz_answers + 1] = normalize(a) end
  quiz_winner, skip_question = nil, false
  quiz_answer_text = answers[1]          -- the plainest spelling, for the reveal
  quiz_active = true
  quiz_deadline = now() + QUESTION_WINDOW_S
  bot:say(string.format(is_open and MSG_ASK_PICK or MSG_ASK, colourise(entry.q)))
  log("asked: " .. entry.q .. "   answer: " .. table.concat(answers, " / "))
end

-- True while a Diamond Lock is being handed over.  The floor sweep checks
-- this, so a spleef winner standing on 53,13 can never be kicked mid-payout.
local paying_prize  = false
local claimed_prize = false      -- did the last payWinner actually land?

-- Kick whoever is still loitering in the strip under the arena.
local function sweepStrip(spare)
  if not SWEEP_ENABLED then return end
  if paying_prize then
    log("sweep skipped - a prize is being handed over")
    return
  end
  local caught = playersInRegion(SWEEP_X1, SWEEP_Y, SWEEP_X2, SWEEP_Y, "sweep")
  for _, who in ipairs(caught) do
    local clean = cleanName(who)
    if spare ~= nil and clean:lower() == spare:lower() then
      log("sweep spared " .. clean)
    else
      log("sweep kicked " .. clean)
      bot:say("/kick " .. clean)
      sleep(SWEEP_KICK_GAP_MS)
    end
  end
  if #caught == 0 then log("sweep: strip already empty") end
end

-- In-round quiz prize: a way back in, not a Diamond Lock.  The winner gets a
-- head start, then anything still standing in the strip is kicked.
local function grantReentry(name)
  sayRandom(REENTRY_MESSAGES, "reentry", nil, name, REENTRY_SECONDS)
  local left = REENTRY_SECONDS
  while left > 0 do                -- listenEvents keeps the chat pump alive
    listenEvents(1)
    left = left - 1
  end
  sweepStrip(SWEEP_SPARE_WINNER and name or nil)
end

-- Pull the winner in, pay them, take it back if unclaimed, kick.
-- is_spleef picks which of the two 24 h counters this win is charged to.
local function payWinner(name, messages, at_x, at_y, amount, is_spleef)
  amount = amount or QUIZ_PRIZE_COUNT
  paying_prize = true
  local r   = is_spleef and spleefRecord(name) or winRecord(name)
  local cap = is_spleef and MAX_SPLEEF_WINS or MAX_WINS_PER_PLAYER

  if is_spleef then
    r.s_count = r.s_count + 1
    if r.s_first == 0 then r.s_first = now() end
  else
    r.count = r.count + 1
    if r.first_win == 0 then r.first_win = now() end
  end
  local tally = is_spleef and r.s_count or r.count

  if not goTo(at_x, at_y) then
    log("could not reach the drop tile - paying from here")
  end

  bot:say("/pull " .. name)
  sleep(PULL_WAIT_MS)

  local before = prizeOnGround()
  bot:drop(PRIZE_ITEM, amount)

  if messages == QUIZ_WIN_MESSAGES then
    sayRandom(messages, "win", nil, name, tally, cap)
  else
    sayRandom(messages, "win", nil, name)
  end

  sleep(PICKUP_WAIT_MS)

  local claimed = prizeOnGround() < (before + amount)
  if not claimed then
    log("prize not picked up - taking it back")
    bot:collect(6, 200)
    sleep(1500)
    -- They never got it, so don't charge the win.
    if is_spleef then r.s_count = r.s_count - 1 else r.count = r.count - 1 end
    tally = is_spleef and r.s_count or r.count
  end

  -- The 3-minute sit-out is the quiz's brake; spleef has its own, set by the
  -- caller once the payout succeeds.
  if not is_spleef then r.cooldown_until = now() + WIN_COOLDOWN_S end

  if claimed and cap > 0 and tally >= cap then
    if is_spleef then
      r.s_locked = now() + WIN_LOCKOUT_S
    else
      r.locked_until = now() + WIN_LOCKOUT_S
    end
    sleep(SAY_GAP_MS)
    sayRandom(QUIZ_MAXED_MESSAGES, "maxed", nil, name, tally, cap,
      formatDuration(WIN_LOCKOUT_S))
  end
  claimed_prize = claimed
  save_dirty = true
  saveWins(false)

  if KICK_WINNER then
    sleep(1500)
    bot:say("/kick " .. name)
    sleep(500)
  end
  paying_prize = false
end

-- Runs inside every wait. Asks, times out, skips, and pays quiz winners.
local function quizTick()
  -- A spleef winner outranks the quiz, but only while a round is live - a
  -- stale winner from the last round must not block the quiz for ever.
  if spleef_running and spleef_winner ~= nil then
    if quiz_active then
      log("spleef winner found - dropping the current question")
      endQuestion()
    end
    return
  end

  if quiz_active then
    if quiz_winner ~= nil then
      local name = quiz_winner
      quiz_active = false
      if spleef_running and not SPLEEF_QUIZ_PRIZE then
        grantReentry(name)         -- no Diamond Lock mid-round, just a way back
      else
        local dx = spleef_running and PRIZE_DROP_X or QUIZ_HOME_X
        local dy = spleef_running and PRIZE_DROP_Y or QUIZ_HOME_Y
        payWinner(name, QUIZ_WIN_MESSAGES, dx, dy, QUIZ_PRIZE_COUNT)
      end
      endQuestion()
    elseif skip_question then
      sayRandom(QUIZ_SKIP_MESSAGES, "skip")
      endQuestion()
    elseif now() >= quiz_deadline then
      sayRandom(QUIZ_TIMEOUT_MESSAGES, "timeout", nil, quiz_answer_text)
      endQuestion()
    end
    return
  end

  if quiz_allowed and now() >= quiz_next_at then askQuestion() end
end

----------------------------------------------------------------------------
-- SECTION 8:  CHAT
----------------------------------------------------------------------------

local last_cmd_at = 0          -- os.time() of the last relayed command

local function isBlocked(cmd)
  for _, bad in ipairs(CMD_BLOCKLIST) do
    if bad:lower() == cmd then return true end
  end
  return false
end

-- Pull "!kick Dog" out of a raw chat line -> "kick", "Dog".
-- The ! may sit anywhere in the line, so "ok !kick Dog" works too.
local function parseCommand(raw)
  if raw == nil then return nil end
  local at = raw:find(CMD_PREFIX, 1, true)
  if at == nil then return nil end
  local tail = raw:sub(at + #CMD_PREFIX)
  local cmd, rest = tail:match("^(%a[%w_]*)%s*(.-)%s*$")
  if cmd == nil then return nil end
  return cmd:lower(), rest or ""
end

local function isWhitelisted(name)
  local lower = name:lower()
  for _, allowed in ipairs(START_WHITELIST) do
    if cleanName(allowed):lower() == lower then return true end
  end
  return false
end

local function handleChat(netid, text)
  if text == nil or text == "" then return end
  local world = bot:getWorld()
  if world == nil then return end
  local speaker = world:getPlayer(netid)
  if speaker == nil then return end

  local me = world:getLocal()
  if me ~= nil and netid == me.netid then return end

  local name = cleanName(speaker.name)
  if name == "" then return end
  local said = normalize(text)
  if DEBUG_CHAT then
    log(string.format("chat from [%s]%s: %s", name,
      isWhitelisted(name) and " (whitelisted)" or "", removeColor(text)))
  end

  if isWhitelisted(name) then
    -- Orders are read off the RAW line, because normalize() throws away "!".
    local cmd, rest = parseCommand(removeColor(text))
    if cmd ~= nil then
      if cmd == START_WORD then
        force_start = true
        log("!start called by " .. name)
      elseif cmd == SKIP_WORD then
        skip_question = true
        log("!skip called by " .. name)
      elseif cmd == RESET_WORD then
        local target = cleanName(rest:match("^(%S+)") or "")
        if target == "" then
          log("!reset from " .. name .. " had no name after it")
        else
          wins[target:lower()] = nil      -- wipes wins, lockout, cooldown, sit-out
          save_dirty = true
          saveWins(true)
          log(name .. " reset " .. target)
          bot:say(string.format(MSG_RESET, target))
        end
      elseif isBlocked(cmd) then
        log("!" .. cmd .. " from " .. name .. " is on the blocklist - ignored")
      else
        local line = "/" .. cmd
        if rest ~= "" then line = line .. " " .. rest end
        -- A lone command goes out instantly; two in the same second get a
        -- small gap so a burst of them can't trip the spam filter.
        if last_cmd_at > 0 and (now() - last_cmd_at) < 1 then sleep(CMD_GAP_MS) end
        last_cmd_at = now()
        log(name .. " ran " .. line)
        bot:say(line)
      end
      return
    end
  end

  if not quiz_active or quiz_winner ~= nil then return end
  -- The 5/5 cap and the 3-round cooldown only guard Diamond Locks.  An
  -- in-round win buys re-entry, which costs nothing, so anyone may take it.
  local prize_round = SPLEEF_QUIZ_PRIZE or not spleef_running
  for _, answer in ipairs(quiz_answers) do
    if said:find(answer, 1, true) then
      if prize_round and onCooldown(name) then return end
      local locked, remaining = false, 0
      if prize_round then locked, remaining = isLockedOut(name) end
      if locked then
        local r = winRecord(name)
        if (now() - (r.last_told or 0)) >= 300 then
          r.last_told = now()
          sayRandom(QUIZ_MAXED_MESSAGES, "blocked", nil, name,
            MAX_WINS_PER_PLAYER, MAX_WINS_PER_PLAYER, formatDuration(remaining))
        end
        return
      end
      quiz_winner = name
      return
    end
  end
end

local function onVariantList(values, event_netid)
  if values:get(0):getString() == "OnTalkBubble" then
    local speaker = values:get(1):getInt()
    if speaker == nil or speaker == 0 then speaker = event_netid end
    handleChat(speaker, values:get(2):getString())
  end
end

-- The wait primitive: listenEvents is both the sleep and the chat pump.
local function pump(seconds)
  local left = seconds
  while left > 0 do
    listenEvents(1)
    left = left - 1
    pollBox()
    quizTick()
  end
end

----------------------------------------------------------------------------
-- SECTION 9:  THE ARENA
----------------------------------------------------------------------------

local stand_for = {}
for _, g in ipairs(GATE_GROUPS) do
  for _, gx in ipairs(g.gates) do stand_for[gx] = g.stand end
end

local function buildPairs(left, right)
  local list = {}
  while left < right do
    list[#list + 1] = { left, right }
    left, right = left + 1, right - 1
  end
  if left == right then list[#list + 1] = { left } end
  return list
end

local function closedGates()
  local list = {}
  for x = 42, 58 do
    if isClosed(x, FLOOR_Y) == true then list[#list + 1] = x end
  end
  return list
end

local beat_due = 0
local function armBeat(interval) beat_due = now() + interval end
local function holdForBeat()
  while now() < beat_due do
    listenEvents(1)
    pollBox()
    quizTick()
  end
end

local function setGateFromStand(x, want_closed, on_beat)
  local stand = stand_for[x]
  if stand == nil then log("no stand position covers gate " .. x) return false end
  if not goTo(stand[1], stand[2]) then return false end
  if on_beat then holdForBeat() end
  return setGate(x, FLOOR_Y, want_closed) ~= "failed"
end

local function resetArena()
  log("resetting the arena")
  for index, group in ipairs(GATE_GROUPS) do
    if not goTo(group.stand[1], group.stand[2]) then
      log("could not reach stand position " .. index)
      return false
    end
    for _, gx in ipairs(group.gates) do
      setGate(gx, FLOOR_Y, true)
      sleep(PUNCH_GAP_MS)
    end
  end
  for _, e in ipairs(ENTRANCES) do
    if goTo(e.stand[1], e.stand[2]) then
      sleep(ENTRANCE_DELAY_MS)
      setGate(e.gate[1], e.gate[2], false)     -- open, so players can get in
      sleep(ENTRANCE_DELAY_MS)
    end
  end
  return true
end

local function closeEntrances()
  for _, e in ipairs(ENTRANCES) do
    if goTo(e.stand[1], e.stand[2]) then
      sleep(ENTRANCE_DELAY_MS)
      setGate(e.gate[1], e.gate[2], true)
      sleep(ENTRANCE_DELAY_MS)
    end
  end
end

local function collapse()
  -- Both ends must go first, random order, never skipped.
  local first, second = 42, 58
  if math.random(1, 2) == 2 then first, second = 58, 42 end
  for order, gate in ipairs({ first, second }) do
    if matchOver() then return end
    armBeat(COLLAPSE_INTERVAL_S)
    log(string.format("opener %d/2: %d", order, gate))
    if not setGateFromStand(gate, false, true) then return end
  end

  for index, pair in ipairs(buildPairs(43, 57)) do
    if matchOver() then return end
    armBeat(COLLAPSE_INTERVAL_S)
    if #pair == 2 and math.random(1, COLLAPSE_SKIP_CHANCE) == 1 then
      log(string.format("step %d: skipped - neither %d nor %d", index, pair[1], pair[2]))
      holdForBeat()
    else
      local pick = pair[math.random(1, #pair)]
      log(string.format("step %d: %d", index, pick))
      if not setGateFromStand(pick, false, true) then return end
    end
  end
  log("collapse pattern finished")
end

local function openTheRest()
  while true do
    if matchOver() then return end
    local closed = closedGates()
    if #closed <= 1 then
      log("phase two done - " .. #closed .. " left standing")
      return
    end
    armBeat(PHASE2_INTERVAL_S)
    local pick = closed[math.random(1, #closed)]
    log(string.format("phase two: opening %d (%d closed)", pick, #closed))
    if not setGateFromStand(pick, false, true) then return end

    if math.random(1, DOUBLE_OPEN_CHANCE) == 1 then
      local again = closedGates()
      if #again > 1 then
        local second = again[math.random(1, #again)]
        log("phase two: DOUBLE - also opening " .. second)
        setGateFromStand(second, false, false)
      end
    end
  end
end

local function moveLastPlatform()
  while true do
    if matchOver() then return end
    local closed = closedGates()
    if #closed ~= 1 then
      log("endgame: " .. #closed .. " closed, expected 1 - stopping")
      return
    end
    armBeat(ENDGAME_INTERVAL_S)
    local last = closed[1]
    local options = {}
    for x = 42, 58 do if x ~= last then options[#options + 1] = x end end
    local fresh = options[math.random(1, #options)]
    log(string.format("endgame: platform %d -> %d", last, fresh))
    if not setGateFromStand(fresh, true, true) then return end
    if not setGateFromStand(last, false, false) then return end
  end
end

local function writeGateState()
  local out, seen = { "# spleef gates - last round" }, {}
  for _, g in ipairs(GATE_GROUPS) do
    for _, gx in ipairs(g.gates) do
      if not seen[gx] then
        seen[gx] = true
        local st = isClosed(gx, FLOOR_Y)
        out[#out + 1] = string.format("floor|%d|%d|%s", gx, FLOOR_Y,
          st == nil and "unknown" or (st and "closed" or "open"))
      end
    end
  end
  for _, e in ipairs(ENTRANCES) do
    local st = isClosed(e.gate[1], e.gate[2])
    out[#out + 1] = string.format("entrance|%s|%d|%d|%s", e.name, e.gate[1], e.gate[2],
      st == nil and "unknown" or (st and "closed" or "open"))
  end
  for _, p in ipairs(problems) do out[#out + 1] = "problem|" .. p end
  if SAVE_ENABLED then write(gate_path, table.concat(out, "\n") .. "\n") end
end

----------------------------------------------------------------------------
-- SECTION 10:  ROUNDS
----------------------------------------------------------------------------

-- Put everything back exactly as it is one second after the script starts:
-- no round, no winner, no deadline, quiz on, bot standing at the quiz spot.
-- Every exit from runSpleef goes through here, including the early ones.
local function endRound(reason)
  writeGateState()
  resetWatch()                     -- winner, abandoned, streaks, head count
  spleef_running  = false
  spleef_deadline = 0
  if quiz_active then endQuestion() end
  quiz_allowed    = true
  goTo(QUIZ_HOME_X, QUIZ_HOME_Y)
  log("back at the quiz position (" .. (reason or "round over") .. ")")
  abandon_reason = nil
end

local function runSpleef()
  spleef_running = true
  -- Remember whether a whitelisted player called this round, then clear the
  -- flag so a fresh START during the join window can still cut it short.
  local forced = force_start
  force_start = false
  if forced then log("round started by command - no minimum player count") end
  resetWatch()
  spleef_deadline = 0
  problems = {}

  if not resetArena() then endRound("arena reset failed") return end

  -- No quiz during the join window; it starts when the floor starts dropping.
  quiz_allowed = false
  if quiz_active then endQuestion() end

  local first_msg = sayRandom(JOIN_MESSAGES, "join")
  local half, elapsed = math.floor(JOIN_SECONDS / 2), 0
  while elapsed < JOIN_SECONDS and not force_start do
    listenEvents(1)
    elapsed = elapsed + 1
    if JOIN_REMINDER and JOIN_SECONDS >= 12 and elapsed == half then
      sayRandom(JOIN_MESSAGES, "join reminder", first_msg)
    end
  end

  local inside = playersInBox()
  if forced or force_start then
    forced = true
    log(string.format("forced start (%d in the box)", #inside))
  elseif #inside < MIN_PLAYERS then
    log(string.format("only %d of %d players - reopening", #inside, MIN_PLAYERS))
    sayRandom(NEED_PLAYERS_MESSAGES, "need players", nil, #inside)
    endRound(string.format("only %d of %d players", #inside, MIN_PLAYERS))
    return
  else
    log(string.format("%d players - starting", #inside))
  end

  sayRandom(CLOSING_MESSAGES, "closing")
  closeEntrances()

  spleef_round_no  = spleef_round_no + 1     -- only rounds that really start
  log("spleef round #" .. spleef_round_no .. " under way")
  match_started_at = now()
  spleef_deadline  = now() + SPLEEF_MAX_S
  quiz_allowed     = true          -- questions start now the gates are opening
  quiz_next_at     = now() + FIRST_QUESTION_S

  collapse()
  if not matchOver() then openTheRest() end
  if not matchOver() then moveLastPlatform() end

  if spleef_winner ~= nil then
    local paid_to = spleef_winner
    local why = spleefBlock(spleef_winner)
    if why ~= nil then
      -- Walk back up the fall order for the most recent eligible player.
      paid_to = nil
      for i = #fall_order, 1, -1 do
        local candidate = fall_order[i]
        if candidate ~= spleef_winner and spleefBlock(candidate) == nil then
          paid_to = candidate
          break
        end
      end
      if paid_to ~= nil then
        log(string.format("%s is %s - paying %s instead", spleef_winner, why, paid_to))
        bot:say(string.format(MSG_SITOUT_PASS, spleef_winner, why, paid_to))
      else
        log(spleef_winner .. " is " .. why .. " and there is no eligible runner-up")
        bot:say(string.format(MSG_SITOUT_NONE, spleef_winner, why))
      end
      sleep(SAY_GAP_MS)
    end

    if paid_to ~= nil then
      claimed_prize = false
      payWinner(paid_to, SPLEEF_WIN_MESSAGES, PRIZE_DROP_X, PRIZE_DROP_Y,
        SPLEEF_PRIZE_COUNT, true)
      -- Only a prize that was actually picked up starts a sit-out.
      if claimed_prize then
        local r = spleefRecord(paid_to)
        r.spleef_round = spleef_round_no + SPLEEF_SITOUT
        r.spleef_until = now() + (SPLEEF_SITOUT * SPLEEF_EVERY_S)
        save_dirty = true
        saveWins(true)
        log(string.format("spleef win logged: %s  %d/%d today, out until round %d",
          paid_to, r.s_count, MAX_SPLEEF_WINS, r.spleef_round))
      else
        log(paid_to .. " never picked the prize up - no win logged")
      end
    end
  elseif abandoned then
    log("round abandoned: " .. (abandon_reason or "unknown"))
    sayRandom(ABANDON_MESSAGES, "abandon")
  end

  endRound(spleef_winner ~= nil and "winner paid" or (abandon_reason or "no winner"))
end

----------------------------------------------------------------------------
-- SECTION 11:  MAIN
----------------------------------------------------------------------------

function on_stop(err)
  removeEvents()
  saveWins(true)
  if err ~= nil and err ~= "" then print("[host] error: " .. err) end
end

if os and os.time then math.randomseed(now()) end
if not bot:isInWorld() then log("not in a world.") return end

loadWins()
addEvent(Event.variantlist, onVariantList)
log("started in " .. bot:getWorld().name .. " | quiz every " .. QUESTION_EVERY_S
    .. "s | spleef every " .. SPLEEF_EVERY_S .. "s")

goTo(QUIZ_HOME_X, QUIZ_HOME_Y)
local next_spleef_at = now() + SPLEEF_EVERY_S
quiz_next_at = now()

while true do
  if force_start or now() >= next_spleef_at then
    runSpleef()
    next_spleef_at = now() + SPLEEF_EVERY_S
    quiz_next_at   = now() + SAFETY_GAP_S
    pump(ROUND_GAP_S)
  else
    quiz_allowed = true
    pump(1)                       -- hosting the quiz; asks on its own schedule
  end
  saveWins(false)
end
