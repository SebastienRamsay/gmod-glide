Glide = Glide or {}

-- Vehicle types
Glide.VEHICLE_TYPE = {
    UNDEFINED = 0,
    CAR = 1,
    MOTORCYCLE = 2,
    HELICOPTER = 3,
    PLANE = 4,
    TANK = 5,
    BOAT = 6
}

-- Transmission types. Set `ENT.TransmissionType` on your vehicle to
-- change how its gearbox behaves. The driver cannot pick this himself,
-- he has to adapt to whatever gearbox the vehicle has.
Glide.TRANSMISSION_TYPE = {
    -- The vehicle shifts by itself. The brake key selects reverse gear.
    AUTOMATIC = 0,

    -- The driver shifts with the number keys (H-pattern), using the clutch
    -- pedal to change gear. Any gear can be selected at any time.
    MANUAL = 1,

    -- The driver shifts one gate at a time with the shift up/down keys
    -- (Reverse - Neutral - 1 - 2 - 3 - ...). The clutch is only needed to
    -- move between reverse/neutral and the first forward gear.
    SEQUENTIAL = 2,

    -- A dual clutch box (DSG): two clutches, one per shaft, so the next gear is
    -- already meshed and waiting on the shaft that is not driving. The driver
    -- treats it like an automatic - there is no clutch pedal, and the shift keys
    -- do nothing - but it swaps gears far quicker, and barely drops the torque
    -- going to the wheels while it does. See Glide.DUAL_CLUTCH_DEFAULTS for how
    -- hard it shifts.
    DUAL_CLUTCH = 3
}

--- Returns true if `wanted` is one of the values in Glide.TRANSMISSION_TYPE.
function Glide.IsValidTransmissionType( wanted )
    for _, transmissionType in pairs( Glide.TRANSMISSION_TYPE ) do
        if transmissionType == wanted then return true end
    end

    return false
end

--- Returns true if a gearbox of this type picks its own gears, and the driver
--- never has to work a clutch pedal or a gate to get the car moving. Manual and
--- sequential boxes need the driver; automatic and dual clutch boxes do not.
function Glide.ShiftsItself( transmissionType )
    return transmissionType == Glide.TRANSMISSION_TYPE.AUTOMATIC
        or transmissionType == Glide.TRANSMISSION_TYPE.DUAL_CLUTCH
end

-- Dual clutch tuning. A car only uses these when its gearbox is a dual clutch
-- box (Glide.TRANSMISSION_TYPE.DUAL_CLUTCH), either because the car sets
-- ENT.TransmissionType itself or because the Transmission Editor gave it one.
--
-- shiftTime  - seconds a swap takes when the gear it wants is already sitting
--              preselected on the idle shaft. Downshifts, skipped gears and
--              reverse take longer than this.
-- torqueFill - 0 to 1, how much of the engine's torque keeps pulling on the
--              wheels while the two clutches cross over. 1 is a seamless shift;
--              0 is the full cut of torque a single clutch automatic makes.
-- revMatch   - 0 to 1, how hard the box blips the engine to the revs of the
--              gear it is picking up. Left low, the shift finishes with the
--              engine in the wrong place and you feel it.
Glide.DUAL_CLUTCH_DEFAULTS = { shiftTime = 0.12, torqueFill = 0.85, revMatch = 0.8 }

-- Dual clutch tuning bounds, shared by the setup function and the editors
Glide.MIN_DUAL_CLUTCH_SHIFT_TIME = 0.02
Glide.MAX_DUAL_CLUTCH_SHIFT_TIME = 0.6

--- Returns a copy of the dual clutch values a car starts with.
function Glide.GetDualClutchDefaults()
    local defaults = Glide.DUAL_CLUTCH_DEFAULTS

    return { shiftTime = defaults.shiftTime, torqueFill = defaults.torqueFill, revMatch = defaults.revMatch }
end

