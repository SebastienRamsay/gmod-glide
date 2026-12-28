--[[
    Dual clutch transmission simulation

    A dual clutch box (DSG, DCT, dual clutch gearbox) is an automatic that has
    two clutches instead of one, and two shafts of gears behind them: the odd
    gears hang off one shaft, the even gears off the other. Whichever shaft is
    not driving has its gear already meshed and its clutch wound up, so the next
    gear is not searched for mid-shift - it is sitting there waiting. The shift
    itself is nothing but letting one clutch go and pulling the other in.

    Two things come out of that, and both are felt from the driver's seat:

      - The swap is quick, because there is no synchronising to do: the gear is
        already in place.
      - The torque never really stops. A single clutch automatic has to open its
        one clutch to shift, and the car stops pulling for the length of the
        shift. Two clutches cross over, so the dip is short and shallow.

    A downshift is the odd one out: the preselected gear is always the one
    *above* the gear being driven, so going down (or skipping past a gear, or
    finding reverse) has no prepared shaft to fall into. Those swaps take longer
    and cost more torque, which is how they feel in a real car too.

    Cars that have one set `ENT.TransmissionType = Glide.TRANSMISSION_TYPE.DUAL_CLUTCH`.
    The driver drives it exactly like an automatic - there is no clutch pedal,
    and the shift keys do nothing - and Glide.DUAL_CLUTCH_DEFAULTS says how hard
    the box shifts. The engine code in sv_engine.lua asks this file where the two
    clutches are every tick, in the same units it already uses for a single
    clutch: 0 means both clutches are grabbing and the engine is winding the
    wheels, 1 means the engine is off the gearbox altogether.
]]

local Clamp = math.Clamp
local Max = math.max
local Min = math.min
local Abs = math.abs
local Approach = math.Approach

-- Tuning constants for the simulation itself. The variables a vehicle stores
-- say how fast and how smoothly its box shifts; these say how the shift is
-- carried out underneath that.
local DualClutchSim = {
    -- How fast (in 1/s) a clutch that is not part of a swap grabs or lets go.
    -- This is what a launch is released with, and what picks the drivetrain back
    -- up after the handbrake or a stall. Quicker than an automatic's converter,
    -- which is the point of the design.
    grabRate = 12,

    -- How fast (in 1/s) the flywheel is pulled to the revs the clutch pair is
    -- holding it at while a swap is running. DualClutchRevMatch adds to this:
    -- the box blips the throttle to meet the gear it is picking up, and a box
    -- that does not have it leaves the revs where they were and lets the
    -- clutches sort it out afterwards.
    revRate = 12,
    revBlip = 14,

    -- A gear that was not sitting preselected has to be found and matched
    -- mid-shift: it takes this much longer, and keeps this much less torque
    -- going through the crossover.
    unpreparedTime = 2,
    unpreparedFill = 0.5,

    -- Neutral and reverse are a gate with a set of idler gears in it, not a
    -- shaft that is already wound up. Slowest swap the box makes.
    gateTime = 3,
    gateFill = 0.35,

    -- Floor for the crossover so a torque fill of 0 does not make the maths
    -- divide by nothing
    minFill = 0.05
}

--[[
    Dual clutch tuning storage.

    Same story as the differential tune in sv_differential.lua and the launch
    control tune in sv_launch_control.lua: these three values only steer the
    server side simulation, so they stay off the network and leave room in the
    vehicle's 32 Float network variable slots. The gearbox type itself is already
    a network variable, and clients only need that much.

    `ENT:SetupDualClutch` writes them, and base_glide_car/init.lua saves and
    restores them for the duplicator.
]]

--- The tune this vehicle's dual clutch box runs on, created from
--- Glide.DUAL_CLUTCH_DEFAULTS if nothing has set it yet. Never returns nil.
function ENT:GetDualClutchTuning()
    local tuning = self.dualClutchTuning

    if not tuning then
        tuning = Glide.GetDualClutchDefaults()
        self.dualClutchTuning = tuning
    end

    return tuning
end

function ENT:SetDualClutchShiftTime( time )
    self:GetDualClutchTuning().shiftTime = time
end

function ENT:GetDualClutchShiftTime()
    return self:GetDualClutchTuning().shiftTime
end

function ENT:SetDualClutchTorqueFill( fill )
    self:GetDualClutchTuning().torqueFill = fill
end

function ENT:GetDualClutchTorqueFill()
    return self:GetDualClutchTuning().torqueFill
end

function ENT:SetDualClutchRevMatch( match )
    self:GetDualClutchTuning().revMatch = match
end

function ENT:GetDualClutchRevMatch()
    return self:GetDualClutchTuning().revMatch
