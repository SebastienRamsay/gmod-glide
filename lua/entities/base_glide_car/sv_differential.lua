--[[
    Differential simulation

    Glide hands every wheel the same share of its axle's torque
    (`state.distributionFactor`), and each wheel then puts as much of that share
    on the ground as its own tire can hold. That is close to how an open
    differential works, but it leaves the torque of a wheel that is spinning in
    the air - or sitting on ice - on the floor, because the wheel that has
    something to push against is only ever given its own even share.

    The pass below runs once every tick, after the wheels have been given their
    share of the torque. For each axle it works out the speed that axle as a
    whole is turning at, then moves torque from the wheels that are running away
    from that speed to the wheels that are lagging behind - the same thing a
    clutch pack, a locker or a welded axle does.

    What tells the differential types apart is how much torque they are allowed
    to move, and how hard they force both wheels to turn at the same speed:

        OPEN         - no transfer at all, the wheels are free to spin apart
        LIMITED_SLIP - moves torque across the axle as its wheels speed apart
        LOCKED       - grabs hard, and drags both wheels to the same speed
        WELDED       - both wheels are pinned to the same speed outright

    Vehicles tune four variables:

        DifferentialType     - which of the four behaviours to use
        DifferentialLockup   - 0 to 1, how eagerly the diff fights a difference
                               in speed between the wheels of its axle
        DifferentialTransfer - 0 to 1, what share of an axle's torque the diff
                               is allowed to move from one wheel to another
        DifferentialPreload  - torque the diff moves even when its wheels are
                               already turning at the same speed
]]

local DIFFERENTIAL_TYPE = Glide.DIFFERENTIAL_TYPE

-- Tuning constants for the simulation itself. The variables the vehicle stores
-- decide how hard the differential works; these decide what "hard" means in
-- units.
local DiffTuning = {
    -- Torque transferred per rad/s of difference between a wheel and its axle,
    -- before DifferentialTransfer puts a lid on it. Wheel torques in Glide are
    -- forces in the thousands, and the wheels of an axle normally turn a few
    -- rad/s apart in a corner, so this is what lets a limited slip diff ease
    -- into the job instead of locking the axle the moment the car turns.
    -- DifferentialLockup scales it.
    gain = 150,

    -- How fast (in 1/s) a locking axle drags its wheels to the same speed. Kept
    -- well short of instant so a locker winds up over a few ticks instead of
    -- snapping the wheels together, which a welded axle does on the same tick.
    syncRate = 40,

    -- Wheel speed differences (rad/s) below this don't wind up the preload
    deadzone = 0.4,

    -- How much a wheel that is off the ground counts towards the speed of its
    -- axle. It isn't pushing the car along, so the wheels that are decide it.
    airborneWeight = 0.05
}

-- Reused every tick so this doesn't allocate. Index 1 = front axle, 2 = rear.
local axleWheels = { {}, {} }
local axleCounts = { 0, 0 }

-- Transfer worked out for each wheel of the axle being looked at, before the
-- transfers are balanced out and applied
local axleTransfers = {}

-- How the axle currently being processed is coupled together. DifferentialThink
-- fills this in once a tick.
local axleOptions = {
    lockup = 0,
    gain = 0,
    transfer = 0,
    preload = 0,
    sync = 0
}

local Clamp = math.Clamp
local Abs = math.abs
local ExpDecay = Glide.ExpDecay
local EntityPairs = Glide.EntityPairs

--- How much torque to take off one wheel.
--- `speedDiff` is how much faster that wheel is turning than its axle, in
--- rad/s, and a wheel that is lagging behind its axle gets a negative value -
--- which is to say, it is given torque instead.
local function WheelTransfer( speedDiff, gain, preload, transferLimit )
    local transfer = speedDiff * gain

    -- A clutch pack is always wound up a little, so a differential gets to work
    -- before its wheels have properly sped apart
    if speedDiff > DiffTuning.deadzone then
        transfer = transfer + preload
    elseif speedDiff < -DiffTuning.deadzone then
        transfer = transfer - preload
    end

    return Clamp( transfer, -transferLimit, transferLimit )
end

