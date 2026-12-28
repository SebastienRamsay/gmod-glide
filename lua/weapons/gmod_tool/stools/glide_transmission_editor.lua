TOOL.Category = "Glide"
TOOL.Name = "#tool.glide_transmission_editor.name"

TOOL.Information = {
    { name = "left" },
    { name = "right" },
    { name = "reload" },
}

TOOL.ClientConVar = {
    gearlist = "-1=2.5,1=2.8,2=1.7,3=1.2,4=0.9,5=0.75,6=0.7",
    type = 0,

    -- Differential settings. See Glide.DIFFERENTIAL_DEFAULTS for why each type
    -- starts with the values it does.
    diff_type = 0,
    diff_lockup = 0.35,
    diff_transfer = 0.45,
    diff_preload = 300,

    -- Dual clutch gearbox settings. Only cars whose gearbox is a dual clutch
    -- box use these. See Glide.DUAL_CLUTCH_DEFAULTS.
    dct_shift_time = 0.12,
    dct_torque_fill = 0.85,
    dct_rev_match = 0.8,

    -- Launch control and afterfire settings. See Glide.LAUNCH_CONTROL_DEFAULTS
    -- and Glide.AFTERFIRE_DEFAULTS.
    launch_control = 0,
    launch_rpm = 0.8,
    launch_boost = 1.3,
    launch_duration = 1.5,

    afterfire = 0,
    afterfire_intensity = 0.5
}

-- Labels for Glide.TRANSMISSION_TYPE
local TRANSMISSION_TYPES = {
    { value = 0, label = "#tool.glide_transmission_editor.type.auto" },
    { value = 1, label = "#tool.glide_transmission_editor.type.manual" },
    { value = 2, label = "#tool.glide_transmission_editor.type.sequential" },
    { value = 3, label = "#tool.glide_transmission_editor.type.dual_clutch" }
}

-- Labels for Glide.DIFFERENTIAL_TYPE
local DIFFERENTIAL_TYPES = {
    { value = 0, label = "#tool.glide_transmission_editor.diff_type.open" },
    { value = 1, label = "#tool.glide_transmission_editor.diff_type.limited_slip" },
    { value = 2, label = "#tool.glide_transmission_editor.diff_type.locked" },
    { value = 3, label = "#tool.glide_transmission_editor.diff_type.welded" }
}

-- Use custom logic to handle parsing/stringifying the gear list
local function GearListToString( gears )
    gears = Glide.ValidateTransmissionData( gears )

    local parts = {}
    local index = 0

    for gear, ratio in SortedPairs( gears ) do
        index = index + 1
        parts[index] = gear .. "=" .. ratio
    end

    return table.concat( parts, "," )
end

local function StringToGearList( str )
    if str:len() < 2 then return {} end

    local parts = string.Explode( ",", str, false )
    local gears = {}

    for _, part in ipairs( parts ) do
        local sides = string.Explode( "=", part, false )
        local gear = tonumber( sides[1] )
        local ratio = tonumber( sides[2] )

        if gear and ratio then
            gears[gear] = ratio
        end
    end

    return Glide.ValidateTransmissionData( gears )
end

local IsValid = IsValid

local function IsGlideVehicleWithTransmission( ent )
    return IsValid( ent ) and ent.IsGlideVehicle and ent.GetGear
end

local ApplyTransmissionData

if SERVER then
    ApplyTransmissionData = function( _ply, ent, data )
        if not IsGlideVehicleWithTransmission( ent ) then return false end

        -- Make sure we've valid transmission data
        data = Glide.ValidateTransmissionData( data )

        duplicator.ClearEntityModifier( ent, "glide_transmission_overrides" )

        if data[1] then
            duplicator.StoreEntityModifier( ent, "glide_transmission_overrides", data )
        end

        ent:UpdateGearList()

        return true
    end

    duplicator.RegisterEntityModifier( "glide_transmission_overrides", ApplyTransmissionData )
end

local function GetGlideVehicle( trace )
    local ent = trace.Entity

    if IsGlideVehicleWithTransmission( ent ) then
        return ent
    end

    return false
end

