-- Launch control and afterfire settings.
--
-- Launch control lets a driver stage a launch: brake and throttle at the same
-- time from a standstill, so the car sits on its brakes with the engine held at
-- its launch RPM, and takes off with a shove when the brake comes off. The
-- driving part of it lives in EngineThink (sv_engine.lua), which asks this file
-- whether the car wants to stage a launch and what its tune says to do.
--
-- Afterfire is only set up here. The pops themselves are worked out on the
-- clients (cl_init.lua), because that is what decides where they are heard from.

local Clamp = math.Clamp
local Abs = math.abs

-- What the driver has to be doing for a car to start staging a launch. These
-- are deliberately narrow: an ordinary car holding its brakes and blipping the
-- throttle should still get to do a burnout.
local LaunchControlInput = {
    -- How hard the throttle has to be down, and the brake pedal pressed
    throttle = 0.9,
    brake = 0.5,

    -- Anything faster than this and the car is already moving: nothing to stage
    maxSpeed = 50,

    -- A launch has to be held for at least this long before letting go of the
    -- brake counts as one. Without it, tapping the brake pedal while driving
    -- would keep handing out launch shoves.
    minStageTime = 0.4,

    -- How long after a launch has been staged the driver is allowed to take
    -- their foot off the brake. A manual box lets the clutch pedal up first and
    -- the brake pedal a fraction later; both orders should count as one launch.
    letGoWindow = 1
}

--[[
    Launch control tuning storage.

    Same story as the differential tuning in sv_differential.lua: these three
    values only steer the server side engine, so they are kept off the network
    to leave room in the vehicle's 32 Float network variable slots. `GetAfterfireIntensity`
    and `GetLaunchControl` stay network variables, because clients do read them.

    `ENT:SetupLaunchControl` writes them, and base_glide_car/init.lua saves and
    restores them for the duplicator.
]]

--- The tune this vehicle's launch control runs on, created from
--- Glide.LAUNCH_CONTROL_DEFAULTS if nothing has set it yet. Never returns nil.
function ENT:GetLaunchControlTuning()
    local tuning = self.launchControlTuning

    if not tuning then
        tuning = Glide.GetLaunchControlDefaults()
        self.launchControlTuning = tuning
    end

    return tuning
end

function ENT:SetLaunchControlRPM( rpm )
    self:GetLaunchControlTuning().rpm = rpm
end

function ENT:GetLaunchControlRPM()
    return self:GetLaunchControlTuning().rpm
end

function ENT:SetLaunchControlBoost( boost )
    self:GetLaunchControlTuning().boost = boost
end

function ENT:GetLaunchControlBoost()
    return self:GetLaunchControlTuning().boost
end

function ENT:SetLaunchControlDuration( duration )
    self:GetLaunchControlTuning().duration = duration
end

function ENT:GetLaunchControlDuration()
    return self:GetLaunchControlTuning().duration
end

--- Turns launch control on or off for this vehicle, and sets how it behaves.
--- `tuning` may set only some of `rpm`, `boost` and `duration`; whatever it
--- leaves out comes from Glide.LAUNCH_CONTROL_DEFAULTS.
function ENT:SetupLaunchControl( enabled, tuning )
    local defaults = Glide.GetLaunchControlDefaults()

    if tuning then
        defaults.rpm = tonumber( tuning.rpm ) or defaults.rpm
        defaults.boost = tonumber( tuning.boost ) or defaults.boost
        defaults.duration = tonumber( tuning.duration ) or defaults.duration
    end

    self:SetLaunchControl( enabled == true )
    self:SetLaunchControlRPM( Clamp( defaults.rpm, Glide.MIN_LAUNCH_CONTROL_RPM, Glide.MAX_LAUNCH_CONTROL_RPM ) )
    self:SetLaunchControlBoost( Clamp( defaults.boost, Glide.MIN_LAUNCH_CONTROL_BOOST, Glide.MAX_LAUNCH_CONTROL_BOOST ) )
    self:SetLaunchControlDuration( Clamp( defaults.duration, Glide.MIN_LAUNCH_CONTROL_DURATION, Glide.MAX_LAUNCH_CONTROL_DURATION ) )
end

