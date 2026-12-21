-- GENTA HAX ANDROID AUTO CARNIVAL MIRROR MAZE V1 - NATIVE FINDPATH
-- NATIVE FINDPATH + AUTO PAUSE/RESUME + DUAL PLAYER DETECTION
-- Converted from Growlauncher V5 using Genta Android API docs; not runtime-tested.
-- NetID scan range is configurable and only covers client-loaded data.

local cfg = {
    enabled = true,
    checkDelay = 150,
    pathTimeout = 10000,
    settleDelay = 200,
    doorDelay = 3000,
    doorRetries = 3,
    doorTapDelay = 70,
    afterDoorDelay = 2000,
    afterEndDelay = 2000,
    autoPause = true,
    pauseCheckDelay = 500,
    netidDetection = true,
    netidScanMin = 0,
    netidScanMax = 255,
    trigger1 = {x = 27, y = 25},
    destination1 = {x = 26, y = 25},
    trigger2 = {x = 14, y = 32},
    destination2 = {x = 24, y = 24}
}

local paused = false

local function msg(message)
    logToConsole('[Mirror Maze Genta] ' .. tostring(message))
end

local function safe(fn, ...)
    if type(fn) ~= 'function' then return nil end
    local ok, result = pcall(fn, ...)
    if ok then return result end
    return nil
end

local function getPos()
    local me = safe(getLocal)
    if not me then return nil, nil end
    local x = tonumber(me.pos and me.pos.x)
    local y = tonumber(me.pos and me.pos.y)
    if not x or not y then return nil, nil end
    return math.floor(x / 32), math.floor(y / 32)
end

local function worldName()
    local world = safe(getWorld)
    if not world or not world.name or world.name == '' then return nil end
    return tostring(world.name)
end

local function isNear(x, y, range)
    local px, py = getPos()
    if not px then return false end
    range = range or 0
    return math.abs(px - x) <= range and math.abs(py - y) <= range
end

-- DUAL PLAYER DETECTION
-- Ignore empty/default NetAvatar objects returned by missing NetID lookups.
local function getOtherPlayers(scanNetIDs)
    local me = safe(getLocal)
    local players = safe(getPlayerlist)
    if not me or type(players) ~= 'table' then return nil end
    local myNetID = tonumber(me.netId)
    if not myNetID then return nil end
    local detected, names, count = {}, {}, 0

    local function registerPlayer(player, requestedID, method)
        if not player then return end

        -- Never substitute a requested NetID for an absent avatar NetID.
        local ok, netid, userid, name = pcall(function()
            return tonumber(player.netId), tonumber(player.userId), player.name
        end)
        if not ok or not netid or netid < 0 or netid % 1 ~= 0 then return end
        if netid == myNetID or detected[netid] then return end
        if type(name) ~= 'string' or not name:match('%S') then return end

        -- A direct NetID lookup must return the actual requested ID
        -- and a positive userID, rather than a default/empty avatar.
        -- The player list remains the primary source.
        if requestedID ~= nil then
            if netid ~= requestedID or not userid or userid <= 0 then return end
        end

        detected[netid] = true
        count = count + 1
        names[#names + 1] = ('%s [NetID: %d] [%s]'):format(
            name, netid, method
        )
    end

    for _, player in pairs(players) do
        registerPlayer(player, nil, 'PlayerList')
    end

    if cfg.netidDetection and scanNetIDs and count == 0 then
        if type(getPlayerByNetID) ~= 'function' then return nil end
        for netid = cfg.netidScanMin, cfg.netidScanMax do
            if netid ~= myNetID then
                local ok, player = pcall(getPlayerByNetID, netid)
                if not ok then return nil end
                registerPlayer(player, netid, 'NetID')
            end
        end
    end
    return count, names
end

