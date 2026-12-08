function copyVector(v)
    if not v then
        return nil
    end

    return {
        x = v.x,
        y = v.y,
        z = v.z
    }
end

function copyOrientation(o)
    if not o then
        return nil
    end

    return {
        x = copyVector(o.x),
        y = copyVector(o.y),
        z = copyVector(o.z)
    }
end

function getAircraftOrientation(object)
    if not object then
        return nil
    end

    local heading = object.Heading or 0
    local pitch = object.Pitch or 0
    local bank = object.Bank or 0

    local ch = math.cos(heading)
    local sh = math.sin(heading)
    local cp = math.cos(pitch)
    local sp = math.sin(pitch)

    local forward = {
        x = cp * ch,
        y = sp,
        z = cp * sh
    }

    local worldUp = {
        x = 0,
        y = 1,
        z = 0
    }

    local right = {
        x = forward.y * worldUp.z - forward.z * worldUp.y,
        y = forward.z * worldUp.x - forward.x * worldUp.z,
        z = forward.x * worldUp.y - forward.y * worldUp.x
    }

    local rightLength = math.sqrt(
        right.x * right.x +
        right.y * right.y +
        right.z * right.z
    )

    if rightLength < 0.000001 then
        return nil
    end

    right.x = right.x / rightLength
    right.y = right.y / rightLength
    right.z = right.z / rightLength

    local up = {
        x = right.y * forward.z - right.z * forward.y,
        y = right.z * forward.x - right.x * forward.z,
        z = right.x * forward.y - right.y * forward.x
    }

    local cosBank = math.cos(bank)
    local sinBank = math.sin(bank)

    -- Обертання базису відповідно до крену літака
    local bankedRight = {
        x = right.x * cosBank - up.x * sinBank,
        y = right.y * cosBank - up.y * sinBank,
        z = right.z * cosBank - up.z * sinBank
    }

    local bankedUp = {
        x = up.x * cosBank + right.x * sinBank,
        y = up.y * cosBank + right.y * sinBank,
        z = up.z * cosBank + right.z * sinBank
    }

    return {
        -- Основний базис координат літака
        x = forward,
        y = bankedUp,
        z = bankedRight,

        -- Кути орієнтації літака в радіанах
        heading = heading,
        pitch = pitch,
        bank = bank,

        -- Базис до врахування крену
        unbankedRight = right,
        unbankedUp = up,

        -- Базис після врахування крену
        bankedRight = bankedRight,
        bankedUp = bankedUp
    }
end

function getAircraftList()
    local objects = LoGetWorldObjects()
    local result = {}

    for id, object in pairs(objects) do
        if object.UnitName and object.Position then
            table.insert(result, {
                id = id,
                name = object.Name or "",
                unitName = object.UnitName
            })
        end
    end

    table.sort(result, function(a, b)
        return a.id < b.id
    end)

    return result
end

function shuffleArray(array)
    for i = #array, 2, -1 do
        local j = math.random(i)
        array[i], array[j] = array[j], array[i]
    end
end

function buildSamplingSchedule(screenshotCount, numAzimuth, numElevation, distanceRanges)
    local zoneCount = numAzimuth * numElevation
    local rangeCount = #distanceRanges

    local baseCount = math.floor(screenshotCount / (zoneCount * rangeCount))
    local remainder = screenshotCount - baseCount * zoneCount * rangeCount

    local schedule = {}

    for elevationIndex = 1, numElevation do
        for azimuthIndex = 1, numAzimuth do
            for rangeIndex = 1, rangeCount do
                for i = 1, baseCount do
                    table.insert(schedule, {
                        azimuthSector = azimuthIndex,
                        elevationBand = elevationIndex,
                        distanceRangeIndex = rangeIndex
                    })
                end
            end
        end
    end

    local zoneOrder = {}

    for i = 1, zoneCount do
        table.insert(zoneOrder, i)
    end

    shuffleArray(zoneOrder)

    local extraPerRange = math.floor(remainder / rangeCount)
    local extraRemainder = remainder % rangeCount
    local zoneCursor = 1

    for rangeIndex = 1, rangeCount do
        local extraCount = extraPerRange

        if rangeIndex <= extraRemainder then
            extraCount = extraCount + 1
        end

        for i = 1, extraCount do
            local zoneIndex = zoneOrder[((zoneCursor - 1) % zoneCount) + 1]
            local elevationIndex = math.floor((zoneIndex - 1) / numAzimuth) + 1
            local azimuthIndex = ((zoneIndex - 1) % numAzimuth) + 1

            table.insert(schedule, {
                azimuthSector = azimuthIndex,
                elevationBand = elevationIndex,
                distanceRangeIndex = rangeIndex
            })

            zoneCursor = zoneCursor + 1
        end
    end

    shuffleArray(schedule)

    return schedule
