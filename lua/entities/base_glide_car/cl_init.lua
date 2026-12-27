include( "shared.lua" )

ENT.AutomaticFrameAdvance = true

--- Implement this base class function.
function ENT:OnPostInitialize()
    self.slowBrakePressure = 0
    self.fastBrakePressure = 0
    self.turboInertia = 0

    self.rpmFraction = 0
    self.streamJSONOverride = nil
end

function ENT:OnGearChange( _, _, gear )
    if self.lastGear then
        self.doWobble = gear > 1 and gear > self.lastGear

        -- A downshift with the throttle off shoves an extra gulp of air through
        -- the exhaust, which is worth an extra pop or two to an afterfire tune
        if
            self:GetAfterfire() and gear > 0 and gear < self.lastGear and
            self:GetEngineThrottle() < 0.2 and self.rpmFraction and self.rpmFraction > 0.4
        then
            self.afterfireBurst = ( self.afterfireBurst or 0 ) + 2
        end
    end

    self.lastGear = gear

    if self.stream and self.stream.firstPerson then
        if self.InternalGearSwitchSound ~= "" then
            Glide.PlaySoundSet( self.InternalGearSwitchSound, self )
        end

    elseif self.ExternalGearSwitchSound ~= "" then
        Glide.PlaySoundSet( self.ExternalGearSwitchSound, self )
    end
end

local GetVolume = Glide.Config.GetVolume

--- Implement this base class function.
function ENT:OnTurnOn()
    if self.StartedSound ~= "" then
        Glide.PlaySoundSet( self.StartedSound, self, GetVolume( "carVolume" ), nil, 85 )
    end
end

--- Implement this base class function.
function ENT:OnTurnOff()
    if self.StoppedSound ~= "" then
        Glide.PlaySoundSet( self.StoppedSound, self, GetVolume( "carVolume" ), nil, 85 )
    end

    if self.stream then
        self.stream:Destroy()
        self.stream = nil
    end

    -- Remove all sounds except horns/sirens
    local sounds = self.sounds

    for k, snd in pairs( sounds ) do
        if k ~= "horn" and k ~= "siren" then
            snd:Stop()
            sounds[k] = nil
        end
    end
end

--- Implement this base class function.
function ENT:OnActivateMisc()
    self.slowBrakePressure = 0
    self.fastBrakePressure = 0
    self.rpmFraction = 0
    self.turboInertia = 0
end

--- Implement this base class function.
function ENT:OnDeactivateSounds()
    if self.stream then
        self.stream:Destroy()
        self.stream = nil
    end
end

local Clamp = math.Clamp
local FrameTime = FrameTime
local ExpDecay = Glide.ExpDecay

function ENT:UpdateTurboSound( sounds, dt )
    local lastInertia = self.turboInertia
    local inertia = ExpDecay( lastInertia, self:GetEngineThrottle(), 1, dt )

    if inertia < lastInertia and inertia > 0.6 and self.rpmFraction > 0.5 and self.TurboBlowoffSound ~= "" then
        Glide.PlaySoundSet( self.TurboBlowoffSound, self, self.TurboBlowoffVolume * inertia * GetVolume( "carVolume" ) )
        inertia = 0
    end

    if inertia > 0.2 then
        local volume = inertia * 0.5 * GetVolume( "carVolume" )
        local pitch = self.TurboPitch * 0.5
        pitch = pitch + self.rpmFraction * pitch

        if sounds.turbo then
            sounds.turbo:ChangeVolume( volume )
            sounds.turbo:ChangePitch( pitch )

        elseif self.TurboLoopSound ~= "" then
            local snd = self:CreateLoopingSound( "turbo", Glide.GetRandomSound( self.TurboLoopSound ), 80, self )
            snd:PlayEx( volume, pitch )
        end

    elseif sounds.turbo then
        sounds.turbo:Stop()
        sounds.turbo = nil
    end

    self.turboInertia = inertia
end

local Min = math.min
local Pow = math.pow