-- AUTO PAUSE / AUTO RESUME
local function worldClear(scanNetIDs)
    if not cfg.enabled then return false end
    if not cfg.autoPause then return true end
    local count, names = getOtherPlayers(scanNetIDs)
    if count == nil then
        if not paused then
            paused = true
            msg('AUTO PAUSE: Player detection gagal')
        end
        return false
    end
    if count > 0 then
        if not paused then
            paused = true
            msg(('AUTO PAUSE: %d player terdeteksi'):format(count))
            for _, name in ipairs(names) do msg('Detected: ' .. name) end
            msg('Menunggu world kosong...')
        end
        return false
    end
    if paused then
        paused = false
        msg('AUTO RESUME: World kosong')
        msg('Script dilanjutkan')
    end
    return true
end

local function waitUntilClear(expectedWorld)
    while cfg.enabled do
        if expectedWorld and worldName() ~= expectedWorld then return false end
        if worldClear(true) then return true end
        sleep(cfg.pauseCheckDelay)
    end
    return false
end

local function safeDelay(ms, expectedWorld)
    local remaining = ms
    while remaining > 0 do
        if not waitUntilClear(expectedWorld) then return false end
        local step = math.min(remaining, cfg.checkDelay)
        sleep(step)
        remaining = remaining - step
    end
    return waitUntilClear(expectedWorld)
end

-- NATIVE GENTA FINDPATH
-- Genta provides findPath(x,y) with no check_only argument.
-- The supplied Genta docs do not document a path cancellation API.
-- Pause gates new calls/actions and waits for world clear after the current path.
local function moveTo(targetX, targetY, range)
    range = range or 0

    if not worldClear(true) then return false end
    if isNear(targetX, targetY, range) then return true end

    local expectedWorld = worldName()
    if not expectedWorld then return false end

    if type(findPath) ~= 'function' then
        msg('findPath bawaan Genta tidak tersedia')
        return false
    end

    msg(('FindPath -> (%d,%d)'):format(targetX, targetY))

    local ok, result = pcall(findPath, targetX, targetY)
    if not ok then
        msg('FindPath gagal: ' .. tostring(result))
        return false
    end

    if not worldClear(true) then
        if not waitUntilClear(expectedWorld) then return false end
    end

    if worldName() ~= expectedWorld then return false end

    if result == false and not isNear(targetX, targetY, range) then
        msg('FindPath mengembalikan false')
        return false
    end

    local waited = 0

    while waited < cfg.pathTimeout do
        if not safeDelay(cfg.checkDelay, expectedWorld) then return false end

        if isNear(targetX, targetY, range) then
            if not safeDelay(cfg.settleDelay, expectedWorld) then return false end

            if isNear(targetX, targetY, range) then
                msg(('Sampai di (%d,%d)'):format(targetX, targetY))
                return true
            end
        end

        waited = waited + cfg.checkDelay
    end

    msg(('FindPath timeout ke (%d,%d)'):format(targetX, targetY))
    return false
end

-- TAP DOOR
local function tapDoor(x, y)
    if not worldClear(true) then return false end
    local me = safe(getLocal)
    if not me then return false end
    local expectedWorld = worldName()
    local wx, wy = x * 32, y * 32
    -- Select facing based on the actual relative door position.
    local px = getPos()
    local left = px and px > x or false
    if px == x then left = me.facing == true end

    local ok, err = pcall(sendPacketRaw, false, {
        type = 0,
        state = left and 48 or 32,
        x = wx, y = wy, punchx = x, punchy = y
    })
    if not ok then
        msg('Door position packet gagal: ' .. tostring(err))
        return false
    end

    sleep(cfg.doorTapDelay)
    if not worldClear(true) or worldName() ~= expectedWorld then return false end

    ok, err = pcall(sendPacketRaw, false, {
        type = 7,
        state = left and 2608 or 2592,
        x = wx, y = wy, punchx = x, punchy = y,
        value = 18
    })
    if not ok then
        msg('Door enter packet gagal: ' .. tostring(err))
        return false
    end
    return true
end