function TOOL:LeftClick( trace )
    local vehicle = GetGlideVehicle( trace )
    if not vehicle then return false end

    if SERVER then
        -- Which gearbox this car has. Drivers cannot pick this themselves, so
        -- it is a property of the vehicle, set here by whoever made the car.
        local defaultType = vehicle.TransmissionType or Glide.TRANSMISSION_TYPE.AUTOMATIC
        local transmissionType = math.Round( self:GetClientNumber( "type", defaultType ) )

        if not Glide.IsValidTransmissionType( transmissionType ) then
            transmissionType = defaultType
        end

        vehicle:SetTransmissionType( transmissionType )

        -- Same goes for the differential. Only cars have one: boats, tanks and
        -- motorcycles put their power on the ground some other way.
        if vehicle.SetupDifferential then
            local defaultDiffType = vehicle.DifferentialType or Glide.DIFFERENTIAL_TYPE.OPEN
            local differentialType = math.Round( self:GetClientNumber( "diff_type", defaultDiffType ) )

            if not Glide.IsValidDifferentialType( differentialType ) then
                differentialType = defaultDiffType
            end

            vehicle:SetupDifferential( differentialType, {
                lockup = self:GetClientNumber( "diff_lockup" ),
                transfer = self:GetClientNumber( "diff_transfer" ),
                preload = self:GetClientNumber( "diff_preload" )
            } )
        end

        -- A dual clutch box has a tune of its own: how quick its swaps are, how
        -- much torque keeps coming through them, and whether it blips the revs.
        -- Cars with any other gearbox ignore it.
        if vehicle.SetupDualClutch then
            vehicle:SetupDualClutch( {
                shiftTime = self:GetClientNumber( "dct_shift_time" ),
                torqueFill = self:GetClientNumber( "dct_torque_fill" ),
                revMatch = self:GetClientNumber( "dct_rev_match" )
            } )
        end

        -- Launch control and the afterfire tune are options on the car too, so
        -- they are set here the same way
        if vehicle.SetupLaunchControl then
            vehicle:SetupLaunchControl(
                self:GetClientNumber( "launch_control" ) > 0,
                {
                    rpm = self:GetClientNumber( "launch_rpm" ),
                    boost = self:GetClientNumber( "launch_boost" ),
                    duration = self:GetClientNumber( "launch_duration" )
                }
            )
        end

        if vehicle.SetupAfterfire then
            vehicle:SetupAfterfire(
                self:GetClientNumber( "afterfire" ) > 0,
                self:GetClientNumber( "afterfire_intensity" )
            )
        end

        local data = self:GetClientInfo( "gearlist" )
        data = StringToGearList( data )
        return ApplyTransmissionData( self:GetOwner(), vehicle, data )
    end

    return true
end

function TOOL:RightClick( trace )
    local vehicle = GetGlideVehicle( trace )
    if not vehicle then return false end

    if SERVER then
        local owner = self:GetOwner()
        local gears = vehicle:GetGearList()
        gears = GearListToString( gears )

        owner:ConCommand( "glide_transmission_editor_gearlist " .. gears )

        if vehicle.GetDifferentialType then
            owner:ConCommand( "glide_transmission_editor_diff_lockup " .. vehicle:GetDifferentialLockup() )
            owner:ConCommand( "glide_transmission_editor_diff_transfer " .. vehicle:GetDifferentialTransfer() )
            owner:ConCommand( "glide_transmission_editor_diff_preload " .. vehicle:GetDifferentialPreload() )
        end

        owner:ConCommand( "glide_transmission_editor_type " .. vehicle:GetTransmissionType() )

        if vehicle.GetDifferentialType then
            owner:ConCommand( "glide_transmission_editor_diff_type " .. vehicle:GetDifferentialType() )
        end

        if vehicle.GetDualClutchTuning then
            local dualClutch = vehicle:GetDualClutchTuning()

            owner:ConCommand( "glide_transmission_editor_dct_shift_time " .. dualClutch.shiftTime )
            owner:ConCommand( "glide_transmission_editor_dct_torque_fill " .. dualClutch.torqueFill )
            owner:ConCommand( "glide_transmission_editor_dct_rev_match " .. dualClutch.revMatch )
        end

        if vehicle.GetLaunchControl then
            owner:ConCommand( "glide_transmission_editor_launch_control " .. ( vehicle:GetLaunchControl() and 1 or 0 ) )
            owner:ConCommand( "glide_transmission_editor_launch_rpm " .. vehicle:GetLaunchControlRPM() )
            owner:ConCommand( "glide_transmission_editor_launch_boost " .. vehicle:GetLaunchControlBoost() )
            owner:ConCommand( "glide_transmission_editor_launch_duration " .. vehicle:GetLaunchControlDuration() )
        end

        if vehicle.GetAfterfire then
            owner:ConCommand( "glide_transmission_editor_afterfire " .. ( vehicle:GetAfterfire() and 1 or 0 ) )
            owner:ConCommand( "glide_transmission_editor_afterfire_intensity " .. vehicle:GetAfterfireIntensity() )
        end

        -- Rebuild the tool panel with whatever was just copied. Only needed
        -- because a cvar that ends up with the value it already had doesn't
        -- tell the panel anything changed.
        owner:ConCommand( "glide_transmission_editor_refresh" )
    end

    return true