-- Differential types. Set `ENT.DifferentialType` on your car to change how the
-- torque of an axle is split between its wheels. The Transmission Editor tool
-- can also change this, and tune the clutch pack, per vehicle.
Glide.DIFFERENTIAL_TYPE = {
    -- Open differential. Both wheels of an axle get the same amount of torque
    -- and whichever one finds the least grip is the one that ends up spinning.
    -- This is how Glide has always handled car axles.
    OPEN = 0,

    -- Limited slip differential. A clutch pack that starts moving torque from
    -- the wheel that is spinning to the wheel that is gripping.
    LIMITED_SLIP = 1,

    -- Locked differential. The axle locks up and drags both wheels towards the
    -- same speed, so whatever wheel has grip is the one that pulls the car.
    LOCKED = 2,

    -- Welded differential. The axle is one solid piece of metal: both wheels
    -- always turn at exactly the same speed and the whole axle's torque can go
    -- through a single wheel. It pulls hard, but it cannot let one wheel turn
    -- faster than the other, so cornering flat out pushes the car straight.
    WELDED = 3
}

-- Where the tuning sliders start when a differential type is picked.
-- lockup   - 0 to 1, how eagerly the diff fights a difference in speed between
--            the wheels of its axle
-- transfer - 0 to 1, what share of an axle's torque the diff may move from one
--            wheel to another
-- preload  - torque the diff moves even when its wheels match speeds
--
-- A limited slip diff is meant to be hardly there in a normal corner, and only
-- really show up when one wheel has nothing to push against, so it starts well
-- short of a locker. Push `transfer` up for a more aggressive clutch pack.
Glide.DIFFERENTIAL_DEFAULTS = {
    [Glide.DIFFERENTIAL_TYPE.OPEN]         = { lockup = 0,    transfer = 0,   preload = 0 },
    [Glide.DIFFERENTIAL_TYPE.LIMITED_SLIP] = { lockup = 0.35, transfer = 0.45, preload = 300 },
    [Glide.DIFFERENTIAL_TYPE.LOCKED]       = { lockup = 0.85, transfer = 1,   preload = 1500 },
    [Glide.DIFFERENTIAL_TYPE.WELDED]       = { lockup = 1,    transfer = 1,   preload = 3000 }
}

-- Upper bound for the preload tuning variable
Glide.MAX_DIFFERENTIAL_PRELOAD = 10000

--- Returns true if `wanted` is one of the values in Glide.DIFFERENTIAL_TYPE.
function Glide.IsValidDifferentialType( wanted )
    for _, differentialType in pairs( Glide.DIFFERENTIAL_TYPE ) do
        if differentialType == wanted then return true end
    end

    return false
end

--- Returns a copy of the default tuning for `wanted`, falling back to an open
--- differential when the type doesn't exist.
function Glide.GetDifferentialDefaults( wanted )
    local defaults = Glide.DIFFERENTIAL_DEFAULTS[wanted]
        or Glide.DIFFERENTIAL_DEFAULTS[Glide.DIFFERENTIAL_TYPE.OPEN]

    return { lockup = defaults.lockup, transfer = defaults.transfer, preload = defaults.preload }
end

-- Launch control. The driver holds the brake and the throttle at the same time
-- from a standstill: the car sits on its brakes with the engine held at its
-- launch RPM, and takes off with a shove the moment the brake comes off.
-- Cars start without it - set ENT.LaunchControl = true on cars that have it, or
-- switch it on with the Transmission Editor tool.
--
-- rpm      - 0.3 to 1, what fraction of the redline the engine is held at while
--            the launch is staged
-- boost    - 0.5 to 2, torque multiplier for the launch itself; 1 means the
--            launch gets no shove at all, which is a useful way to keep a
--            high powered car from lighting up its tyres off the line
-- duration - how many seconds that shove lasts once the brake is let go
Glide.LAUNCH_CONTROL_DEFAULTS = { rpm = 0.8, boost = 1.3, duration = 1.5 }

-- Launch control tuning bounds, shared by the setup function and the editors
Glide.MIN_LAUNCH_CONTROL_RPM = 0.3
Glide.MAX_LAUNCH_CONTROL_RPM = 1
Glide.MIN_LAUNCH_CONTROL_BOOST = 0.5
Glide.MAX_LAUNCH_CONTROL_BOOST = 2
Glide.MIN_LAUNCH_CONTROL_DURATION = 0.2
Glide.MAX_LAUNCH_CONTROL_DURATION = 5