--- Implement this base class function.
function ENT:OnUpdateSounds()
    local sounds = self.sounds

    local dt = FrameTime()
    local isSirenEnabled = self.lastSirenEnableTime and CurTime() - self.lastSirenEnableTime > 0.25
    local isHonking = self:GetIsHonking()

    if isHonking and self.HornSound and self.HornSound ~= "" then
        local volume = GetVolume( "hornVolume" ) * ( isSirenEnabled and self.SirenVolume or 1 )

        if sounds.horn then
            sounds.horn:ChangeVolume( volume )
        else
            local snd = self:CreateLoopingSound( "horn", Glide.GetRandomSound(
                isSirenEnabled and self.SirenLoopAltSound or self.HornSound ), 85, self )
            snd:PlayEx( volume, 100 )
        end

    elseif sounds.horn then
        if sounds.horn:GetVolume() > 0 then
            sounds.horn:ChangeVolume( sounds.horn:GetVolume() - dt * 8 )
        else
            sounds.horn:Stop()
            sounds.horn = nil
        end
    end

    if self:GetIsGrindingTransmission() then
        local volume = GetVolume( "carVolume" )

        if sounds.grind then
            sounds.grind:ChangeVolume( volume )
        else
            local snd = self:CreateLoopingSound( "grind", "ramsay/transmission-grind.wav", 85, self )
            snd:PlayEx( volume, 100 )
        end

    elseif sounds.grind then
        if sounds.grind:GetVolume() > 0 then
            sounds.grind:ChangeVolume( sounds.grind:GetVolume() - dt * 8 )
        else
            sounds.grind:Stop()
            sounds.grind = nil
        end
    end

    if isSirenEnabled and not isHonking then
        if sounds.siren then
            sounds.siren:ChangeVolume( self.SirenVolume * GetVolume( "hornVolume" ) )
        else
            local snd = self:CreateLoopingSound( "siren", Glide.GetRandomSound( self.SirenLoopSound ), 90, self )
            snd:PlayEx( self.SirenVolume * GetVolume( "hornVolume" ), 100 )
        end

    elseif sounds.siren then
        sounds.siren:Stop()
        sounds.siren = nil
    end

    -- Brake sounds
    local brake = self:IsEngineOn() and self:GetBrakeValue() or 0

    if brake > 0.1 then
        local isSlow = self:GetVelocity():LengthSqr() < 1000

        self.slowBrakePressure = Min( isSlow and self.slowBrakePressure + dt or 0, 1 )
        self.fastBrakePressure = Min( isSlow and 0 or self.fastBrakePressure + dt, 1 )
    else
        if self.slowBrakePressure > 0.5 and self.BrakeReleaseSound ~= "" then
            Glide.PlaySoundSet( self.BrakeReleaseSound, self, 0.8 )
        end

        self.slowBrakePressure = 0
        self.fastBrakePressure = 0
    end

    if self.fastBrakePressure > 0.1 then
        if sounds.brakeLoop then
            sounds.brakeLoop:ChangeVolume( ( self.fastBrakePressure - 0.1 ) * self.BrakeLoopVolume * brake )

        elseif self.BrakeLoopSound and self.BrakeLoopSound ~= "" then
            local snd = self:CreateLoopingSound( "brakeLoop", Glide.GetRandomSound( self.BrakeLoopSound ), 80, self )
            snd:PlayEx( 0.0, 100 )
        end

    elseif sounds.brakeLoop then
        sounds.brakeLoop:Stop()
        sounds.brakeLoop = nil

        if self.BrakeSqueakSound ~= "" then
            Glide.PlaySoundSet( self.BrakeSqueakSound, self, 0.8 )
        end
    end

    if self.IsAmphibious then
        self:DoWaterSounds()
    end

    if not self:IsEngineOn() then return end

    if self:GetGear() == -1 and self.ReverseSound ~= "" then
        if not sounds.reverse then
            local snd = self:CreateLoopingSound( "reverse", self.ReverseSound, 85, self )
            snd:PlayEx( GetVolume( "hornVolume" ) * 0.9, 100 )
        end

    elseif sounds.reverse then
        sounds.reverse:Stop()
        sounds.reverse = nil
    end

    if self:GetTurboCharged() then
        self:UpdateTurboSound( sounds, dt )

    elseif sounds.turbo then
        sounds.turbo:Stop()
        sounds.turbo = nil
    end

    -- Handle the engine sound
    local stream = self.stream

    if not stream then
        if self:GetEngineState() < 3 then
            self.stream = Glide.CreateEngineStream( self )

            if self.streamJSONOverride then
                self.stream:LoadJSON( self.streamJSONOverride )
            else
                self:OnCreateEngineStream( self.stream )
            end

            self.stream:Play()
        end

        return
    end

    stream.firstPerson = self.isLocalPlayerInFirstPerson

    local health = self:GetEngineHealth()
    local engineThrottle = self:GetEngineThrottle()
    local inputs = stream.inputs

    if engineThrottle > inputs.throttle and self.doWobble then
        stream.wobbleTime = 1
    end

    inputs.rpmFraction = self.rpmFraction or 0
    inputs.throttle = Pow( engineThrottle, 0.6 )

    local isRedlining = self:GetIsRedlining() and inputs.throttle > 0.9 and inputs.rpmFraction > 0.9

    if isRedlining ~= stream.isRedlining then
        stream.isRedlining = isRedlining

        if not isRedlining and inputs.rpmFraction > 0.5 and ( self:GetGear() < 3 or health < 0.1 ) then
            self:DoExhaustPop()
        end
    end

    -- Afterfire pops on the overrun
    self:UpdateAfterfire()

    -- Handle damaged engine sounds
    if health < 0.4 then
        if sounds.runDamaged then
            sounds.runDamaged:ChangePitch( 100 + self.rpmFraction * 20 )
            sounds.runDamaged:ChangeVolume( Clamp( ( 0.75 - health ) + inputs.throttle, 0, 1 ) * 0.8 )
        else
            local snd = self:CreateLoopingSound( "runDamaged", "glide/engines/run_damaged_1.wav", 75, self )
            snd:PlayEx( 0.5, 100 )
        end

    elseif sounds.runDamaged then
        sounds.runDamaged:Stop()
        sounds.runDamaged = nil
    end

    if health < 0.6 then
        if sounds.rattle then
            sounds.rattle:ChangeVolume( Clamp( self.rpmFraction - inputs.throttle, 0, 1 ) * ( 1 - health ) * 0.9 )
        else
            local snd = self:CreateLoopingSound( "rattle", "glide/engines/exhaust_rattle.wav", 75, self )
            snd:PlayEx( 0.5, 100 )
        end

    elseif sounds.rattle then
        sounds.rattle:Stop()
        sounds.rattle = nil
    end