end

function TOOL:Reload( trace )
    local vehicle = GetGlideVehicle( trace )
    if not vehicle then return false end

    if SERVER then
        duplicator.ClearEntityModifier( vehicle, "glide_transmission_overrides" )
        vehicle:UpdateGearList()

        -- Put the gearbox the car was made with back
        local defaultType = vehicle.TransmissionType or Glide.TRANSMISSION_TYPE.AUTOMATIC
        vehicle:SetTransmissionType( defaultType )
        self:GetOwner():ConCommand( "glide_transmission_editor_type " .. defaultType )

        -- ...and the differential
        if vehicle.SetupDifferential then
            local defaultDiffType = vehicle.DifferentialType or Glide.DIFFERENTIAL_TYPE.OPEN
            local defaults = Glide.GetDifferentialDefaults( defaultDiffType )

            vehicle:SetupDifferential( defaultDiffType )

            local owner = self:GetOwner()
            owner:ConCommand( "glide_transmission_editor_diff_lockup " .. defaults.lockup )
            owner:ConCommand( "glide_transmission_editor_diff_transfer " .. defaults.transfer )
            owner:ConCommand( "glide_transmission_editor_diff_preload " .. defaults.preload )
            owner:ConCommand( "glide_transmission_editor_diff_type " .. defaultDiffType )
            owner:ConCommand( "glide_transmission_editor_refresh" )
        end

        -- ...and the dual clutch tune. A car that is not a dual clutch box still
        -- gets its sliders back to sane values, so the tool never shows a tune
        -- the car is not running.
        if vehicle.SetupDualClutch then
            vehicle:SetupDualClutch( vehicle.DualClutchDefaults )

            local owner = self:GetOwner()
            local dualClutch = vehicle:GetDualClutchTuning()

            owner:ConCommand( "glide_transmission_editor_dct_shift_time " .. dualClutch.shiftTime )
            owner:ConCommand( "glide_transmission_editor_dct_torque_fill " .. dualClutch.torqueFill )
            owner:ConCommand( "glide_transmission_editor_dct_rev_match " .. dualClutch.revMatch )
        end

        -- ...and the launch control and afterfire tunes. Whatever the car was
        -- built with is what they go back to.
        if vehicle.SetupLaunchControl then
            vehicle:SetupLaunchControl( vehicle.LaunchControl == true, vehicle.LaunchControlDefaults )

            local owner = self:GetOwner()
            owner:ConCommand( "glide_transmission_editor_launch_control " .. ( vehicle:GetLaunchControl() and 1 or 0 ) )
            owner:ConCommand( "glide_transmission_editor_launch_rpm " .. vehicle:GetLaunchControlRPM() )
            owner:ConCommand( "glide_transmission_editor_launch_boost " .. vehicle:GetLaunchControlBoost() )
            owner:ConCommand( "glide_transmission_editor_launch_duration " .. vehicle:GetLaunchControlDuration() )
        end

        if vehicle.SetupAfterfire then
            vehicle:SetupAfterfire( vehicle.Afterfire == true, vehicle.AfterfireDefaults and vehicle.AfterfireDefaults.intensity )

            local owner = self:GetOwner()
            owner:ConCommand( "glide_transmission_editor_afterfire " .. ( vehicle:GetAfterfire() and 1 or 0 ) )
            owner:ConCommand( "glide_transmission_editor_afterfire_intensity " .. vehicle:GetAfterfireIntensity() )
        end
    end

    return true