--- Returns a copy of the launch control values a car starts with.
function Glide.GetLaunchControlDefaults()
    local defaults = Glide.LAUNCH_CONTROL_DEFAULTS

    return { rpm = defaults.rpm, boost = defaults.boost, duration = defaults.duration }
end

-- Afterfire. The exhaust pops and bangs while the engine is being driven by the
-- wheels instead of by the throttle - lifting off, or braking with the revs up.
-- Off by default: cars that want it set ENT.Afterfire = true, or get it from the
-- Transmission Editor tool.
--
-- intensity - 0 to 1, how loud the pops are, how many come out of a single
--             lift of the throttle, and how fast they follow each other
Glide.AFTERFIRE_DEFAULTS = { intensity = 0.5 }

-- Afterfire tuning bounds
Glide.MIN_AFTERFIRE_INTENSITY = 0
Glide.MAX_AFTERFIRE_INTENSITY = 1

-- Max. seats a single vehicle can have
Glide.MAX_SEATS = 10

-- Explosions are only transmitted to nearby players
Glide.MAX_EXPLOSION_DISTANCE = 15000

-- Explosion types
Glide.EXPLOSION_TYPE = {
    MISSILE = 0,
    VEHICLE = 1,
    TURRET = 2,
    FIREWORK = 3
}

-- Used to notify clients about incoming lock-on/missiles
Glide.DANGER_TYPE = {
    LOCK_ON = 1,
    MISSILE = 2
}

-- Enable lock-on for these entity classes
Glide.LOCKON_WHITELIST = {
    ["base_glide"] = true,
    ["base_glide_car"] = true,
    ["base_glide_tank"] = true,
    ["base_glide_aircraft"] = true,
    ["base_glide_heli"] = true,
    ["base_glide_plane"] = true,
    ["base_glide_boat"] = true,
    ["base_glide_motorcycle"] = true,
    ["base_glide_plane_vtol"] = true,
    ["prop_vehicle_prisoner_pod"] = true
}

-- Do not lock on these entity classes
Glide.LOCKON_BLACKLIST = {
    ["glide_wheel"] = true,
}

-- Mouse flying control modes
Glide.MOUSE_FLY_MODE = {
    AIM = 0,        -- Point-to-aim
    DIRECT = 1,     -- Control movement directly
    CAMERA = 2      -- Free camera
}

-- Mouse steering control modes
Glide.MOUSE_STEER_MODE = {
    DISABLED = 0,   -- Use keyboard only
    AIM = 1,        -- Steer towards aim direction
    DIRECT = 2      -- Control movement directly
}

-- Default color for vehicle lights
Glide.DEFAULT_HEADLIGHT_COLOR = Color( 255, 231, 176 )
Glide.DEFAULT_TURN_SIGNAL_COLOR = Color( 255, 164, 45 )
Glide.DEFAULT_SIREN_COLOR_A = Color( 255, 0, 0 )
Glide.DEFAULT_SIREN_COLOR_B = Color( 0, 0, 255 )

if SERVER then
    -- Surface grip multipliers for wheels
    Glide.SURFACE_GRIP = {
        [MAT_DIRT] = 0.9,
        [MAT_SNOW] = 0.8,
        [MAT_SAND] = 0.9,
        [MAT_FOLIAGE] = 0.9,
        [MAT_SLOSH] = 0.8,
        [MAT_GRASS] = 0.9,
        [MAT_GLASS] = 0.9
    }

    -- Surface rolling resistance multipliers for wheels
    Glide.SURFACE_RESISTANCE = {
        [MAT_DIRT] = 0.2,
        [MAT_SAND] = 0.2,
        [MAT_SNOW] = 0.2,
        [MAT_GRASS] = 0.15,
        [MAT_FOLIAGE] = 0.15
    }
end

