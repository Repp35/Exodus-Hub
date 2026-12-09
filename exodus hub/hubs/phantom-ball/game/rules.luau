-- [[ shared Phantom Ball protocol and defense constants ]]
--!optimize 2

local Rules = {}
function Rules.setup() return true end
function Rules.getWindow(speed, low, high, slow, fast)
  if type(speed) ~= "number" or speed ~= speed or high <= low then
    return nil
  end
  return slow + (fast - slow) * math.clamp((speed - low) / (high - low), 0, 1)
end
Rules.constants = {
  ball = {
    MIN_SPEED = 16,
    MAX_SPEED = 600,
    MAX_VALID_SPEED = 1000,
    PACKET_AGE = 0.5,
    PROJECTION_AGE = 0.25,
    FUTURE_TOLERANCE = 0.02,
    SEARCH_INTERVAL = 0.5,
    SYNC_CONNECTED_INTERVAL = 3,
    SYNC_RETRY_INTERVAL = 1,
    SAMPLE_INTERVAL = 1 / 240,
    SAMPLE_MAX_GAP = 0.5,
    SNAPSHOT_CACHE_INTERVAL = 1 / 240,
  },
  defense = {
    RANGE_BASE = 8.5,
    RANGE_MAX = 16,
    RANGE_STEP = 0.1125,
    KILL_RADIUS = 4,
    WINDOW_SLOW = 0.85,
    WINDOW_FAST = 0.2,
  },
  parry = {
    WINDOW_SLOW = 0.5,
    WINDOW_FAST = 0.3,
    DEFAULT_FACTOR = 0.4,
    SPEED_DIVISOR = 9.5,
    MAX_FACTOR = 0.85,
    MIN_INTERVAL = 0.008,
    TRAINING_INTERVAL = 0.03,
    CPS_LIMIT = 50,
  },
  training = { PACKET_AGE = 0.6, MISS_COOLDOWN = 1.45, CPS_LIMIT = 16 },
  ids = {
    DEFLECT = 1,
    DASH = 2,
    FIERCE = 19,
    DARK = 20,
    WIND_DASH = 22,
    HAUNTER_REMOTE = 9.150098456648103e76,
    DARK_EVENT = 2.4141700243704228e76,
    MANIFEST_REMOTE = 9.318024238496386e76,
    CRATE_CHECK = 4.702176977990345e76,
    CRATE_OWNED = 1.796923298985336e75,
    CRATE_NEW = 1.0038569313364564e77,
    COOLDOWN_REMOTE = 5.520474058077904e76,
    CLASH_HIT_REMOTE = 1.1338355046430509e76,
    PARRIED_REMOTE = 9.611859444202098e76,
    COOLDOWN_EVENT = 5.93848805167512e76,
    COOLDOWN_STOP = 6.60750295352893e76,
  },
  match = {
    ACTIVE = 6,
    ZERO_ABILITIES = 3,
    statuses = {
      [-1] = "None",
      [0] = "WaitingForPlayers",
      [1] = "Intermission",
      [2] = "VoteGamemode",
      [3] = "VoteMap",
      [4] = "VoteLives",
      [5] = "Starting",
      [6] = "InGame",
    },
    modes = {
      [0] = "Phantom Ball",
      [1] = "2 Teams",
      [2] = "4 Teams",
      [3] = "Zero Abilities",
      [5] = "Ball Bounce",
      [6] = "No Movement",
      [7] = "3 Lives",
      [8] = "Low Gravity",
    },
  },
}
Rules.__contract = { provides = { "setup", "getWindow" }, data = { "constants" }, requires = {}, access = { default = "internal.read" } }

return Rules