--[[
    Differential tuning storage.

    `DifferentialType` is a network variable, because clients show it and the
    duplicator restores it. The three tuning values underneath it are not, and
    deliberately so: an entity class gets 32 network variable slots per type,
    and Glide cars already need all but one of the Float slots for the values
    the clients and the entity editor look at. Registering a 33rd Float makes
    `NetworkVar` die inside entity.lua with "table index is nil", which takes
    every Glide vehicle down with it.

    A differential only ever steers the server side simulation, and the
    Transmission Editor asks for these values from the server as well, so
    nothing is lost by keeping them here. They are saved and restored for the
    duplicator in base_glide_car/init.lua.
]]

--- The tuning table this vehicle's differential runs on, created from its
--- differential type if nothing has tuned it yet. Never returns nil.
function ENT:GetDifferentialTuning()
    local tuning = self.differentialTuning

    if not tuning then
        tuning = Glide.GetDifferentialDefaults( self:GetDifferentialType() )
        self.differentialTuning = tuning
    end

    return tuning
end

function ENT:SetDifferentialLockup( lockup )
    self:GetDifferentialTuning().lockup = lockup
end

function ENT:GetDifferentialLockup()
    return self:GetDifferentialTuning().lockup
end

function ENT:SetDifferentialTransfer( transfer )
    self:GetDifferentialTuning().transfer = transfer
end

function ENT:GetDifferentialTransfer()
    return self:GetDifferentialTuning().transfer
end

function ENT:SetDifferentialPreload( preload )
    self:GetDifferentialTuning().preload = preload
end

function ENT:GetDifferentialPreload()
    return self:GetDifferentialTuning().preload
end

--- Sets this vehicle's differential type and, unless `tuning` says otherwise,
--- resets its tuning to the values that type starts with.
--- `tuning` may set only some of `lockup`, `transfer` and `preload`; whatever
--- it leaves out comes from Glide.DIFFERENTIAL_DEFAULTS.
function ENT:SetupDifferential( diffType, tuning )
    if not Glide.IsValidDifferentialType( diffType ) then
        diffType = DIFFERENTIAL_TYPE.OPEN
    end

    local defaults = Glide.GetDifferentialDefaults( diffType )

    if tuning then
        defaults.lockup = tonumber( tuning.lockup ) or defaults.lockup
        defaults.transfer = tonumber( tuning.transfer ) or defaults.transfer
        defaults.preload = tonumber( tuning.preload ) or defaults.preload
    end

    self:SetDifferentialType( diffType )
    self:SetDifferentialLockup( Clamp( defaults.lockup, 0, 1 ) )
    self:SetDifferentialTransfer( Clamp( defaults.transfer, 0, 1 ) )
    self:SetDifferentialPreload( Clamp( defaults.preload, 0, Glide.MAX_DIFFERENTIAL_PRELOAD ) )
end