end

local CurTime = CurTime
local DrawLight = Glide.DrawLight
local DrawLightSprite = Glide.DrawLightSprite

local DEFAULT_SIREN_COLOR = Color( 255, 255, 255, 255 )

--- Implement this base class function.
function ENT:OnUpdateMisc()
    local dt = FrameTime()
    local selfTbl = self:GetTable()
    local rpmFraction = ( selfTbl.GetEngineRPM( self ) - selfTbl.GetMinRPM( self ) ) / ( selfTbl.GetMaxRPM( self ) - selfTbl.GetMinRPM( self ) )

    selfTbl.rpmFraction = ExpDecay( selfTbl.rpmFraction, rpmFraction, rpmFraction > selfTbl.rpmFraction and 7 or 4, dt )

    -- Siren lights/bodygroups
    local siren = selfTbl.GetSirenState( self )

    if selfTbl.lastSirenState ~= siren then
        selfTbl.lastSirenState = siren

        if siren > 1 then
            selfTbl.lastSirenEnableTime = CurTime()
        elseif selfTbl.lastSirenEnableTime then
            if CurTime() - selfTbl.lastSirenEnableTime < 0.25 then
                Glide.PlaySoundSet( selfTbl.SirenInterruptSound, self, selfTbl.SirenVolume )
            end

            selfTbl.lastSirenEnableTime = nil
        end

        -- Set bodygroups to default
        for _, v in ipairs( selfTbl.SirenLights ) do
            if v.bodygroup then
                self:SetBodygroup( v.bodygroup, 0 )
            end
        end
    end

    if siren < 1 then return end

    local myPos = self:GetPos()
    local t = ( CurTime() % selfTbl.SirenCycle ) / selfTbl.SirenCycle
    local on, pos, dir, radius

    local bodygroupState = {}

    for _, v in ipairs( selfTbl.SirenLights ) do
        on = t > v.time and t < v.time + ( v.duration or 0.125 )

        -- Check for optional bodygroup requirement
        if v.ifBodygroupId then
            on = on and self:GetBodygroup( v.ifBodygroupId ) == ( v.ifSubModelId or 0 )
        end

        if on and v.offset then
            pos = self:LocalToWorld( v.offset )
            radius = v.lightRadius or 200

            if radius > 0 then
                DrawLight( pos, v.color or DEFAULT_SIREN_COLOR, radius )
            end

            dir = v.dir and self:LocalToWorld( v.dir ) - myPos or nil
            DrawLightSprite( pos, dir, v.size or 30, v.color or DEFAULT_SIREN_COLOR, v.spriteMaterial )
        end

        -- Merge multiple bodygroup entries so that any one of them can "enable" a bodygroup
        if v.bodygroup then
            bodygroupState[v.bodygroup] = bodygroupState[v.bodygroup] or on
        end
    end

    for id, state in pairs( bodygroupState ) do
        self:SetBodygroup( id, state and 1 or 0 )
    end