end

if not CLIENT then return end

-- The differential tuning sliders, and the convars they are bound to
local DIFF_TUNING_CVARS = {
    lockup = "glide_transmission_editor_diff_lockup",
    transfer = "glide_transmission_editor_diff_transfer",
    preload = "glide_transmission_editor_diff_preload"
}

-- The dual clutch tuning sliders, and the convars they are bound to
local DCT_TUNING_CVARS = {
    shiftTime = "glide_transmission_editor_dct_shift_time",
    torqueFill = "glide_transmission_editor_dct_torque_fill",
    revMatch = "glide_transmission_editor_dct_rev_match"
}

--- Move a set of tuning sliders to `tuning`, then rebuild the panel so the
--- sliders show the new values.
local function SetTuningCvars( cvarNames, tuning )
    Glide._isChangingTransmissionToolCvar = true

    for key, cvarName in pairs( cvarNames ) do
        local cvar = GetConVar( cvarName )

        if cvar then
            cvar:SetFloat( tuning[key] )
        end
    end

    Glide._isChangingTransmissionToolCvar = nil

    Glide.RefreshTransmissionToolPanel()
end

function Glide.RefreshTransmissionToolPanel()
    local panel = Glide.transmissionToolPanel
    if not IsValid( panel ) then return end

    panel:Clear()
    panel:Help( "#tool.glide_transmission_editor.desc" )

    -- Which gearbox this vehicle should have
    local cvarType = GetConVar( "glide_transmission_editor_type" )
    local currentType = cvarType and cvarType:GetInt() or 0

    local rowType = vgui.Create( "DPanel", panel )
    rowType:SetTall( 30 )
    rowType:SetPaintBackground( false )
    rowType:Dock( TOP )
    panel:AddItem( rowType )

    local labelType = vgui.Create( "DLabel", rowType )
    labelType:SetText( "#tool.glide_transmission_editor.type" )
    labelType:Dock( LEFT )
    labelType:DockMargin( 6, 7, 0, 0 )

    local comboType = vgui.Create( "DComboBox", rowType )
    comboType:Dock( RIGHT )
    comboType:SetWide( 140 )
    comboType:DockMargin( 0, 4, 6, 0 )

    for _, dataType in ipairs( TRANSMISSION_TYPES ) do
        comboType:AddChoice( language.GetPhrase( dataType.label ), dataType.value, dataType.value == currentType )
    end

    local currentTypeData = TRANSMISSION_TYPES[currentType + 1] or TRANSMISSION_TYPES[1]
    comboType:SetValue( language.GetPhrase( currentTypeData.label ) )

    comboType.OnSelect = function( _, _, _, value )
        if not cvarType or cvarType:GetInt() == value then return end

        Glide._isChangingTransmissionToolCvar = true
        cvarType:SetInt( value )
        Glide._isChangingTransmissionToolCvar = nil

        -- A gearbox is only worth tuning if the car has one, so moving to a dual
        -- clutch box puts its sliders at the values a box like that starts with.
        -- Moving to any other gearbox hides them again.
        if value == Glide.TRANSMISSION_TYPE.DUAL_CLUTCH then
            SetTuningCvars( DCT_TUNING_CVARS, Glide.GetDualClutchDefaults() )
        else
            Glide.RefreshTransmissionToolPanel()
        end
    end

    panel:Help( "#tool.glide_transmission_editor.diff_header" )

    -- Which differential this vehicle has. Like the gearbox, drivers cannot
    -- pick this themselves, so it is a property of the vehicle.
    local cvarDiffType = GetConVar( "glide_transmission_editor_diff_type" )
    local currentDiffType = cvarDiffType and cvarDiffType:GetInt() or 0

    local rowDiffType = vgui.Create( "DPanel", panel )
    rowDiffType:SetTall( 30 )
    rowDiffType:SetPaintBackground( false )
    rowDiffType:Dock( TOP )
    panel:AddItem( rowDiffType )

    local labelDiffType = vgui.Create( "DLabel", rowDiffType )
    labelDiffType:SetText( "#tool.glide_transmission_editor.diff" )
    labelDiffType:Dock( LEFT )
    labelDiffType:DockMargin( 6, 7, 0, 0 )

    local comboDiffType = vgui.Create( "DComboBox", rowDiffType )
    comboDiffType:Dock( RIGHT )
    comboDiffType:SetWide( 140 )
    comboDiffType:DockMargin( 0, 4, 6, 0 )

    for _, diffData in ipairs( DIFFERENTIAL_TYPES ) do
        comboDiffType:AddChoice( language.GetPhrase( diffData.label ), diffData.value, diffData.value == currentDiffType )
    end

    local currentDiffData = DIFFERENTIAL_TYPES[currentDiffType + 1] or DIFFERENTIAL_TYPES[1]
    comboDiffType:SetValue( language.GetPhrase( currentDiffData.label ) )

    comboDiffType.OnSelect = function( _, _, _, value )
        if not cvarDiffType or cvarDiffType:GetInt() == value then return end

        Glide._isChangingTransmissionToolCvar = true
        cvarDiffType:SetInt( value )
        Glide._isChangingTransmissionToolCvar = nil

        -- Every differential type comes with a clutch pack set up for it, so
        -- the sliders below move to the values this type starts with. They can
        -- be fine tuned from there.
        SetTuningCvars( DIFF_TUNING_CVARS, Glide.GetDifferentialDefaults( value ) )
    end

    panel:Help( "#tool.glide_transmission_editor.diff_desc" )

    -- A slider bound to one of the tool's convars
    local function AddTuneSlider( label, desc, cvarName, min, max, decimals )
        local slider = vgui.Create( "DNumSlider", panel )
        slider:Dock( TOP )
        slider:SetTall( 28 )
        slider:SetMin( min )
        slider:SetMax( max )
        slider:SetDecimals( decimals )
        slider:SetText( label )
        slider:SetConVar( cvarName )
        slider:SetTooltip( language.GetPhrase( desc ) )

        slider.Label:SetColor( Color( 255, 255, 255 ) )
        slider.TextArea:SetTextColor( Color( 255, 255, 255 ) )
        panel:AddItem( slider )

        return slider
    end

    AddTuneSlider( "#tool.glide_transmission_editor.diff_lockup", "#tool.glide_transmission_editor.diff_lockup_desc", DIFF_TUNING_CVARS.lockup, 0, 1, 2 )
    AddTuneSlider( "#tool.glide_transmission_editor.diff_transfer", "#tool.glide_transmission_editor.diff_transfer_desc", DIFF_TUNING_CVARS.transfer, 0, 1, 2 )
    AddTuneSlider( "#tool.glide_transmission_editor.diff_preload", "#tool.glide_transmission_editor.diff_preload_desc", DIFF_TUNING_CVARS.preload, 0, Glide.MAX_DIFFERENTIAL_PRELOAD, 0 )

    -- A dual clutch box is the only gearbox with a tune of its own, so these
    -- sliders only show up once the car has one.
    if currentType == Glide.TRANSMISSION_TYPE.DUAL_CLUTCH then
        panel:Help( "#tool.glide_transmission_editor.dct_header" )
        panel:Help( "#tool.glide_transmission_editor.dct_desc" )

        AddTuneSlider( "#tool.glide_transmission_editor.dct_shift_time", "#tool.glide_transmission_editor.dct_shift_time_desc", DCT_TUNING_CVARS.shiftTime, Glide.MIN_DUAL_CLUTCH_SHIFT_TIME, Glide.MAX_DUAL_CLUTCH_SHIFT_TIME, 3 )
        AddTuneSlider( "#tool.glide_transmission_editor.dct_torque_fill", "#tool.glide_transmission_editor.dct_torque_fill_desc", DCT_TUNING_CVARS.torqueFill, 0, 1, 2 )
        AddTuneSlider( "#tool.glide_transmission_editor.dct_rev_match", "#tool.glide_transmission_editor.dct_rev_match_desc", DCT_TUNING_CVARS.revMatch, 0, 1, 2 )
    end

    panel:Help( "#tool.glide_transmission_editor.launch_header" )

    -- A checkbox bound to one of the tool's convars. These are the 0/1 switches,
    -- with the sliders below each one tuning how the feature behaves.
    local function AddTuneCheckbox( label, desc, cvarName )
        local checkbox = vgui.Create( "DCheckBoxLabel", panel )
        checkbox:SetText( label )
        checkbox:SetConVar( cvarName )
        checkbox:Dock( TOP )
        checkbox:DockMargin( 6, 4, 6, 4 )
        checkbox:SetTooltip( language.GetPhrase( desc ) )
        panel:AddItem( checkbox )

        return checkbox
    end

    -- Launch control. Only cars with an engine and gears have it.
    AddTuneCheckbox( "#tool.glide_transmission_editor.launch", "#tool.glide_transmission_editor.launch_header_desc", "glide_transmission_editor_launch_control" )
    AddTuneSlider( "#tool.glide_transmission_editor.launch_rpm", "#tool.glide_transmission_editor.launch_rpm_desc", "glide_transmission_editor_launch_rpm", Glide.MIN_LAUNCH_CONTROL_RPM, Glide.MAX_LAUNCH_CONTROL_RPM, 2 )
    AddTuneSlider( "#tool.glide_transmission_editor.launch_boost", "#tool.glide_transmission_editor.launch_boost_desc", "glide_transmission_editor_launch_boost", Glide.MIN_LAUNCH_CONTROL_BOOST, Glide.MAX_LAUNCH_CONTROL_BOOST, 2 )
    AddTuneSlider( "#tool.glide_transmission_editor.launch_duration", "#tool.glide_transmission_editor.launch_duration_desc", "glide_transmission_editor_launch_duration", Glide.MIN_LAUNCH_CONTROL_DURATION, Glide.MAX_LAUNCH_CONTROL_DURATION, 2 )

    -- How launch control works, spelled out because it is not obvious from the
    -- tool window alone
    panel:Help( "#tool.glide_transmission_editor.launch_header_desc" )

    AddTuneCheckbox( "#tool.glide_transmission_editor.afterfire", "#tool.glide_transmission_editor.afterfire_desc", "glide_transmission_editor_afterfire" )
    AddTuneSlider( "#tool.glide_transmission_editor.afterfire_intensity", "#tool.glide_transmission_editor.afterfire_intensity_desc", "glide_transmission_editor_afterfire_intensity", Glide.MIN_AFTERFIRE_INTENSITY, Glide.MAX_AFTERFIRE_INTENSITY, 2 )

    local cvarData = GetConVar( "glide_transmission_editor_gearlist" )
    if not cvarData then return end

    local data = StringToGearList( cvarData:GetString() )

    local function OnDataChanged( updateUI )
        local strData = GearListToString( data )

        Glide._isChangingTransmissionToolCvar = true
        cvarData:SetString( strData )
        Glide._isChangingTransmissionToolCvar = nil

        if updateUI then
            Glide.RefreshTransmissionToolPanel()
        end
    end

    local function OnChangeCheckbox( s, checked )
        data[s._gearIndex] = checked and s._gearSlider:GetValue() or nil
        OnDataChanged( false )
    end

    local function OnChangeRatio( s, value )
        data[s._gearIndex] = math.Round( value, 2 )
        OnDataChanged( false )
    end

    local function OnClickRemove( s )
        local removeIndex = s._gearIndex
        local newData = { [-1] = data[-1], [0] = 0 }
        local newIndex = 0

        for oldIndex, ratio in SortedPairs( data ) do
            if oldIndex > 0 and oldIndex ~= removeIndex then
                newIndex = newIndex + 1
                newData[newIndex] = ratio
            end
        end

        data = newData
        OnDataChanged( true )
    end

    local PerformSliderLayout = function( s )
        s.Label:SetWide( 30 )
    end

    local labelColor = Color( 255, 255, 255 )
    local fixedBgColor = Color( 50, 50, 50 )
    local removableBgColor = Color( 30, 30, 30 )

    local function AddRow( index, ratio, removable )
        local row = vgui.Create( "DPanel", panel )
        row:SetTall( 30 )
        row:SetPaintBackground( true )
        row:SetBackgroundColor( removable and removableBgColor or fixedBgColor )
        row:Dock( TOP )
        row:DockMargin( 0, 0, 0, 0 )
        row:DockPadding( 6, 0, 0, 0 )
        panel:AddItem( row )

        local ratioSlider = vgui.Create( "DNumSlider", row )
        ratioSlider:SetMin( 0.05 )
        ratioSlider:SetMax( Glide.MAX_GEAR_RATIO )
        ratioSlider:SetValue( ratio or 2.5 )
        ratioSlider:SetText( ( index == -1 ) and "R" or ( "#" .. index ) )
        ratioSlider:SetWide( 150 )
        ratioSlider:Dock( FILL )

        ratioSlider.TextArea:SetTextColor( labelColor )
        ratioSlider.Label:SetColor( labelColor )

        ratioSlider._gearIndex = index
        ratioSlider.PerformLayout = PerformSliderLayout
        ratioSlider.OnValueChanged = OnChangeRatio

        if removable then
            local buttonRemove = vgui.Create( "DButton", row )
            buttonRemove:SetText( "" )
            buttonRemove:SetIcon( "icon16/delete.png" )
            buttonRemove:Dock( RIGHT )
            buttonRemove:SizeToContentsX( -4 )

            buttonRemove._gearIndex = index
            buttonRemove.DoClick = OnClickRemove

        elseif index == -1 then
            local checkEnableRev = vgui.Create( "DCheckBox", row )
            checkEnableRev:SetValue( ratio ~= nil )
            checkEnableRev:Dock( RIGHT )
            checkEnableRev:DockMargin( 0, 8, 9, 6 )

            checkEnableRev._gearIndex = index
            checkEnableRev._gearSlider = ratioSlider
            checkEnableRev.OnChange = OnChangeCheckbox
        else
            row:DockPadding( 6, 0, 24, 0 )
        end

        return row
    end

    AddRow( -1, data[-1], false )

    local largestGear = 0

    for index, ratio in SortedPairs( data ) do
        if index > 0 then
            largestGear = index
            AddRow( index, ratio, index > 1 )
        end
    end

    local buttonAdd = panel:Button( "#tool.glide_transmission_editor.add_gear" )
    buttonAdd:SetIcon( "icon16/add.png" )

    if data[Glide.MAX_GEAR] then
        buttonAdd:SetEnabled( false )
    else
        buttonAdd.DoClick = function()
            data[largestGear + 1] = 1.0
            OnDataChanged( true )
        end
    end

    local buttonReset = panel:Button( "#glide.misc.reset_settings" )
    buttonReset:SetIcon( "icon16/arrow_refresh.png" )

    buttonReset.DoClick = function()
        data = StringToGearList( cvarData:GetDefault() )
        OnDataChanged( true )
    end