--- Moves torque between the wheels of one axle, and drags its wheels towards
--- the same speed when the axle is locked up.
--- `axleIndex` is 1 for the front axle, 2 for the rear one.
function ENT:DifferentialAxle( axleIndex, dt )
    local wheelCount = axleCounts[axleIndex]

    -- Nothing to couple together
    if wheelCount < 2 then return end

    local wheels = axleWheels[axleIndex]
    local options = axleOptions

    -- How fast this axle as a whole is turning, and how much torque it has to
    -- share out
    local speed, weight = 0, 0
    local axleTorque = 0
    local isDriven = false

    for i = 1, wheelCount do
        local state = wheels[i].state
        local wheelWeight = state.isOnGround and 1 or DiffTuning.airborneWeight

        weight = weight + wheelWeight
        speed = speed + wheelWeight * state.angularVelocity
        axleTorque = axleTorque + state.torque

        if state.distributionFactor > 0 then
            isDriven = true
        end
    end

    -- The wheels of an axle that isn't driven are free to turn at whatever speed
    -- the ground spins them up to: there is no differential sitting between them.
    if not isDriven or weight <= 0 then return end

    local axleSpeed = speed / weight

    -- A differential cannot make torque, it can only move the torque this axle
    -- already has from one wheel to another. Moving more than a wheel's even
    -- share would end up pushing one wheel backwards, so that share is the
    -- ceiling - unless this car's differential is allowed to do exactly that.
    local transferLimit = options.transfer * Abs( axleTorque ) / wheelCount

    if transferLimit <= 0 and options.lockup <= 0 and options.preload <= 0 and options.sync <= 0 then
        return
    end

    local sumTransfer = 0

    for i = 1, wheelCount do
        -- A wheel turning faster than its axle is the one with nothing to push
        -- against, so it is the one that loses torque
        local transfer = WheelTransfer( wheels[i].state.angularVelocity - axleSpeed, options.gain, options.preload, transferLimit )

        axleTransfers[i] = transfer
        sumTransfer = sumTransfer + transfer
    end

    -- Clamping the transfers above can leave the axle with torque it neither
    -- gave nor took, so what is left over is shared out between its wheels.
    local balance = sumTransfer / wheelCount
    local sync = options.sync

    for i = 1, wheelCount do
        local state = wheels[i].state

        state.torque = state.torque - axleTransfers[i] + balance

        -- A locked or welded axle doesn't only move torque around, it drags its
        -- wheels to the same speed. Torque is the only way to do that to a wheel
        -- that is spinning freely, but a welded axle has no gears left to slip
        -- through, so its wheels are pinned to the same speed outright.
        if sync > 0 then
            state.angularVelocity = sync >= 1 and axleSpeed or ExpDecay( state.angularVelocity, axleSpeed, sync * DiffTuning.syncRate, dt )
        end
    end
end

--- Runs this vehicle's differential for both axles. Called at the end of
--- `ENT:WheelThink`, once every wheel knows how much torque it was asked for.
function ENT:DifferentialThink( dt, selfTbl )
    local diffType = selfTbl.GetDifferentialType( self )

    if diffType == DIFFERENTIAL_TYPE.OPEN then return end

    local lockup = Clamp( selfTbl.GetDifferentialLockup( self ), 0, 1 )
    local transfer = Clamp( selfTbl.GetDifferentialTransfer( self ), 0, 1 )
    local preload = Clamp( selfTbl.GetDifferentialPreload( self ), 0, Glide.MAX_DIFFERENTIAL_PRELOAD )

    -- Nothing has been tuned for this differential (its type was changed on a
    -- spawned car without going through the tool, for example). Use the values
    -- this type starts with instead of pretending it is an open diff.
    if lockup <= 0 and transfer <= 0 and preload <= 0 then
        local defaults = Glide.GetDifferentialDefaults( diffType )

        lockup = defaults.lockup
        transfer = defaults.transfer
        preload = defaults.preload
    end

    if lockup <= 0 and transfer <= 0 and preload <= 0 then return end

    -- How strongly the wheels of an axle are locked together. A locked or welded
    -- axle drags its wheels to the same speed even when it has been tuned all
    -- the way down, so it gets a floor here.
    local sync = 0

    if diffType == DIFFERENTIAL_TYPE.WELDED then
        sync = 1
    elseif diffType == DIFFERENTIAL_TYPE.LOCKED then
        sync = math.max( lockup, 0.5 )
    end

    axleOptions.lockup = lockup
    axleOptions.gain = lockup * DiffTuning.gain
    axleOptions.transfer = transfer
    axleOptions.preload = preload
    axleOptions.sync = sync

    -- Work out which wheel belongs to which axle. Wheels can be added or removed
    -- while a vehicle is alive, and there are only ever a handful of them.
    for axleIndex = 1, 2 do
        local isFront = axleIndex == 1
        local count = 0

        for _, wheel in EntityPairs( selfTbl.wheels ) do
            if wheel.state.isFrontWheel == isFront then
                count = count + 1
                axleWheels[axleIndex][count] = wheel
            end
        end

        axleCounts[axleIndex] = count
    end

    -- The handbrake holds the rear wheels still on its own. A locking rear
    -- differential would drag them back up to speed and the car would never
    -- start sliding, so the rear axle is left alone while it is pulled.
    if selfTbl.GetInputBool( self, 1, "handbrake", selfTbl ) then
        axleCounts[2] = 0
    end

    selfTbl.DifferentialAxle( self, 1, dt )
    selfTbl.DifferentialAxle( self, 2, dt )
end