end

-- Afterfire: an engine that has been taken off the throttle keeps sucking air
-- through a hot exhaust, which pops and bangs. How much it does is the car's
-- afterfire tune (Glide.AFTERFIRE_DEFAULTS), worked out here on the client
-- because that is what decides where the pops are heard from.
local AfterfireTuning = {
    -- Revs (as a fraction of the way between idle and redline) the engine has to
    -- be above for an afterfire to light off at all
    minRPM = 0.4,

    -- Throttle below which the engine counts as off the throttle
    maxThrottle = 0.2,

    -- Throttle the driver has to have been above for lifting off to start a
    -- burst of pops
    liftOffThrottle = 0.35,

    -- Revs needed to keep popping along without a lift off to start it
    trailRPM = 0.55,

    -- Seconds between pops at intensity 0 and intensity 1
    slowDelay = 0.6,
    fastDelay = 0.14
}

--- Works out whether this engine's exhaust should pop this frame, and plays it.
--- Called from OnUpdateSounds.
function ENT:UpdateAfterfire()
    local throttle = self:GetEngineThrottle()
    local intensity = self:GetAfterfire() and self:GetAfterfireIntensity() or 0

    -- A wrecked engine already pops on its own, and there is nothing to burn
    -- anywhere near idle
    if intensity <= 0 or not self:IsEngineOn() or self:GetEngineHealth() < 0.3 then
        self.afterfireBurst = 0
        self.afterfireArmed = false
        return
    end

    -- Lifting off the throttle is what starts a burst of pops, so the engine is
    -- armed for one while the driver's foot is down
    if throttle > AfterfireTuning.liftOffThrottle then
        self.afterfireArmed = true
    end

    local rpmFraction = self.rpmFraction or 0

    if rpmFraction < AfterfireTuning.minRPM or throttle > AfterfireTuning.maxThrottle then
        self.afterfireBurst = 0
        return
    end

    if self.afterfireArmed then
        self.afterfireArmed = false
        self.afterfireBurst = 1 + math.Round( intensity * 4 )
    end

    local burst = self.afterfireBurst or 0

    -- Once the burst is spent the engine keeps up a slower trail of pops for as
    -- long as it is being driven by the wheels instead of by the driver's foot
    if burst <= 0 and rpmFraction < AfterfireTuning.trailRPM then return end

    local now = CurTime()

    if now < ( self.afterfireNext or 0 ) then return end

    self.afterfireBurst = math.max( 0, burst - 1 )
    self.afterfireNext = now + Lerp( intensity, AfterfireTuning.slowDelay, AfterfireTuning.fastDelay ) * math.Rand( 0.6, 1.5 )

    self:DoExhaustPop( Lerp( intensity, 0.3, 1 ), math.Rand( 90, 110 ) + intensity * 20 )
end

local DEFAULT_EXHAUST_ANG = Angle()
local EXHAUST_COLOR = Color( 255, 190, 100 )

--- Makes the exhaust bang once. `volume` and `pitch` are optional: an afterfire
--- tune pops quieter and more often than an engine coming off the redline.
function ENT:DoExhaustPop( volume, pitch )
    if self:GetEngineHealth() < 0.3 then
        Glide.PlaySoundSet( "Glide.Damaged.ExhaustPop", self, volume, pitch )

    elseif self.ExhaustPopSound == "" then
        return
    end

    Glide.PlaySoundSet( self.ExhaustPopSound, self, volume, pitch )

    local eff = EffectData()
    eff:SetEntity( self )

    local emit

    for _, v in ipairs( self.ExhaustOffsets ) do
        emit = true

        -- Check for optional bodygroup requirement
        if v.ifBodygroupId then
            emit = self:GetBodygroup( v.ifBodygroupId ) == ( v.ifSubModelId or 0 )
        end

        if emit then
            local pos = self:LocalToWorld( v.pos )
            local dir = -self:LocalToWorldAngles( v.ang or v.angle or DEFAULT_EXHAUST_ANG ):Forward()

            eff:SetOrigin( pos )
            eff:SetStart( pos + dir * 10 )
            eff:SetScale( 0.5 )
            eff:SetFlags( 0 )
            eff:SetColor( 0 )
            util.Effect( "glide_tracer", eff )

            DrawLight( pos + dir * 50, EXHAUST_COLOR, 80 )
        end
    end