end

function createScheduledSample(scheduleEntry, numAzimuth, numElevation, distanceRanges)
    local azimuthWidth = 2 * math.pi / numAzimuth
    local azimuthMin = (scheduleEntry.azimuthSector - 1) * azimuthWidth
    local azimuth = azimuthMin + math.random() * azimuthWidth

    local uMin = -1 + 2 * (scheduleEntry.elevationBand - 1) / numElevation
    local uMax = -1 + 2 * scheduleEntry.elevationBand / numElevation
    local u = uMin + math.random() * (uMax - uMin)

    local distanceRange = distanceRanges[scheduleEntry.distanceRangeIndex]
    local distance = distanceRange.min + math.random() * (distanceRange.max - distanceRange.min)

    local elevationDegrees = math.deg(math.asin(u))
    local azimuthDegrees = math.deg(azimuth)

    return {
        azimuth = azimuth,
        u = u,
        distance = distance,

        azimuthSector = scheduleEntry.azimuthSector,
        elevationBand = scheduleEntry.elevationBand,

        distanceRangeIndex = scheduleEntry.distanceRangeIndex,
        distanceRangeName = distanceRange.name,

        azimuthDegrees = azimuthDegrees,
        elevationDegrees = elevationDegrees,

        zoneId = string.format("A%02d_E%02d", scheduleEntry.azimuthSector, scheduleEntry.elevationBand)
    }
end

function createWarmupSample(minDistance, maxDistance)
    local azimuth = math.random() * 2 * math.pi
    local u = math.random() * 2 - 1
    local distance = minDistance + math.random() * (maxDistance - minDistance)

    return {
        azimuth = azimuth,
        u = u,
        distance = distance
    }
end

function numberToJson(value)
    if value == nil then
        return "null"
    end

    return string.format("%.6f", value)
end

function vectorToJson(v)
    if not v then
        return "null"
    end

    return string.format(
        '{"x":%s,"y":%s,"z":%s}',
        numberToJson(v.x),
        numberToJson(v.y),
        numberToJson(v.z)
    )
end

function orientationToJson(o)
    if not o then
        return "null"
    end

    return string.format(
        '{"x":%s,"y":%s,"z":%s}',
        vectorToJson(o.x),
        vectorToJson(o.y),
        vectorToJson(o.z)
    )
end

function jsonEscape(str)
    if not str then
        return ""
    end

    str = tostring(str)
    str = string.gsub(str, "\\", "\\\\")
    str = string.gsub(str, '"', '\\"')
    str = string.gsub(str, "\n", "\\n")
    str = string.gsub(str, "\r", "\\r")
    str = string.gsub(str, "\t", "\\t")

    return str
end

function vectorToLog(v)
    if not v then
        return "nil"
    end

    return string.format("(%.4f, %.4f, %.4f)", v.x, v.y, v.z)
end

function degreesToLog(value)
    if value == nil then
        return "nil"
    end

    return string.format("%.2f", math.deg(value))
end

function logCameraPositionComparison(label, requestedPosition, actualPosition)
    if not requestedPosition or not actualPosition then
        debugLog(label .. " | POSITION DATA MISSING")
        return
    end

    local dx = actualPosition.x - requestedPosition.x
    local dy = actualPosition.y - requestedPosition.y
    local dz = actualPosition.z - requestedPosition.z

    local errorDistance = math.sqrt(dx * dx + dy * dy + dz * dz)

    debugLog(string.format(
        "%s | ERROR: %.2f m | OFFSET: %s",
        label,
        errorDistance,
        vectorToLog({
            x = dx,
            y = dy,
            z = dz
        })
    ))
end