end

Glide.RefreshTransmissionToolPanel()

function TOOL.BuildCPanel( panel )
    Glide.transmissionToolPanel = panel
    Glide.RefreshTransmissionToolPanel()
end

cvars.AddChangeCallback( "glide_transmission_editor_gearlist", function()
    -- Ignore changes done by the tool panel
    if not Glide._isChangingTransmissionToolCvar then
        Glide.RefreshTransmissionToolPanel()
    end
end, "refresh_transmission_panel" )

cvars.AddChangeCallback( "glide_transmission_editor_type", function()
    -- Ignore changes done by the tool panel's own combo box
    if not Glide._isChangingTransmissionToolCvar then
        Glide.RefreshTransmissionToolPanel()
    end
end, "refresh_transmission_type" )

cvars.AddChangeCallback( "glide_transmission_editor_diff_type", function()
    -- Ignore changes done by the tool panel's own combo box
    if not Glide._isChangingTransmissionToolCvar then
        Glide.RefreshTransmissionToolPanel()
    end
end, "refresh_transmission_diff_type" )

-- Used by the server after it has copied a vehicle's settings into the tool's
-- client cvars, so the panel always shows what was just copied
concommand.Add( "glide_transmission_editor_refresh", function()
    Glide.RefreshTransmissionToolPanel()
end )