end

local Effect = util.Effect
local EffectData = EffectData

--- Implement this base class function.
function ENT:OnUpdateParticles()
    local rpmFraction = self.rpmFraction
    local velocity = self:GetVelocity()

    if rpmFraction < 0.5 and self:IsEngineOn() then
        rpmFraction = rpmFraction * 2

        local emit

        for _, v in ipairs( self.ExhaustOffsets ) do
            emit = true

            -- Check for optional bodygroup requirement
            if v.ifBodygroupId then
                emit = self:GetBodygroup( v.ifBodygroupId ) == ( v.ifSubModelId or 0 )
            end

            if emit then
                local eff = EffectData()
                eff:SetOrigin( self:LocalToWorld( v.pos ) )
                eff:SetAngles( self:LocalToWorldAngles( v.ang or v.angle or DEFAULT_EXHAUST_ANG ) )
                eff:SetStart( velocity )
                eff:SetScale( v.scale or 1 )
                eff:SetColor( self.ExhaustAlpha )
                eff:SetMagnitude( rpmFraction * 1000 )
                Effect( "glide_exhaust", eff, true, true )
            end
        end
    end

    if self.IsAmphibious and self:GetWaterState() > 0 then
        local throttle = self:GetGear() > 0 and self:GetEngineThrottle() or 0
        self:DoWaterParticles( rpmFraction, throttle )
    end

    local health = self:GetEngineHealth()
    if health > 0.6 then return end

    local color = Clamp( health * 255, 0, 255 )
    local scale = 2 - health * 2

    for _, v in ipairs( self.EngineSmokeStrips ) do
        local eff = EffectData()
        eff:SetOrigin( self:LocalToWorld( v.offset ) )
        eff:SetAngles( self:LocalToWorldAngles( v.angle or DEFAULT_EXHAUST_ANG ) )
        eff:SetStart( velocity )
        eff:SetColor( color )
        eff:SetMagnitude( v.width * 1000 )
        eff:SetScale( scale )
        eff:SetRadius( self.EngineSmokeMaxZVel )
        Effect( "glide_damaged_engine", eff, true, true )
    end
end

DEFINE_BASECLASS( "base_glide" )

local Floor = math.floor
local SimpleText = draw.SimpleText
local RoundedBox = draw.RoundedBox

local Config = Glide.Config
local DrawIcon = Glide.DrawIcon
local DrawFilledCircle = Glide.DrawFilledCircle
local DrawOutlinedCircle = Glide.DrawOutlinedCircle

local GEAR_LABELS = {
    [-1] = "R",
    [0] = "N"
}

local colors = {
    bg = Color( 30, 30, 30, 220 ),
    dataBg = Color( 20, 20, 20, 200 ),
    icon = Color( 255, 255, 255, 255 ),
    iconDisabled = Color( 60, 60, 60, 255 ),
    throttleBar = Glide.THEME_COLOR,
    fuelBar = Color( 80, 200, 80, 255 ),
    speedBars = Color( 220, 220, 220, 255 ),
}

local function DrawDataBox( text, radius, x, y, w, h )
    RoundedBox( radius, x - w * 0.5, y - h * 0.5, w, h, colors.dataBg )
    SimpleText( text, "GlideHUD", x, y, colors.icon, 1, 1 )
end

local size, x, y
local throttle, needle, speedLerp = 0, 0, 0
local fuel = 1