--- Turns this vehicle's afterfire on or off, and sets how much of a nuisance it
--- makes. `intensity` defaults to Glide.AFTERFIRE_DEFAULTS.
function ENT:SetupAfterfire( enabled, intensity )
    local afterfireIntensity = tonumber( intensity ) or Glide.AFTERFIRE_DEFAULTS.intensity

    self:SetAfterfire( enabled == true )
    self:SetAfterfireIntensity( Clamp( afterfireIntensity, Glide.MIN_AFTERFIRE_INTENSITY, Glide.MAX_AFTERFIRE_INTENSITY ) )
end

--- Is the driver asking this car to stage a launch right now?
--- `inputThrottle` and `inputBrake` are the raw driver inputs.
function ENT:ShouldStageLaunchControl( selfTbl, inputThrottle, inputBrake )
    if not self:GetLaunchControl() then return false end

    -- Boats have their own idea of what the pedals do
    if selfTbl.IsAmphibious and self:GetWaterState() > 0 then return false end

    if inputThrottle < LaunchControlInput.throttle then return false end
    if inputBrake < LaunchControlInput.brake then return false end
    if Abs( selfTbl.forwardSpeed ) > LaunchControlInput.maxSpeed then return false end

    -- A launch needs something to push against
    if selfTbl.groundedCount < math.min( 2, selfTbl.wheelCount ) then return false end

    if selfTbl.inputManualShift then
        -- Manual boxes stage a launch with the clutch pedal held in - that is
        -- what keeps the engine off a drivetrain that is not turning. Staging
        -- from neutral or reverse gear would mean the driver has already let
        -- the pedal up.
        if self:GetGear() < 1 then return false end
        if self:GetInputFloat( 1, "clutch", selfTbl ) < 0.9 then return false end
    end

    return true
end

--- Keeps the launch control state in sync every tick, and returns whether the
--- car is staging a launch this one.
---
--- `selfTbl.launchStageTime` counts how long the current launch has been held
--- for, `selfTbl.launchWaitTime` counts the moment or two after it has been let
--- go, and `selfTbl.launchTimer` counts down the shove the launch gets. EngineThink
--- reads all three; it never writes them.
function ENT:LaunchControlThink( dt, selfTbl, inputThrottle, inputBrake )
    local isStaging = self:ShouldStageLaunchControl( selfTbl, inputThrottle, inputBrake )

    if isStaging then
        selfTbl.launchStageTime = ( selfTbl.launchStageTime or 0 ) + dt

    elseif selfTbl.launchStageTime then
        -- Something has been let go. If the launch was held long enough, leave a
        -- window open for the rest of it: letting the clutch pedal up before the
        -- brake pedal is normal on a manual box.
        if selfTbl.launchStageTime >= LaunchControlInput.minStageTime then
            selfTbl.launchWaitTime = LaunchControlInput.letGoWindow
        end

        selfTbl.launchStageTime = nil
    end

    if selfTbl.launchWaitTime and selfTbl.launchWaitTime > 0 then
        selfTbl.launchWaitTime = math.max( 0, selfTbl.launchWaitTime - dt )

        -- Foot off the brake, still buried on the throttle: that is the launch
        if
            inputThrottle >= LaunchControlInput.throttle and
            inputBrake < LaunchControlInput.brake
        then
            selfTbl.launchTimer = self:GetLaunchControlDuration()
            selfTbl.launchWaitTime = 0
        end
    end

    if selfTbl.launchTimer and selfTbl.launchTimer > 0 then
        selfTbl.launchTimer = math.max( 0, selfTbl.launchTimer - dt )
    end

    if isStaging ~= selfTbl.isLaunchControlStaged then
        selfTbl.isLaunchControlStaged = isStaging
        self:SetIsLaunchControlStaged( isStaging )
    end

    return isStaging
end

--- The RPM ceiling this engine should be held at this tick: the launch RPM while
--- a launch is being staged, the redline the rest of the time.
function ENT:GetRevLimiterRPM( selfTbl )
    local maxRPM = self:GetMaxRPM()

    if selfTbl.isLaunchControlStaged then
        return math.min( maxRPM, maxRPM * self:GetLaunchControlRPM() )
    end

    return maxRPM
end