local function enterDoor(x, y)
    if not worldClear(true) then return false end
    if not moveTo(x, y, 1) then
        msg('Gagal mendekati door')
        return false
    end

    local oldWorld = worldName()
    for i = 1, cfg.doorRetries do
        if not worldClear(true) then return false end
        if isNear(cfg.trigger2.x, cfg.trigger2.y, 0) then return true end
        if not isNear(x, y, 1) then return false end
        msg(('Door (%d,%d), attempt %d/%d'):format(x, y, i, cfg.doorRetries))
        if not tapDoor(x, y) then return false end

        local waited = 0
        while waited < cfg.doorDelay do
            sleep(cfg.checkDelay)
            waited = waited + cfg.checkDelay
            if not worldClear(true) then return false end
            local px, py = getPos()
            if px == cfg.trigger2.x and py == cfg.trigger2.y then
                msg('Door berhasil -> (14,32)')
                return true
            end
            if worldName() ~= oldWorld then
                msg('World berubah setelah enter door')
                return false
            end
        end
        msg('Door timeout, mencoba ulang...')
    end
    msg('Door gagal setelah ' .. cfg.doorRetries .. ' percobaan')
    return false
end

-- TRIGGERS
local function handleTrigger1()
    msg('START (27,25) -> TAP DOOR (26,25)')
    return enterDoor(cfg.destination1.x, cfg.destination1.y)
end

local function handleTrigger2()
    local expectedWorld = worldName()
    msg('Posisi setelah door: (14,32)')
    msg(('AFTER DOOR DELAY: %dms'):format(cfg.afterDoorDelay))
    if not safeDelay(cfg.afterDoorDelay, expectedWorld) then return false end
    if not isNear(cfg.trigger2.x, cfg.trigger2.y, 0) then
        msg('Posisi berubah setelah door delay')
        return false
    end

    msg('FINDPATH (14,32) -> (24,24)')
    if not moveTo(cfg.destination2.x, cfg.destination2.y, 0) then
        msg('Gagal mencapai END')
        return false
    end

    msg(('AFTER END DELAY: %dms'):format(cfg.afterEndDelay))
    if not safeDelay(cfg.afterEndDelay, expectedWorld) then return false end
    if not isNear(cfg.destination2.x, cfg.destination2.y, 0) then
        msg('Posisi berubah setelah mencapai END')
        return false
    end
    msg('MIRROR MAZE COMPLETED!')
    return true
end

-- STARTUP
local me = safe(getLocal)
msg('================================')
msg('GENTA AUTO MIRROR MAZE V1')
msg('STATUS: AKTIF')
msg('MODE: NATIVE findPath')
msg('AUTO PAUSE: ' .. tostring(cfg.autoPause))
msg('NETID DETECTION: ' .. tostring(cfg.netidDetection))
msg('MY NETID: ' .. tostring(me and me.netId or 'Unknown'))
msg(('NETID RANGE: %d - %d'):format(cfg.netidScanMin, cfg.netidScanMax))
msg('START: (27,25)')
msg('DOOR : (26,25)')
msg('NEXT : (14,32)')
msg('END  : (24,24)')
msg('DOOR DELAY: ' .. cfg.afterDoorDelay .. 'ms')
msg('END DELAY: ' .. cfg.afterEndDelay .. 'ms')
msg('================================')

-- MAIN LOOP
local lastTrigger = nil
while cfg.enabled do
    if paused then lastTrigger = nil end
    if waitUntilClear() then
        local x, y = getPos()
        local trigger = nil
        if x == cfg.trigger1.x and y == cfg.trigger1.y then
            trigger = 1
        elseif x == cfg.trigger2.x and y == cfg.trigger2.y then
            trigger = 2
        end

        if trigger ~= lastTrigger then
            lastTrigger = trigger
            if trigger == 1 then
                local doorSuccess = handleTrigger1()
                if doorSuccess and isNear(cfg.trigger2.x, cfg.trigger2.y, 0) then
                    lastTrigger = 2
                    handleTrigger2()
                end
            elseif trigger == 2 then
                handleTrigger2()
            end
        end
    end
    sleep(cfg.checkDelay)
end