--- Override this base class function.
function ENT:DrawVehicleHUD( screenW, screenH )
    local playerListWidth = BaseClass.DrawVehicleHUD( self, screenW, screenH )

    if not Config.showHUD then return end

    size = Floor( screenH * 0.3 )
    x = screenW - size - playerListWidth - Floor( screenH * 0.01 )
    y = screenH - size - Floor( screenH * 0.03 )

    local dt = FrameTime()
    local r = size * 0.5

    -- Throttle
    DrawOutlinedCircle( r, x + r, y + r, size * 0.04, colors.bg, 90, 360 )

    throttle = ExpDecay( throttle, Clamp( self:GetEngineThrottle(), 0, 1 ), 20, dt )
    colors.throttleBar.a = 255

    DrawOutlinedCircle( r * 0.985, x + r, y + r, size * 0.025, colors.throttleBar, 89 * throttle, 361 )

    -- Fuel
    local fuelNorm = Clamp( ( self:GetFuel() or 0 ) / 100, 0, 1 )
    fuel = ExpDecay( fuel, fuelNorm, 10, dt )

    local fuelBarColor = colors.fuelBar

    -- Low fuel warning
    if fuelNorm < 0.3 then
        -- Smooth pulse from 0-1
        local pulse = ( math.sin( RealTime() * 6 ) * 0.5 + 0.5 )
        fuelBarColor.a = Lerp( pulse, 60, 255 )
    end

    DrawOutlinedCircle(
        r * 1.1,
        x + r,
        y + r,
        size * 0.04,
        colors.bg,
        90,
        360
    )

    DrawOutlinedCircle(
        r * 1.085,
        x + r,
        y + r,
        size * 0.025,
        colors.fuelBar,
        89 * fuel,
        361
    )

    -- Engine state
    local iconSize = size * 0.11
    local engineHealth = self:GetEngineHealth() or 1

    local engineColor

    if self:IsEngineOn() and engineHealth < 0.4 then
        -- Pulsing yellow warning
        local pulse = math.sin( RealTime() * 6 ) * 0.5 + 0.5
        engineColor = Color(
            255,
            220,
            40,
            Lerp( pulse, 60, 255 )
        )
    elseif self:IsEngineOn() and engineHealth < 0.7 then
        engineColor = Color(
            255,
            220,
            40,
            255
        )
    else
        -- Normal behavior
        engineColor = self:IsEngineOn() and colors.icon or colors.iconDisabled
    end

    DrawIcon(
        x + size - iconSize,
        y + size - iconSize * 0.5,
        "glide/icons/engine.png",
        iconSize,
        engineColor
    )


    -- Engine RPM
    local stream = self.stream
    local meterR = r * 0.9
    local maxRPM = self:GetMaxRPM()

    needle = ExpDecay( needle, self:GetEngineRPM() / maxRPM, 10, dt )

    if stream and stream.isRedlining then
        needle = needle - math.abs( Clamp( math.cos( RealTime() * stream.redlineFrequency ), 0, 1 ) * 0.01 )
    end

    DrawFilledCircle( meterR, x + r, y + r, colors.bg )
    DrawIcon( x + size * 0.5, y + size * 0.5, "glide/speedometer_area.png", meterR * 2, colors.speedBars )
    DrawIcon( x + size * 0.5, y + size * 0.5, "glide/speedometer_needle.png", meterR * 2, colors.icon, 120 - needle * 240 )

    SimpleText( "0", "GlideHUD", x + size * 0.16, y + size * 0.72, colors.icon, 0, 0 )
    SimpleText( Floor( maxRPM ), "GlideHUD", x + size * 0.84, y + size * 0.72, colors.icon, 2, 0 )

    -- Speed
    speedLerp = ExpDecay( speedLerp, self:GetVelocity():Length(), 20, dt )

    -- Convert from Source Units to either km/h or mph
    -- Formula source: https://github.com/wiremod/wire/blob/master/lua/entities/gmod_wire_speedometer.lua
    local speed = Config.useKMH and ( speedLerp * 3600 * 0.0000254 * 0.75 ) or ( speedLerp * 3600 / 63360 * 0.75 )
    local unit = Config.useKMH and " km/h" or " mph"
    local cornerRadius = Floor( screenH * 0.008 )

    DrawDataBox( Floor( speed ) .. unit, cornerRadius, x + size * 0.5, y + size * 0.67, size * 0.35, size * 0.1 )

    -- Current gear
    DrawDataBox( GEAR_LABELS[self:GetGear()] or self:GetGear(), cornerRadius, x + size * 0.5, y + size * 0.78, size * 0.2, size * 0.1 )

    -- Launch control: the car is parked on its brakes with the engine held at
    -- its launch RPM, waiting for the driver to let go of the brake pedal
    if self:GetIsLaunchControlStaged() then
        surface.SetFont( "GlideHUD" )

        local warning = Glide.GetLanguageText( "hud.launch_control" )
        local warningW, warningH = surface.GetTextSize( warning )

        warningW = warningW + screenH * 0.01
        warningH = warningH + screenH * 0.01

        local warningX = x + ( size * 0.5 ) - ( warningW * 0.5 )
        local warningY = y - warningH - size * 0.02

        surface.SetDrawColor( 255, 190, 60, 200 )
        surface.DrawRect( warningX, warningY, warningW, warningH )

        SimpleText( warning, "GlideHUD", warningX + warningW * 0.5, warningY + warningH * 0.5, colors.icon, 1, 1 )
    end
end
