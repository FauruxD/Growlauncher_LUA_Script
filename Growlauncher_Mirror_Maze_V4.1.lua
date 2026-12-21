-- GROWLAUNCHER AUTO CARNIVAL MIRROR MAZE V4.1
-- A* INSTANT BURST + AUTO PAUSE/RESUME + DUAL PLAYER DETECTION
-- Converted from Bothax; not runtime-tested in Growlauncher.
-- NetID scan range is configurable and only covers client-loaded data.

local cfg = {
    enabled = true,
    checkDelay = 150,
    pathTimeout = 3000,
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
    movementState = 0xC30,
    pixelOffsetX = 6,
    pixelOffsetY = 2,
    maxRouteSteps = 500,
    maxSearchNodes = 25000,
    passableFG = { [6] = true, [12] = true },
    solidFG = {},
    trigger1 = {x = 27, y = 25},
    destination1 = {x = 26, y = 25},
    trigger2 = {x = 14, y = 32},
    destination2 = {x = 24, y = 24}
}

local paused = false

local function msg(message)
    log('[Mirror Maze GL] ' .. tostring(message))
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
    local x = tonumber(me.posX or (me.pos and me.pos.x))
    local y = tonumber(me.posY or (me.pos and me.pos.y))
    if not x or not y then return nil, nil end
    return math.floor(x / 32), math.floor(y / 32)
end