end

--- Sets how this vehicle's dual clutch box shifts. `tuning` may set only some
--- of `shiftTime`, `torqueFill` and `revMatch`; whatever it leaves out comes
--- from Glide.DUAL_CLUTCH_DEFAULTS.
function ENT:SetupDualClutch( tuning )
    local defaults = Glide.GetDualClutchDefaults()

    if tuning then
        defaults.shiftTime = tonumber( tuning.shiftTime ) or defaults.shiftTime
        defaults.torqueFill = tonumber( tuning.torqueFill ) or defaults.torqueFill
        defaults.revMatch = tonumber( tuning.revMatch ) or defaults.revMatch
    end

    self:SetDualClutchShiftTime( Clamp( defaults.shiftTime, Glide.MIN_DUAL_CLUTCH_SHIFT_TIME, Glide.MAX_DUAL_CLUTCH_SHIFT_TIME ) )
    self:SetDualClutchTorqueFill( Clamp( defaults.torqueFill, 0, 1 ) )
    self:SetDualClutchRevMatch( Clamp( defaults.revMatch, 0, 1 ) )

    self:ResetDualClutch()
end

--- Drops any swap this box was in the middle of, and the gear it had preselected
--- for it. Used when the gearbox type or the gear list changes under the car,
--- when the engine stops, and whenever the gear is set without asking the box.
function ENT:ResetDualClutch()
    self.dctSwapTime = nil
    self.dctSwapLeft = nil
    self.dctSwapFill = nil
    self.dctSwapFrom = nil
    self.dctPreselect = nil
    self.dctSwapping = false
    self.dctRevCoupling = 0
    self.dctRevTarget = 0
end

--- The gear this box would want next: the one above the gear it is in, which is
--- what would be sitting meshed on the shaft that is not driving.
function ENT:GetDualClutchPreselection( gear, selfTbl )
    local nextGear = gear + 1

    if nextGear > 0 and selfTbl.gearRatios[nextGear] then
        return nextGear
    end

    return nil
end

--- Starts a swap into `gear` and returns how long it will take, so SwitchGear
--- can put the same delay on the next request. Assumes the caller has already
--- made sure this is a gear the box does not have.
function ENT:DualClutchBeginShift( gear )
    local tuning = self:GetDualClutchTuning()
    local from = self:GetGear()

    local time = tuning.shiftTime
    local fill = tuning.torqueFill

    if gear == 0 or gear < 0 or from == 0 or from < 0 then
        -- Through the reverse gate rather than onto a prepared shaft
        time = time * DualClutchSim.gateTime
        fill = fill * DualClutchSim.gateFill
    elseif self.dctPreselect ~= gear then
        -- Nothing was waiting with this gear in it
        time = time * DualClutchSim.unpreparedTime
        fill = fill * DualClutchSim.unpreparedFill
    end

    fill = Max( Min( fill, 1 ), DualClutchSim.minFill )

    if self:GetFastTransmission() then
        time = time * 0.5
    end

    self.dctSwapFrom = from
    self.dctSwapTime = time
    self.dctSwapLeft = time
    self.dctSwapFill = fill
    self.dctPreselect = nil

    -- EngineThink reads these to work out how the swap drags the revs across;
    -- DualClutchThink fills them in every tick from here on
    self.dctSwapping = true

    return time
end

