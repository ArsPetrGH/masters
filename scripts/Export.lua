
local lfs = require("lfs")

dofile(lfs.writedir() .. "Scripts\\exportUtils.lua")

local maxScreenshotsPerPlane = 54
local maxWarmupCycles = 2

local minDistance = 30
local maxDistance = 200

local numAzimuthSectors = 6
local numElevationBands = 3

local distanceRanges = {
    { min = 30, max = 50, name = "near" },
    { min = 50, max = 100, name = "medium" },
    { min = 100, max = 200, name = "far" }
}

-- Часові інтервали
local afterF2WaitTime = 0.01
local screenshotWaitTime = 1.0
local warmupNextWaitTime = 0.5
local afterScreenshotWaitTime = 0.3
local finalCameraWaitTime = 0.2
local finalWaitTime = 1.0
local afterMenuWaitTime = 1.0
local errorRetryWaitTime = 0.01

local aircraft = {}
local currentAircraft = 0

local phase = 1
local firstScreen = true

local currentScreenshotId = 0
local currentTeleportNumber = 0

local finishPending = false

local maxTeleports = 0
local warmupTeleports = 0

local samplingSchedules = {}
local aircraftScreenshotCounts = {}

local currentSample = nil
local currentIsWarmup = false

local currentAircraftName = ""
local currentAircraftUnitName = ""

local currentAircraftPosition = nil
local currentAircraftOrientation = nil

local currentCameraPosition = nil
local currentCameraOrientation = nil

local currentGeneratedDistance = 0

math.randomseed(os.time())

local debugFile = nil
local dataFile = nil

function debugLog(text)
    if debugFile then
        debugFile:write(text .. "\n")
        debugFile:flush()
    end
end

function getLastScreenshotId()
    local file = io.open(
        "C:\\Users\\arsen\\Saved Games\\DCS\\ScreenShots\\data.jsonl",
        "r"
    )

    if not file then
        return 0
    end

    local maxId = 0

    for line in file:lines() do
        local id = tonumber(string.match(line, '"id":(%d+)'))

        if id and id > maxId then
            maxId = id
        end
    end

    file:close()

    return maxId
end

function positionCameraAroundAircraft(object, sample)
    if not object or not object.Position or not sample then
        return false
    end

    local target = object.Position
    local orientation = getAircraftOrientation(object)

    if not orientation then
        return false
    end

    local horizontal = math.sqrt(math.max(0, 1 - sample.u * sample.u))

    local localX = horizontal * math.cos(sample.azimuth)
    local localY = sample.u
    local localZ = horizontal * math.sin(sample.azimuth)

    local offsetX =
        orientation.x.x * localX +
        orientation.y.x * localY +
        orientation.z.x * localZ

    local offsetY =
        orientation.x.y * localX +
        orientation.y.y * localY +
        orientation.z.y * localZ

    local offsetZ =
        orientation.x.z * localX +
        orientation.y.z * localY +
        orientation.z.z * localZ

    local camera = LoGetCameraPosition()

    if not camera or not camera.p then
        return false
    end

    camera.p.x = target.x + offsetX * sample.distance
    camera.p.y = target.y + offsetY * sample.distance
    camera.p.z = target.z + offsetZ * sample.distance

    local dx = target.x - camera.p.x
    local dy = target.y - camera.p.y
    local dz = target.z - camera.p.z

    local distanceToTarget = math.sqrt(dx * dx + dy * dy + dz * dz)

    if distanceToTarget < 0.000001 then
        return false
    end

    local fx = dx / distanceToTarget
    local fy = dy / distanceToTarget
    local fz = dz / distanceToTarget

    local ux = 0
    local uy = 1
    local uz = 0

    local rx = fy * uz - fz * uy
    local ry = fz * ux - fx * uz
    local rz = fx * uy - fy * ux

    local rightLength = math.sqrt(rx * rx + ry * ry + rz * rz)

    if rightLength < 0.000001 then
        ux = 0
        uy = 0
        uz = 1

        rx = fy * uz - fz * uy
        ry = fz * ux - fx * uz
        rz = fx * uy - fy * ux

        rightLength = math.sqrt(rx * rx + ry * ry + rz * rz)
    end

    if rightLength < 0.000001 then
        return false
    end

    rx = rx / rightLength
    ry = ry / rightLength
    rz = rz / rightLength

    ux = ry * fz - rz * fy
    uy = rz * fx - rx * fz
    uz = rx * fy - ry * fx

    camera.x = camera.x or {}
    camera.y = camera.y or {}
    camera.z = camera.z or {}

    camera.x.x = fx
    camera.x.y = fy
    camera.x.z = fz

    camera.y.x = ux
    camera.y.y = uy
    camera.y.z = uz

    camera.z.x = rx
    camera.z.y = ry
    camera.z.z = rz

    LoSetCameraPosition(camera)

    currentAircraftPosition = copyVector(target)
    currentAircraftOrientation = copyOrientation(orientation)

    currentCameraPosition = copyVector(camera.p)
    currentCameraOrientation = {
        x = copyVector(camera.x),
        y = copyVector(camera.y),
        z = copyVector(camera.z)
    }

    currentGeneratedDistance = sample.distance

    return true