local function worldName()
    local name = safe(GetWorldName) or safe(getCurrentWorldName)
    if not name or name == '' then return nil end
    return tostring(name)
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
    local players = safe(getPlayerList)
    if not me or type(players) ~= 'table' then return nil end
    local myNetID = tonumber(me.netID)
    if not myNetID then return nil end
    local detected, names, count = {}, {}, 0

    local function registerPlayer(player, requestedID, method)
        if not player then return end

        -- Never substitute a requested NetID for an absent avatar NetID.
        local ok, netid, userid, name = pcall(function()
            return tonumber(player.netID), tonumber(player.userID), player.name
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

-- A* PATHFINDER
local function calculateRoute(targetX, targetY, range)
    range = range or 0
    local currentWorld = worldName()
    local sx, sy = getPos()
    if not currentWorld or not sx then return nil, 'World/player belum siap' end
    local tiles = safe(getTiles)
    if type(tiles) ~= 'table' then return nil, 'getTiles() gagal' end

    local map = safe(getWorldTileMap)
    local width, height = 0, 0
    if map and map.size then
        width = tonumber(map.size.x) or 0
        height = tonumber(map.size.y) or 0
    end
    if width <= 0 or height <= 0 then
        for _, tile in pairs(tiles) do
            if tile then
                local x, y = tonumber(tile.x), tonumber(tile.y)
                if x and y then
                    width = math.max(width, x + 1)
                    height = math.max(height, y + 1)
                end
            end
        end
    end
    if width <= 0 or height <= 0 or sx < 0 or sx >= width
       or sy < 0 or sy >= height or targetX < 0 or targetX >= width
       or targetY < 0 or targetY >= height then
        return nil, 'Koordinat di luar world'
    end

    local function index(x, y) return y * width + x end
    local tileMap, itemCache, walkCache = {}, {}, {}
    for _, tile in pairs(tiles) do
        if tile then
            local x, y = tonumber(tile.x), tonumber(tile.y)
            if x and y and x >= 0 and x < width and y >= 0 and y < height then
                tileMap[index(x, y)] = tile
            end
        end
    end

    local function itemInfo(fg)
        if itemCache[fg] ~= nil then return itemCache[fg] or nil end
        local info = safe(getItemInfoByID, fg)
        itemCache[fg] = info or false
        return info
    end

    local function canWalk(x, y)
        if x < 0 or x >= width or y < 0 or y >= height then return false end
        if x == sx and y == sy then return true end
        local id = index(x, y)
        if walkCache[id] ~= nil then return walkCache[id] end
        local tile = tileMap[id]
        if not tile then
            tile = safe(getTile, x, y)
            if tile then tileMap[id] = tile end
        end
        if not tile then
            walkCache[id] = false
            return false
        end

        local fg = tonumber(tile.fg) or 0
        local pass = false
        if fg == 0 then
            pass = true
        elseif cfg.solidFG[fg] then
            pass = false
        elseif cfg.passableFG[fg] then
            pass = true
        elseif tile.collidable == false or tile.collidable == 0 then
            pass = true
        else
            local item = itemInfo(fg)
            local itemCol = item and tonumber(item.collisiontype) or nil
            local tileCol = tonumber(tile.coltype)
            local itemType = item and tonumber(item.type) or nil
            if itemCol == 0 or tileCol == 0 or itemCol == 2 or tileCol == 2 then
                pass = true
            elseif itemType == 14 or itemType == 2 or itemType == 9
                or itemType == 13 or itemType == 26 then
                pass = true
            end
        end
        walkCache[id] = pass
        return pass
    end

    local function goalReached(x, y)
        return math.abs(targetX - x) <= range and math.abs(targetY - y) <= range
    end
    local function h(x, y)
        return math.max(0, math.abs(targetX - x) - range)
             + math.max(0, math.abs(targetY - y) - range)
    end

    -- Binary min heap
    local heap = {}
    local function push(id, score)
        local node = {id = id, score = score}
        local i = #heap + 1
        while i > 1 do
            local parent = math.floor(i / 2)
            if heap[parent].score <= score then break end
            heap[i] = heap[parent]
            i = parent
        end
        heap[i] = node
    end
    local function pop()
        if #heap == 0 then return nil end
        local first, last = heap[1], heap[#heap]
        heap[#heap] = nil
        local size = #heap
        if size > 0 then
            local i = 1
            while i * 2 <= size do
                local child = i * 2
                if child < size and heap[child + 1].score < heap[child].score then
                    child = child + 1
                end
                if last.score <= heap[child].score then break end
                heap[i] = heap[child]
                i = child
            end
            heap[i] = last
        end
        return first
    end

    local startID = index(sx, sy)
    local gScore, came, closed = {[startID] = 0}, {}, {}
    local dx, dy = {1, -1, 0, 0}, {0, 0, 1, -1}
    push(startID, h(sx, sy))
    local visited = 0

    while #heap > 0 and visited < cfg.maxSearchNodes do
        local current = pop()
        local id = current.id
        if not closed[id] then
            closed[id] = true
            visited = visited + 1
            local x, y = id % width, math.floor(id / width)
            if goalReached(x, y) then
                local backward, step = {}, id
                while step ~= startID do
                    backward[#backward + 1] = {
                        x = step % width, y = math.floor(step / width)
                    }
                    step = came[step]
                    if step == nil then return nil, 'Rekonstruksi rute gagal' end
                end
                local route = {}
                for i = #backward, 1, -1 do route[#route + 1] = backward[i] end
                if #route > cfg.maxRouteSteps then return nil, 'Rute terlalu panjang' end
                return route, currentWorld
            end

            for direction = 1, 4 do
                local nx, ny = x + dx[direction], y + dy[direction]
                if canWalk(nx, ny) then
                    local nid = index(nx, ny)
                    if not closed[nid] then
                        local cost = gScore[id] + 1
                        if not gScore[nid] or cost < gScore[nid] then
                            gScore[nid] = cost
                            came[nid] = id
                            push(nid, cost + h(nx, ny))
                        end
                    end
                end
            end
        end
    end
    return nil, 'Tidak ditemukan jalur A*'
end

-- INSTANT BURST
local function burstMoveTo(targetX, targetY, range)
    range = range or 0
    if not worldClear(true) then return false end
    if isNear(targetX, targetY, range) then return true end

    local route, expectedWorld = calculateRoute(targetX, targetY, range)
    if not route then
        msg(('A* gagal ke (%d,%d): %s'):format(targetX, targetY, tostring(expectedWorld)))
        return false
    end
    if #route == 0 then return true end
    local player = safe(getLocal)
    if not player or worldName() ~= expectedWorld then return false end
    if not worldClear(true) then return false end

    local endTile = route[#route]
    msg(('INSTANT BURST -> (%d,%d), %d packets'):format(endTile.x, endTile.y, #route))

    -- No sleep between movement packets.
    for i, tile in ipairs(route) do
        if not worldClear(false) then
            msg('Burst dibatalkan: AUTO PAUSE')
            return false
        end
        if worldName() ~= expectedWorld then return false end

        local ok, err = pcall(sendPacketRaw, false, {
            type = 0, state = cfg.movementState,
            x = tile.x * 32 + cfg.pixelOffsetX,
            y = tile.y * 32 + cfg.pixelOffsetY,
            px = tile.x, py = tile.y
        })
        if not ok then
            msg('Packet ' .. i .. ' gagal: ' .. tostring(err))
            return false
        end
    end

    if not worldClear(false) or worldName() ~= expectedWorld then return false end

    local ok, err = pcall(sendVariant, {
        v1 = 'OnSetPos',
        v2 = {
            x = endTile.x * 32 + cfg.pixelOffsetX,
            y = endTile.y * 32 + cfg.pixelOffsetY
        }
    }, nil, player.netID or -1, 0)

    if not ok then
        msg('OnSetPos gagal: ' .. tostring(err))
        return false
    end
    if not safeDelay(cfg.settleDelay, expectedWorld) then return false end
    if isNear(targetX, targetY, range) then
        msg(('Sampai di (%d,%d)'):format(targetX, targetY))
        return true
    end

    local waited = cfg.settleDelay
    while waited < cfg.pathTimeout do
        if not safeDelay(cfg.checkDelay, expectedWorld) then return false end
        waited = waited + cfg.checkDelay
        if isNear(targetX, targetY, range) then return true end
    end

    msg(('Gagal mencapai (%d,%d)'):format(targetX, targetY))
    return false
end

-- TAP DOOR
local function tapDoor(x, y)
    if not worldClear(true) then return false end
    local me = safe(getLocal)
    if not me then return false end
    local expectedWorld = worldName()
    local wx, wy = x * 32, y * 32

    local ok, err = pcall(sendPacketRaw, false, {
        type = 0,
        state = me.isLeft and 48 or 32,
        x = wx, y = wy, px = x, py = y
    })
    if not ok then
        msg('Door position packet gagal: ' .. tostring(err))
        return false
    end

    sleep(cfg.doorTapDelay)
    if not worldClear(true) or worldName() ~= expectedWorld then return false end

    ok, err = pcall(sendPacketRaw, false, {
        type = 7,
        state = me.isLeft and 2608 or 2592,
        x = wx, y = wy, px = x, py = y,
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
    if not burstMoveTo(x, y, 1) then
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

    msg('BURST (14,32) -> (24,24)')
    if not burstMoveTo(cfg.destination2.x, cfg.destination2.y, 0) then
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
msg('GROWLAUNCHER AUTO MIRROR MAZE V4.1')
msg('STATUS: AKTIF')
msg('MODE: A* INSTANT BURST')
msg('AUTO PAUSE: ' .. tostring(cfg.autoPause))
msg('NETID DETECTION: ' .. tostring(cfg.netidDetection))
msg('MY NETID: ' .. tostring(me and me.netID or 'Unknown'))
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