if CLIENT then
    Glide.THEME_COLOR = Color( 56, 113, 179 )

    -- Vehicle camera types
    Glide.CAMERA_TYPE = {
        CAR = 0,
        TURRET = 1,
        AIRCRAFT = 2
    }

    -- Surfaces that can generate tire roll marks
    Glide.ROLL_MARK_SURFACES = {
        [MAT_DIRT] = true,
        [MAT_SNOW] = true,
        [MAT_SAND] = true,
        [MAT_FOLIAGE] = true,
        [MAT_GRASS] = true
    }

    -- Wheel surface sounds
    Glide.WHEEL_SOUNDS = {}

    Glide.WHEEL_SOUNDS.ROLL_VOLUME = {
        [MAT_METAL] = 1,
        [MAT_GRATE] = 1,
        [MAT_WOOD] = 1,
        [MAT_SNOW] = 0.5,
        [MAT_DIRT] = 0.6,
        [MAT_SAND] = 0.7,
        [MAT_FOLIAGE] = 0.7,
        [MAT_GRASS] = 0.7,
    }

    Glide.WHEEL_SOUNDS.ROLL = {
        [MAT_DIRT] = "glide/wheels/roll_dirt.wav",
        [MAT_GRATE] = "glide/wheels/roll_metal.wav",
        [MAT_SNOW] = "glide/wheels/roll_dirt.wav",
        [MAT_PLASTIC] = "physics/plastic/plastic_barrel_scrape_rough_loop1.wav",
        [MAT_METAL] = "glide/wheels/roll_metal.wav",
        [MAT_SAND] = "glide/wheels/roll_sand.wav",
        [MAT_FOLIAGE] = "glide/wheels/roll_foliage.wav",
        [MAT_SLOSH] = "glide/wheels/roll_road_wet.wav",
        [MAT_GRASS] = "glide/wheels/roll_grass.wav",
        [MAT_VENT] = "ambient/machines/wall_ambient_loop1.wav",
        [MAT_WOOD] = "glide/wheels/roll_wood.wav"
    }

    Glide.WHEEL_SOUNDS.ROLL_SLOW = {
        [MAT_DEFAULT] = "glide/wheels/roll_road_slow.wav",
        [MAT_CONCRETE] = "glide/wheels/roll_road_slow.wav",
        [MAT_TILE] = "glide/wheels/roll_road_slow.wav",
        [MAT_GRASS] = "glide/wheels/roll_dirt_slow.wav",
        [MAT_DIRT] = "glide/wheels/roll_dirt_slow.wav",
        [MAT_SAND] = "glide/wheels/roll_dirt_slow.wav",
        [MAT_SNOW] = "glide/wheels/roll_dirt_slow.wav"
    }

    Glide.WHEEL_SOUNDS.SIDE_SLIP = {
        [MAT_DEFAULT] = "glide/wheels/side_skid_road_1.wav",
        [MAT_CONCRETE] = "glide/wheels/side_skid_road_1.wav",
        [MAT_TILE] = "glide/wheels/side_skid_road_1.wav",
        [MAT_DIRT] = "glide/wheels/side_skid_dirt.wav",
        [MAT_SNOW] = "physics/body/body_medium_scrape_smooth_loop1.wav",
        [MAT_PLASTIC] = "physics/plastic/plastic_barrel_scrape_smooth_loop1.wav",
        [MAT_SAND] = "physics/body/body_medium_scrape_rough_loop1.wav",
        [MAT_FOLIAGE] = "physics/cardboard/cardboard_box_scrape_rough_loop1.wav",
        [MAT_SLOSH] = "glide/wheels/side_skid_road_wet.wav",
        [MAT_GRASS] = "glide/wheels/side_skid_dirt.wav",
        [MAT_VENT] = "physics/metal/metal_box_scrape_smooth_loop1.wav",
        [MAT_WOOD] = "glide/wheels/side_skid_road_1.wav",
        [MAT_GLASS] = "physics/metal/metal_grenade_scrape_rough_loop1.wav"
    }

    Glide.WHEEL_SOUNDS.FORWARD_SLIP = {
        [MAT_DEFAULT] = "glide/wheels/torque_skid_road.wav",
        [MAT_DIRT] = "physics/body/body_medium_scrape_smooth_loop1.wav",
        [MAT_SNOW] = "physics/body/body_medium_scrape_smooth_loop1.wav",
        [MAT_PLASTIC] = "physics/plastic/plastic_barrel_scrape_smooth_loop1.wav",
        [MAT_SAND] = "physics/body/body_medium_scrape_rough_loop1.wav",
        [MAT_FOLIAGE] = "physics/cardboard/cardboard_box_scrape_rough_loop1.wav",
        [MAT_SLOSH] = "glide/wheels/side_skid_road_wet.wav",
        [MAT_GRASS] = "physics/body/body_medium_scrape_smooth_loop1.wav",
        [MAT_VENT] = "physics/metal/metal_box_scrape_smooth_loop1.wav",
        [MAT_WOOD] = "glide/wheels/side_skid_wood.wav",
        [MAT_GLASS] = "physics/metal/metal_grenade_scrape_rough_loop1.wav"
    }

    Glide.CAMERA_CALC_VIEW_HOOKS = {
        ["SimpleTP.Camera.View"] = true, -- https://steamcommunity.com/sharedfiles/filedetails/?id=207948202
        ["THIRDPERSON.viewThirdperson"] = true -- https://www.gmodstore.com/market/view/thirdperson-an-advanced-third-person-suite
    }