end

function LuaExportStart()
    debugFile = io.open(
        "C:\\Users\\arsen\\Saved Games\\DCS\\ScreenShots\\screenshots_info.txt",
        "a"
    )

    currentScreenshotId = getLastScreenshotId()

    dataFile = io.open(
        "C:\\Users\\arsen\\Saved Games\\DCS\\ScreenShots\\data.jsonl",
        "a"
    )

    phase = 1

    aircraft = getAircraftList()
    currentAircraft = 0

    firstScreen = true

    currentTeleportNumber = 0
    finishPending = false

    currentSample = nil
    currentIsWarmup = false

    currentAircraftName = ""
    currentAircraftUnitName = ""

    currentAircraftPosition = nil
    currentAircraftOrientation = nil

    currentCameraPosition = nil
    currentCameraOrientation = nil

    currentGeneratedDistance = 0

    warmupTeleports = maxWarmupCycles * #aircraft
    maxTeleports = (maxScreenshotsPerPlane + maxWarmupCycles) * #aircraft

    samplingSchedules = {}
    aircraftScreenshotCounts = {}

    for i = 1, #aircraft do
        samplingSchedules[i] = buildSamplingSchedule(
            maxScreenshotsPerPlane,
            numAzimuthSectors,
            numElevationBands,
            distanceRanges
        )

        aircraftScreenshotCounts[i] = 0
    end

    debugLog("EXPORT START")
    debugLog("AIRCRAFT: " .. tostring(#aircraft))
    debugLog("START SCREENSHOT ID: " .. tostring(currentScreenshotId))
    debugLog("WARMUP TELEPORTS: " .. tostring(warmupTeleports))
    debugLog("MAX TELEPORTS: " .. tostring(maxTeleports))

    debugLog(string.format(
        "ANGULAR ZONES: %d x %d = %d",
        numAzimuthSectors,
        numElevationBands,
        numAzimuthSectors * numElevationBands
    ))

    debugLog(string.format(
        "DISTANCE RANGES: %d-%d, %d-%d, %d-%d",
        distanceRanges[1].min,
        distanceRanges[1].max,
        distanceRanges[2].min,
        distanceRanges[2].max,
        distanceRanges[3].min,
        distanceRanges[3].max
    ))
end

function LuaExportActivityNextEvent(t)
    if phase == 1 then
        if #aircraft == 0 then
            return t + errorRetryWaitTime
        end

        if firstScreen then
            currentAircraft = 1
        else
            currentAircraft = currentAircraft + 1

            if currentAircraft > #aircraft then
                currentAircraft = 1
            end
        end

        if not firstScreen then
            LoSetCommand(8)
        end

        phase = 2

        return t + afterF2WaitTime
    end

    if phase == 2 then
        local aircraftData = aircraft[currentAircraft]
        local objects = LoGetWorldObjects()

        if not objects then
            return t + errorRetryWaitTime
        end

        local object = objects[aircraftData.id]

        if not object or not object.Position then
            return t + errorRetryWaitTime
        end

        currentAircraftName = aircraftData.name
        currentAircraftUnitName = aircraftData.unitName

        local nextTeleportNumber = currentTeleportNumber + 1
        local isWarmup = nextTeleportNumber <= warmupTeleports

        if isWarmup then
            currentSample = createWarmupSample(minDistance, maxDistance)
        else
            local shotIndex = aircraftScreenshotCounts[currentAircraft] + 1
            local scheduleEntry = samplingSchedules[currentAircraft][shotIndex]

            if not scheduleEntry then
                return t + errorRetryWaitTime
            end

            currentSample = createScheduledSample(
                scheduleEntry,
                numAzimuthSectors,
                numElevationBands,
                distanceRanges
            )
        end

        if not positionCameraAroundAircraft(object, currentSample) then
            return t + errorRetryWaitTime
        end

        currentIsWarmup = isWarmup
        currentTeleportNumber = nextTeleportNumber

        phase = 3

        return t + screenshotWaitTime
    end

    if phase == 3 then
        if currentIsWarmup then
            firstScreen = false
            phase = 1

            return t + warmupNextWaitTime
        end

        local aircraftData = aircraft[currentAircraft]
        local objects = LoGetWorldObjects()

        if not objects then
            return t + errorRetryWaitTime
        end

        local object = objects[aircraftData.id]

        if not object or not object.Position then
            return t + errorRetryWaitTime
        end

        -- Повторне встановлення камери за актуальною орієнтацією літака
        if not positionCameraAroundAircraft(object, currentSample) then
            return t + errorRetryWaitTime
        end

        phase = 4

        return t + finalCameraWaitTime
    end

    if phase == 4 then
        local actualCamera = LoGetCameraPosition()

        if actualCamera then
            if actualCamera.p then
                currentCameraPosition = copyVector(actualCamera.p)
            end

            currentCameraOrientation = {
                x = copyVector(actualCamera.x),
                y = copyVector(actualCamera.y),
                z = copyVector(actualCamera.z)
            }
        end

        -- Оновлення координат і орієнтації літака відповідно до моменту знімка
        local aircraftData = aircraft[currentAircraft]
        local latestObjects = LoGetWorldObjects()
        local latestObject = latestObjects and latestObjects[aircraftData.id]
        local latestAircraftPosition = latestObject and latestObject.Position

        if latestAircraftPosition then
            currentAircraftPosition = copyVector(latestAircraftPosition)

            local latestOrientation = getAircraftOrientation(latestObject)

            if latestOrientation then
                currentAircraftOrientation = copyOrientation(latestOrientation)
            end
        end

        currentScreenshotId = currentScreenshotId + 1

        if dataFile then
            local json = string.format(
                '{"id":%d,' ..
                '"aircraft_index":%d,' ..
                '"aircraft_name":"%s",' ..
                '"unit_name":"%s",' ..
                '"aircraft_position":%s,' ..
                '"aircraft_orientation":%s,' ..
                '"camera_position":%s,' ..
                '"camera_orientation":%s,' ..
                '"sampling_zone_id":"%s",' ..
                '"azimuth_sector":%d,' ..
                '"elevation_band":%d,' ..
                '"azimuth_degrees":%s,' ..
                '"elevation_degrees":%s,' ..
                '"distance_range":"%s",' ..
                '"generated_distance":%s}',

                currentScreenshotId,
                currentAircraft,
                jsonEscape(currentAircraftName),
                jsonEscape(currentAircraftUnitName),
                vectorToJson(currentAircraftPosition),
                orientationToJson(currentAircraftOrientation),
                vectorToJson(currentCameraPosition),
                orientationToJson(currentCameraOrientation),
                currentSample.zoneId,
                currentSample.azimuthSector,
                currentSample.elevationBand,
                numberToJson(currentSample.azimuthDegrees),
                numberToJson(currentSample.elevationDegrees),
                currentSample.distanceRangeName,
                numberToJson(currentGeneratedDistance)
            )

            dataFile:write(json .. "\n")
            dataFile:flush()
        end

	-- Створення скриншота
        LoSetCommand(257)

        aircraftScreenshotCounts[currentAircraft] =
            aircraftScreenshotCounts[currentAircraft] + 1

        debugLog(string.format(
            "SCREENSHOT #%d | AIRCRAFT %d/%d | %s | ZONE %s | AZIMUTH %.2f° | ELEVATION %.2f° | DISTANCE %s %.1f m | SCREENSHOT COUNT %d/%d",
            currentScreenshotId,
            currentAircraft,
            #aircraft,
            currentAircraftName,
            currentSample.zoneId,
            currentSample.azimuthDegrees,
            currentSample.elevationDegrees,
            currentSample.distanceRangeName,
            currentGeneratedDistance,
            aircraftScreenshotCounts[currentAircraft],
            maxScreenshotsPerPlane
        ))

        if currentTeleportNumber >= maxTeleports then
            debugLog("MAX SCREENSHOTS REACHED")

            finishPending = true
            firstScreen = false
            phase = 5

            return t + finalWaitTime
        end

        firstScreen = false
        phase = 1

        return t + afterScreenshotWaitTime
    end

    if phase == 5 then
        if finishPending then
            LoSetCommand(51)

            finishPending = false
            phase = 6

            return t + afterMenuWaitTime
        end
    end

    return t + errorRetryWaitTime
end

function LuaExportStop()
    if debugFile then
        debugFile:close()
        debugFile = nil
    end

    if dataFile then
        dataFile:close()
        dataFile = nil
    end

    aircraft = {}
    currentAircraft = 0

    phase = 1
    firstScreen = true

    currentScreenshotId = 0
    currentTeleportNumber = 0

    finishPending = false

    maxTeleports = 0
    warmupTeleports = 0

    samplingSchedules = {}
    aircraftScreenshotCounts = {}

    currentSample = nil
    currentIsWarmup = false

    currentAircraftName = ""
    currentAircraftUnitName = ""

    currentAircraftPosition = nil
    currentAircraftOrientation = nil

    currentCameraPosition = nil
    currentCameraOrientation = nil

    currentGeneratedDistance = 0
end