--- Moves both clutches on for `dt` seconds and returns how far off the
--- drivetrain the engine is this tick - 0 with both clutches grabbing, 1 with
--- the engine off the gearbox altogether - in the same units the rest of the
--- engine code uses for `self.clutch`.
---
--- The combined grip of the pair is what decides how much torque reaches the
--- wheels, and the two shafts turning at two different speeds is what decides
--- where the revs end up, so this also leaves `self.dctRevTarget` and
--- `self.dctRevCoupling` for EngineThink to blend the flywheel with.
function ENT:DualClutchThink( dt, selfTbl )
    local tuning = self:GetDualClutchTuning()

    -- The swap itself is the cooldown on the next one (SwitchGear puts the
    -- length of the swap on `switchCD`), so it has to be counted down here.
    -- Nothing else in this path would ever drain it, and a value left over from
    -- the last shift would make a later gearbox think it is still mid-swap.
    if selfTbl.switchCD and selfTbl.switchCD > 0 then
        selfTbl.switchCD = Max( selfTbl.switchCD - dt, 0 )
    end

    -- Off until a swap below says otherwise. EngineThink only does anything with
    -- the two-shaft rev blend while this is true, so a box that is simply
    -- holding a gear keeps the blend it has always used.
    self.dctSwapping = false
    self.dctRevCoupling = 0

    -- A staged launch is held with both clutches out, so the engine can rev
    -- against its launch limit instead of pulling on wheels that are not going
    -- anywhere. The same thing an automatic does with its converter.
    if selfTbl.isLaunchControlStaged then
        selfTbl.clutch = 1
        return 1
    end

    -- The handbrake is the rear wheels sliding out: nothing should be dragging
    -- them back into line
    if self:GetInputBool( 1, "handbrake" ) then
        selfTbl.clutch = 1
        return 1
    end

    -- A burnout is the clutches dumped: the box sits in whatever gear it is in
    -- and lets the engine wind the wheels round
    if selfTbl.burnout > 0 then
        selfTbl.clutch = 0
        return 0
    end

    -- Off the ground and moving: no wheel is driving anything, so the box lets
    -- go the way an automatic's converter does and grabs the gear back on
    -- landing rather than dragging the revs to whatever the wheels are doing.
    if selfTbl.groundedCount < 1 and Abs( selfTbl.forwardSpeed ) > 30 then
        selfTbl.clutch = 1
        return 1
    end

    local swapLeft = self.dctSwapLeft

    if not swapLeft or swapLeft <= 0 then
        -- Not swapping: one clutch holds the current gear, the other waits with
        -- the next one. Where the revs go is up to the usual blend.
        self.dctPreselect = self:GetDualClutchPreselection( self:GetGear(), selfTbl )
        selfTbl.clutch = Approach( selfTbl.clutch or 1, 0, dt * DualClutchSim.grabRate )

        return selfTbl.clutch
    end

    local gear = self:GetGear()
    local from = self.dctSwapFrom

    -- A gear that stopped existing under the car (the Transmission Editor
    -- changed the gear list mid-shift) has no shaft speed to blend towards, so
    -- leave this tick to the usual single clutch blend
    if not self.dctSwapTime or self.dctSwapTime <= 0
    or not selfTbl.gearRatios[gear] or not selfTbl.gearRatios[from] then
        self:ResetDualClutch()
        return selfTbl.clutch or 0
    end

    local fill = Max( self.dctSwapFill or tuning.torqueFill, DualClutchSim.minFill )

    -- Where the swap has got to: 0 is the old gear still fully grabbing, 1 is
    -- the new gear having taken over completely
    local progress = 1 - ( swapLeft / self.dctSwapTime )
    progress = Clamp( progress, 0, 1 )

    -- The outgoing clutch lets go straight away. The incoming one only starts to
    -- wind up once the outgoing has this much left in it, which is why a box
    -- with a poor crossover loses torque mid-shift and a good one does not. At
    -- a torque fill of 1 they cross over exactly, and the wheels never feel it.
    local gripOut = 1 - progress
    local gripIn = Clamp( ( progress - ( 1 - fill ) ) / fill, 0, 1 )

    -- Both clutches together, and how much of the engine's torque that lets
    -- through to the wheels
    local grip = Clamp( gripOut + gripIn, 0, 1 )

    -- The flywheel is being held between two shaft speeds: the gear leaving and
    -- the gear arriving, weighted by how hard each clutch is pulling on it.
    local outRPM = Max( 0, self:TransmissionToEngineRPM( from, selfTbl ) )
    local inRPM = Max( 0, self:TransmissionToEngineRPM( gear, selfTbl ) )

    if grip > 0 then
        self.dctRevTarget = ( outRPM * gripOut + inRPM * gripIn ) / grip
        self.dctRevCoupling = grip * ( DualClutchSim.revRate + tuning.revMatch * DualClutchSim.revBlip )
    end

    swapLeft = swapLeft - dt

    if swapLeft <= 0 then
        -- The swap is done: the clutch pair is holding the new gear and the idle
        -- shaft is already meshed with the one above it
        self.dctSwapLeft = nil
        self.dctSwapTime = nil
        self.dctSwapFrom = nil
        self.dctPreselect = self:GetDualClutchPreselection( gear, selfTbl )
        grip = 1
    else
        self.dctSwapLeft = swapLeft
    end

    self.dctSwapping = true
    selfTbl.clutch = 1 - grip

    return selfTbl.clutch
end

--- Is this car's gearbox busy crossing two clutches over right now? EngineThink
--- asks, because a swap between two shaft speeds is blended differently to the
--- usual single clutch.
function ENT:IsDualClutchShifting()
    return self.dctSwapping == true
end

--- How much harder this box is pulling its revs towards a gear right now, in
--- 1/s, and the revs it is pulling them to.
function ENT:GetDualClutchRevBlend()
    return self.dctRevCoupling or 0, self.dctRevTarget or 0
end