end

if SERVER then
    -- Damage multiplier convars
    CreateConVar( "glide_bullet_damage_multiplier", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "Damage multiplier for bullets hitting Glide vehicles.", 0, 10 )
    CreateConVar( "glide_blast_damage_multiplier", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "Damage multiplier for explosions hitting Glide vehicles.", 0, 10 )
    CreateConVar( "glide_physics_damage_multiplier", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "Damage multiplier taken by Glide vehicles after colliding against things that are not the world.", 0, 10 )
    CreateConVar( "glide_world_physics_damage_multiplier", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "Damage multiplier taken by Glide vehicles after colliding against the world.", 0, 10 )
    CreateConVar( "glide_global_damage_multiplier", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY, "Multiplier for damage taken from any source (except collisions).", 0, 10 )
    CreateConVar( "glide_player_collision_damage_multiplier", "0.5", FCVAR_ARCHIVE + FCVAR_NOTIFY, "Damage multiplier for players inside vehicles taking damage from hard collisions.", 0, 2 )
end

-- Toggles
CreateConVar( "glide_pacifist_mode", "0", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "When set to 1, disables VSWEPs and vehicle turrets.", 0, 1 )
CreateConVar( "glide_allow_gravity_gun_punt", "0", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "When set to 1, allows players to push vehicles with the Gravity Gun.", 0, 1 )
CreateConVar( "glide_enable_damage_player_on_collision", "0", FCVAR_ARCHIVE + FCVAR_REPLICATED, "Whether players inside vehicles can take damage from hard collisions.", 0, 1 )
CreateConVar( "glide_always_can_enter_locked_vehicles", "0", FCVAR_ARCHIVE + FCVAR_REPLICATED, "Whether players can enter locked vehicles they don't own.", 0, 1 )
CreateConVar( "glide_allow_player_weapons_in_vehicle", "0", FCVAR_ARCHIVE + FCVAR_REPLICATED, "Allows player to use their own weapons in a vehicle.", 0, 1 )

-- Sandbox limits
cleanup.Register( "glide_vehicles" )
cleanup.Register( "glide_trailers" )
cleanup.Register( "glide_standalone_turrets" )
cleanup.Register( "glide_missile_launchers" )
cleanup.Register( "glide_projectile_launchers" )
cleanup.Register( "glide_flare_launchers" )

