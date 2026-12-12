-- [[ ball snapshot sampling ]]
--!optimize 2

-- code
local Snapshots = {}
local physics
function Snapshots.setup(deps)
  physics = deps.Physics
  return true
end
function Snapshots.create(deps)
  local builder = { cachedAt = -math.huge }
  local sampledBall, sampledPosition, sampledAt, measuredVelocity, movedAt
  local finite = deps.utils.isFiniteNumber
  local CONFIG = deps.config
  local function publish(result, time)
    if result.motion then
      table.freeze(result.motion)
    end
    builder.cached, builder.cachedAt, builder.missing = table.freeze(result), time, false
    return builder.cached
  end
  function builder.get(time)
    local utils, world, players = deps.utils, deps.world, deps.players
    time = finite(time) and time or utils.now()
    -- Reuse a failed sample only within the current synchronous evaluation.
    -- New ball/packet events invalidate it; no stale nil across evaluations.
    if deps.inEvaluation() and builder.missing then
      return nil
    end
    if
      builder.cached
      and builder.cached.ball
      and builder.cached.ball.Parent
      and time >= builder.cachedAt
      and (deps.inEvaluation() or time - builder.cachedAt < CONFIG.SNAPSHOT_CACHE_INTERVAL)
    then
      return builder.cached
    end
    if deps.inTrainingArea() then
      local sample = deps.getTrainingState()
      local model = deps.getTrainingBall(sample)
      if not sample or time < sample.receivedAt or time - sample.receivedAt > 0.6 or not model or not model:IsA("BasePart") or not model.Parent then
        builder.missing = deps.inEvaluation()
        return nil
      end
      local age = math.clamp(world:GetServerTimeNow() - sample.serverTime, 0, 0.25)
      local target = finite(sample.goal) and sample.goal > 0 and sample.goal or -1
      local result = {
        schema = 3,
        motion = {
          training = true,
          position = sample.position,
          velocity = sample.velocity,
          speed = sample.speed,
          serverTime = sample.serverTime,
          seq = sample.sequence,
        },
        trainingArea = sample.area,
        mode = "training",
        ball = model,
        position = sample.position + sample.velocity * age,
        velocity = sample.velocity,
        speed = sample.velocity.Magnitude,
        syncSpeed = sample.speed,
        targetId = target,
        targeted = players.LocalPlayer ~= nil and target == players.LocalPlayer.UserId,
        targetUncertain = false,
        teleported = false,
        locked = false,
        grace = false,
        syncAt = sample.receivedAt,
        serverTime = sample.serverTime,
        syncSequence = sample.sequence,
        trainingRound = sample.round,
        trainingParryAt = deps.getTrainingParryAt(),
        targetSignals = deps.getTrainingSignals(model, sample.goal, players.LocalPlayer.UserId, sample.serverTime, sample.receivedAt, world:GetServerTimeNow()),
      }

      return publish(result, time)
    end
    local currentBall = deps.getBall()
    if not currentBall then
      builder.missing = deps.inEvaluation()
      return nil
    end
    local provider = deps.getReplicator()
    local position, velocity, sync = currentBall.Position, currentBall.AssemblyLinearVelocity, deps.syncData(provider or false)
    local targetReport = deps.resolveTarget(time, provider, sync, currentBall)
    local syncReceivedAt = deps.getReceivedAt()
    local syncFresh = syncReceivedAt > 0 and time >= syncReceivedAt and time - syncReceivedAt <= CONFIG.PACKET_AGE
    if not syncFresh then
      sync = nil
      syncReceivedAt = nil
    end
    local target = targetReport.targetId
    local frozen = deps.getBallFrozen() == true
    if sampledBall ~= currentBall or (sync and sync.Teleported == true) then
      sampledBall, sampledPosition, sampledAt, measuredVelocity, movedAt = currentBall, position, time, Vector3.zero, nil
    elseif sampledPosition and sampledAt and time - sampledAt >= CONFIG.SAMPLE_INTERVAL then
      local elapsed = time - sampledAt
      local displacement = position - sampledPosition
      if displacement.Magnitude > 0.001 then
        local measured, expected = displacement / elapsed, sync and tonumber(sync.Speed)
        if elapsed <= CONFIG.SAMPLE_MAX_GAP and (not expected or expected <= 0 or measured.Magnitude <= expected * 2.5 + 30) then
          measuredVelocity, movedAt = measured, time
        else
          measuredVelocity, movedAt = Vector3.zero, nil
        end
      elseif movedAt and time - movedAt > 0.1 then
        measuredVelocity = Vector3.zero
      end
      sampledPosition, sampledAt = position, time
    end
    if typeof(velocity) ~= "Vector3" or velocity.Magnitude < 0.1 then
      velocity = measuredVelocity or Vector3.zero
    end
    local result = {
      schema = 3,
      motion = sync and {
        position = sync.RealPosition,
        direction = sync.ForcedDirection,
        speed = sync.Speed,
        accel = sync.Accel,
        maxSpeed = sync.MaxSpeed,
        serverTime = sync.ServerTime,
        seq = sync.Sequence,
        targetId = sync.TargetPlayerID,
        curveTime = sync.CurveTime,
        curveTimeMax = sync.CurveTimeMax,
        curveAxis = sync.CurveAxis,
        flightTime = sync.FlightTime,
        bouncesLeft = sync.BouncesLeft,
        grace = sync.Grace,
        oldGrace = sync.OldGrace,
        possessed = (sync.PossessorId or 0) ~= 0,
        noSpeedFeel = sync.NoSpeedFeel,
      } or nil,
      flightTime = sync and sync.FlightTime,
      generatedAt = time,
      valid = true,
      ball = currentBall,
      ballValid = true,
      position = position,
      velocity = velocity,
      speed = velocity.Magnitude,
      syncSpeed = sync and sync.Speed or nil,
      realPosition = sync and sync.RealPosition or nil,
      syncDirection = sync and sync.ForcedDirection or nil,
      syncAcceleration = sync and sync.Accel or nil,
      syncMaxSpeed = sync and sync.MaxSpeed or nil,
      targetId = target,
      targeted = players.LocalPlayer ~= nil and target == players.LocalPlayer.UserId,
      targetSource = targetReport.source or "unavailable",
      targetSignals = targetReport,
      exchangeTargetId = sync and sync.TargetPlayerID or -1,
      targetUncertain = not targetReport.known,
      teleported = sync and sync.Teleported == true or false,
      locked = sync and sync.Locked == true or false,
      ballCanMove = not frozen and not (sync and sync.Locked == true),
      frozen = frozen,
      grace = sync and sync.Grace == true or false,
      oldGrace = sync and sync.OldGrace == true or false,
      syncAt = syncReceivedAt,
      serverTime = sync and sync.ServerTime or nil,
      syncSequence = deps.syncSequence(sync, provider),
      syncVersion = deps.getVersion(),
      highlightTargetId = sync and sync.HighlightTargetPlayerID,
    }

    local _, _, _, targetRoot = deps.getPlayerParts(target)
    if targetRoot and syncFresh and sync and sync.TargetPlayerID == target then
      local projected, projectedVelocity = physics.project(result, targetRoot.Position)
      if typeof(projected) == "Vector3" and typeof(projectedVelocity) == "Vector3" then
        result.visualPosition, result.visualVelocity = result.position, result.velocity
        result.position, result.velocity, result.speed = projected, projectedVelocity, projectedVelocity.Magnitude
        result.predictionSource, result.predicted = "shared_native_simulation", true
      end
    end
    return publish(result, time)
  end
  function builder.invalidate()
    builder.cached, builder.cachedAt, builder.missing = nil, -math.huge, false
  end
  return builder
end
Snapshots.__contract = { requires = { Physics = "ballphysics" }, requiresMethods = { Physics = { "project" } }, provides = { "setup", "create" } }

return Snapshots