CreateConVar( "sbox_maxglide_vehicles", "5", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Max. number of Glide vehicles that one player can have", 0 )
CreateConVar( "sbox_maxglide_trailers", "5", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Max. number of Glide trailers that one player can have (separate from sbox_maxglide_vehicles)", 0 )

CreateConVar( "sbox_maxglide_standalone_turrets", "5", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Max. number of Glide Turrets that one player can have", 0 )
CreateConVar( "sbox_maxglide_missile_launchers", "5", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Max. number of Glide Missile Launchers that one player can have", 0 )
CreateConVar( "sbox_maxglide_projectile_launchers", "5", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Max. number of Glide Projectile Launchers that one player can have", 0 )
CreateConVar( "sbox_maxglide_engine_stream_chips", "3", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Max. number of Glide Engine Stream Chips that one player can have", 0 )
CreateConVar( "sbox_maxglide_repair_rays", "3", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Max. number of Glide Repair Rays that one player can have", 0 )

-- Turret tool convars
CreateConVar( "glide_turret_explosive_allow", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Allows Glide Turrets to use explosive bullets.", 0, 1 )
CreateConVar( "glide_turret_max_damage", "50", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Maximum damage dealt per bullet for Glide Turrets.", 0 )
CreateConVar( "glide_turret_min_delay", "0.02", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Minimum delay allowed for Glide Turrets.", 0, 1 )

-- Missile launcher tool convars
CreateConVar( "glide_missile_launcher_min_delay", "0.5", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Minimum delay allowed for Glide Missile Launchers.", 0.1, 5 )
CreateConVar( "glide_missile_launcher_max_lifetime", "10", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Maximum missile flight time allowed for Glide Missile Launchers.", 1 )
CreateConVar( "glide_missile_launcher_max_radius", "500", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Maximum radius from explosions created by Glide Missile Launchers.", 10 )
CreateConVar( "glide_missile_launcher_max_damage", "200", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Maximum damage dealt by explosions from Glide Missile Launchers.", 1 )

-- Projectile launcher tool convars
CreateConVar( "glide_projectile_launcher_min_delay", "0.5", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Minimum delay allowed for Glide Projectile Launchers.", 0.1, 5 )
CreateConVar( "glide_projectile_launcher_max_lifetime", "10", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Maximum projectile flight time allowed for Glide Projectile Launchers.", 1 )
CreateConVar( "glide_projectile_launcher_max_radius", "500", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Maximum radius from explosions created by Glide Projectile Launchers.", 10 )
CreateConVar( "glide_projectile_launcher_max_damage", "200", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Maximum damage dealt by explosions from Glide Projectile Launchers.", 1 )

-- Flare launcher tool convars
CreateConVar( "sbox_maxglide_flare_launchers", "3", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Max. number of Glide Flare Launchers that one player can have", 0 )
CreateConVar( "glide_flare_launcher_min_delay", "5.0", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Minimum delay allowed for Glide Flare Launchers.", 0.05, 60 )
CreateConVar( "glide_flare_launcher_max_force", "3000", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Maximum launch force allowed for Glide Flare Launchers.", 100000 )

-- Repair Ray tool convars
CreateConVar( "glide_repair_ray_max_capacity", "600", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Maximum amount of HP that Glide Repair Rays can hold.", 1, 10000 )
CreateConVar( "glide_repair_ray_output_per_second", "50", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "How fast to output HP from the Glide Repair Rays, per second.", 1, 1000 )
CreateConVar( "glide_repair_ray_refill_per_second", "10", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "How fast to replenish the HP of Glide Repair Rays, per second.", 1, 1000 )

-- Gib convars
CreateConVar( "glide_gib_lifetime", "8", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "Lifetime of Glide Gibs, 0 for no despawning.", 0 )
CreateConVar( "glide_gib_enable_collisions", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "When set to 0, gibs wont collide with players/props.", 0, 1 )

-- Ragdoll convars
CreateConVar( "glide_ragdoll_enable", "1", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "When set to 0, players will not be ragdolled when unsuccessfully falling out of vehicles.", 0, 1 )
CreateConVar( "glide_ragdoll_max_time", "10", FCVAR_ARCHIVE + FCVAR_NOTIFY + FCVAR_REPLICATED, "The max. amount of time a player can stay ragdolled. Set to 0 for infinite.", 0 )

list.Set( "ContentCategoryIcons", "Glide", "materials/glide/icons/car.png" )

do
    local COLOR_TAG = Color( 255, 255, 255 )
    local COLOR_SV = Color( 3, 169, 244 )
    local COLOR_CL = Color( 222, 169, 9 )

    function Glide.Print( str, ... )
        MsgC( COLOR_TAG, "[", SERVER and COLOR_SV or COLOR_CL, "Glide", COLOR_TAG, "] ", string.format( str, ... ), "\n" )
    end
end

do
    local isDeveloperActive = false

    function Glide.GetDevMode()
        return isDeveloperActive
    end

    -- Using `cvars.AddChangeCallback` was unreliable serverside,
    -- so we will check it periodically instead.
    local cvarDeveloper = GetConVar( "developer" )
    isDeveloperActive = cvarDeveloper:GetBool()

    timer.Create( "Glide.CheckDeveloperConvar", 1, 0, function()
        isDeveloperActive = cvarDeveloper:GetBool()
    end )
end

function Glide.PrintDev( str, ... )
    if Glide.GetDevMode() then
        Glide.Print( str, ... )
    end
end

function Glide.ValidateNumber( v, min, max, default )
    return math.Clamp( tonumber( v ) or default, min, max )
end

function Glide.SetNumber( t, k, v, min, max, default )
    t[k] = Glide.ValidateNumber( v, min, max, default )
end

function Glide.ToJSON( t, prettyPrint )
    return util.TableToJSON( t, prettyPrint )
end

function Glide.FromJSON( s )
    if type( s ) ~= "string" or s == "" then
        return {}
    end

    return util.JSONToTable( s ) or {}
end

function Glide.LoadDataFile( path )
    return file.Read( path, "DATA" )
end

function Glide.SaveDataFile( path, data )
    Glide.Print( "%s: writing %s", path, string.NiceSize( string.len( data ) ) )
    file.Write( path, data )
end

do
    local EntityMeta = FindMetaTable( "Entity" )
    local GetTable = EntityMeta.GetTable
    local IsVehicle = Glide._OriginalEntityIsVehicle or EntityMeta.IsVehicle
    Glide._OriginalEntityIsVehicle = IsVehicle

    --- Override `Entity:IsVehicle` to return `true` on Glide vehicles.
    function EntityMeta:IsVehicle()
        local tab = GetTable( self )
        return tab and tab.IsGlideVehicle or IsVehicle( self )
    end
end

function Glide.IncludeDir( dirPath, doInclude, doTransfer )
    local files = file.Find( dirPath .. "*.lua", "LUA" )
    local path

    for _, fileName in ipairs( files ) do
        path = dirPath .. fileName

        if doInclude then
            Glide.PrintDev( "Including file: %s", path )
            include( path )
        end

        if doTransfer then
            AddCSLuaFile( path )
        end
    end
end

if SERVER then
    -- resource.AddWorkshop( "3389728250" )

    -- Shared files
    Glide.IncludeDir( "glide/", true, true )

    -- Server-only files
    Glide.IncludeDir( "glide/server/", true, false )

    -- Client-only files
    AddCSLuaFile( "includes/modules/styled_theme.lua" )
    AddCSLuaFile( "includes/modules/styled_theme_tabbed_frame.lua" )
    AddCSLuaFile( "includes/modules/styled_theme_file_browser.lua" )

    Glide.IncludeDir( "glide/client/", false, true )
    Glide.IncludeDir( "glide/client/vgui/", false, true )
end

if CLIENT then
    -- Make these tables are available before we load everything
    Glide.Config = Glide.Config or {}
    Glide.Camera = Glide.Camera or {}
    Glide.WebAudio = Glide.WebAudio or {}

    -- Shared files
    Glide.IncludeDir( "glide/", true, false )

    -- UI theme library
    require( "styled_theme" )
    require( "styled_theme_tabbed_frame" )
    require( "styled_theme_file_browser" )

    StyledTheme.RegisterFont( "GlideSelectedWeapon", 0.018, {
        font = "Roboto",
        weight = 500,
    } )

    StyledTheme.RegisterFont( "GlideNotification", 0.022, {
        font = "Roboto",
        weight = 500,
    } )

    StyledTheme.RegisterFont( "GlideHUD", 0.022, {
        font = "Roboto",
        weight = 400,
    } )

    -- Client-only files
    Glide.IncludeDir( "glide/client/", true, false )
    Glide.IncludeDir( "glide/client/vgui/", true, false )
end

-- Automatically include files under
-- `lua/glide/autoload/`, on both server and client.
Glide.IncludeDir( "glide/autoload/", true, true )

Glide.InitializeVSWEPS()
