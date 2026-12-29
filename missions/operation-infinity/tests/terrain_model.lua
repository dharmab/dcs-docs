---Cells of a raster from docs/data/terrains, in rows from north to south.
---@class TerrainGrid
---@field data string Packed cells
---@field rows integer
---@field columns integer
---@field cellSize number Meters
---@field northX number DCS x of the grid's north edge
---@field westZ number DCS z of the grid's west edge

---`elevation` has little-endian int16 heights in meters. `towns` has one bit per
---cell, set in towns, with each row padded to whole bytes.
---@class TerrainGrids
---@field elevation TerrainGrid
---@field towns TerrainGrid

---Answers the mock's land, coord, and scenery queries from the terrain export in
---docs/data/terrains. Surface types and roads come from mock_terrain.lua, which
---is generated from it. Heights and towns come from its rasters. The heights are
---1 km apart, so slopes are gentler than in DCS.
---@class TerrainModel
---@field projection { centralMeridian: number, scaleFactor: number, falseEasting: number, falseNorthing: number }
---@field surface { cellSize: number, northX: number, westZ: number, columns: integer, rows: string[] }
---@field decodedRows table<integer, { ends: integer[], values: integer[] }>
---@field roadBuckets table<string, number[][]>
---@field bucketBounds { minX: number, maxX: number, minZ: number, maxZ: number }
---@field grids TerrainGrids
local TerrainModel = {}
TerrainModel.__index = TerrainModel

local SURFACE_LAND = 1
local SURFACE_ROAD = 4

-- getSurfaceType reports ROAD within this distance of a road line
local ROAD_HALF_WIDTH_M = 5
-- Road segments are indexed in square buckets of this size
local ROAD_BUCKET_M = 2000

-- WGS84
local SEMI_MAJOR_AXIS = 6378137
local FLATTENING = 1 / 298.257223563

local UTM_SCALE_FACTOR = 0.9996
local UTM_FALSE_EASTING = 500000
local UTM_FALSE_NORTHING_SOUTH = 10000000
local UTM_ZONE_WIDTH_DEG = 6
local MGRS_SQUARE_M = 100000
local MGRS_BAND_LETTERS = "CDEFGHJKLMNPQRSTUVWX"
local MGRS_BAND_HEIGHT_DEG = 8
local MGRS_SOUTH_LIMIT_DEG = -80
local MGRS_COLUMN_LETTERS = { "ABCDEFGH", "JKLMNPQR", "STUVWXYZ" }
local MGRS_ROW_LETTERS = "ABCDEFGHJKLMNPQRSTUV"
local MGRS_EVEN_ZONE_ROW_OFFSET = 5

-- Transverse Mercator coefficients (Krüger series, accurate to millimetres
-- within the width of a DCS map)
local n = FLATTENING / (2 - FLATTENING)
local n2, n3, n4 = n * n, n * n * n, n * n * n * n
local RECTIFYING_RADIUS = SEMI_MAJOR_AXIS / (1 + n) * (1 + n2 / 4 + n4 / 64)
local ALPHA = {
    n / 2 - 2 / 3 * n2 + 5 / 16 * n3 + 41 / 180 * n4,
    13 / 48 * n2 - 3 / 5 * n3 + 557 / 1440 * n4,
    61 / 240 * n3 - 103 / 140 * n4,
    49561 / 161280 * n4,
}
local BETA = {
    n / 2 - 2 / 3 * n2 + 37 / 96 * n3 - 1 / 360 * n4,
    1 / 48 * n2 + 1 / 15 * n3 - 437 / 1440 * n4,
    17 / 480 * n3 - 37 / 840 * n4,
    4397 / 161280 * n4,
}
local DELTA = {
    2 * n - 2 / 3 * n2 - 2 * n3,
    7 / 3 * n2 - 8 / 5 * n3,
    56 / 15 * n3,
}
local CONFORMAL_FACTOR = 2 * math.sqrt(n) / (1 + n)

---@param x number
---@return number
local function atanh(x)
    return 0.5 * math.log((1 + x) / (1 - x))
end

---Project latitude and longitude with Transverse Mercator.
---@param proj { centralMeridian: number, scaleFactor: number, falseEasting: number, falseNorthing: number }
---@param lat number Degrees
---@param lon number Degrees
---@return number easting
---@return number northing
local function tmForward(proj, lat, lon)
    local phi = math.rad(lat)
    local dLambda = math.rad(lon - proj.centralMeridian)
    local sinPhi = math.sin(phi)
    local t = math.sinh(atanh(sinPhi) - CONFORMAL_FACTOR * atanh(CONFORMAL_FACTOR * sinPhi))
    local xiPrime = math.atan2(t, math.cos(dLambda))
    local etaPrime = atanh(math.sin(dLambda) / math.sqrt(1 + t * t))
    local xi, eta = xiPrime, etaPrime
    for j, a in ipairs(ALPHA) do
        xi = xi + a * math.sin(2 * j * xiPrime) * math.cosh(2 * j * etaPrime)
        eta = eta + a * math.cos(2 * j * xiPrime) * math.sinh(2 * j * etaPrime)
    end
    local k = proj.scaleFactor * RECTIFYING_RADIUS
    return proj.falseEasting + k * eta, proj.falseNorthing + k * xi
end

---Invert a Transverse Mercator projection.
---@param proj { centralMeridian: number, scaleFactor: number, falseEasting: number, falseNorthing: number }
---@param easting number
---@param northing number
---@return number lat Degrees
---@return number lon Degrees
local function tmInverse(proj, easting, northing)
    local k = proj.scaleFactor * RECTIFYING_RADIUS
    local xi = (northing - proj.falseNorthing) / k
    local eta = (easting - proj.falseEasting) / k
    local xiPrime, etaPrime = xi, eta
    for j, b in ipairs(BETA) do
        xiPrime = xiPrime - b * math.sin(2 * j * xi) * math.cosh(2 * j * eta)
        etaPrime = etaPrime - b * math.cos(2 * j * xi) * math.sinh(2 * j * eta)
    end
    local chi = math.asin(math.sin(xiPrime) / math.cosh(etaPrime))
    local phi = chi
    for j, d in ipairs(DELTA) do
        phi = phi + d * math.sin(2 * j * chi)
    end
    local lambda = math.atan2(math.sinh(etaPrime), math.cos(xiPrime))
    return math.deg(phi), proj.centralMeridian + math.deg(lambda)
end

---@param text string Comma-separated integers
---@return number[]
local function parseNumbers(text)
    local values = {}
    for value in text:gmatch("-?%d+") do
        values[#values + 1] = tonumber(value)
    end
    return values
end

---@param bx integer
---@param bz integer
---@return string
local function bucketKey(bx, bz)
    return bx .. ":" .. bz
end

---Index road segments by the ROAD_BUCKET_M buckets they touch.
---@param roadStrings string[] Road lines as "x,z,x,z,..."
---@return table<string, number[][]> buckets Segments { x1, z1, x2, z2 } keyed by bucketKey
local function indexRoads(roadStrings)
    local buckets = {}
    for _, text in ipairs(roadStrings) do
        local c = parseNumbers(text)
        for i = 1, #c - 3, 2 do
            local segment = { c[i], c[i + 1], c[i + 2], c[i + 3] }
            local bx1 = math.floor(math.min(segment[1], segment[3]) / ROAD_BUCKET_M)
            local bx2 = math.floor(math.max(segment[1], segment[3]) / ROAD_BUCKET_M)
            local bz1 = math.floor(math.min(segment[2], segment[4]) / ROAD_BUCKET_M)
            local bz2 = math.floor(math.max(segment[2], segment[4]) / ROAD_BUCKET_M)
            for bx = bx1, bx2 do
                for bz = bz1, bz2 do
                    local key = bucketKey(bx, bz)
                    local bucket = buckets[key]
                    if not bucket then
                        bucket = {}
                        buckets[key] = bucket
                    end
                    bucket[#bucket + 1] = segment
                end
            end
        end
    end
    return buckets
end

---Build a model from the table mock_terrain.lua returns.
---@param data table
---@param grids TerrainGrids
---@return TerrainModel
function TerrainModel.new(data, grids)
    local self = setmetatable({}, TerrainModel)
    self.grids = grids
    self.projection = data.projection
    self.surface = data.surface
    self.decodedRows = {}
    self.roadBuckets = indexRoads(data.roads)
    local bounds = { minX = math.huge, maxX = -math.huge, minZ = math.huge, maxZ = -math.huge }
    for key in pairs(self.roadBuckets) do
        local bx, bz = key:match("^(-?%d+):(-?%d+)$")
        bx, bz = tonumber(bx), tonumber(bz)
        bounds.minX, bounds.maxX = math.min(bounds.minX, bx), math.max(bounds.maxX, bx)
        bounds.minZ, bounds.maxZ = math.min(bounds.minZ, bz), math.max(bounds.maxZ, bz)
    end
    self.bucketBounds = bounds
    return self
end

---List the buckets on the square ring `ring` buckets out from (cx, cz).
---@param cx integer
---@param cz integer
---@param ring integer
---@return integer[][] cells { bx, bz } pairs
local function ringBuckets(cx, cz, ring)
    local cells = {}
    if ring == 0 then
        cells[1] = { cx, cz }
        return cells
    end
    for bx = cx - ring, cx + ring do
        cells[#cells + 1] = { bx, cz - ring }
        cells[#cells + 1] = { bx, cz + ring }
    end
    for bz = cz - ring + 1, cz + ring - 1 do
        cells[#cells + 1] = { cx - ring, bz }
        cells[#cells + 1] = { cx + ring, bz }
    end
    return cells
end

---@param segment number[] { x1, z1, x2, z2 }
---@param x number
---@param z number
---@return number px Closest point on the segment
---@return number pz
---@return number distanceSquared
local function closestOnSegment(segment, x, z)
    local ax, az, bx, bz = segment[1], segment[2], segment[3], segment[4]
    local dx, dz = bx - ax, bz - az
    local lengthSquared = dx * dx + dz * dz
    local t = 0
    if lengthSquared > 0 then
        t = math.max(0, math.min(1, ((x - ax) * dx + (z - az) * dz) / lengthSquared))
    end
    local px, pz = ax + t * dx, az + t * dz
    return px, pz, (px - x) ^ 2 + (pz - z) ^ 2
end

---Find the nearest point on any road line.
---@param x number DCS x
---@param z number DCS z
---@return number? roadX nil if there are no roads
---@return number? roadZ
---@return number? distance
function TerrainModel:closestRoadPoint(x, z)
    local cx = math.floor(x / ROAD_BUCKET_M)
    local cz = math.floor(z / ROAD_BUCKET_M)
    local b = self.bucketBounds
    -- Past this ring there are no more buckets with roads
    local lastRing =
        math.max(math.abs(cx - b.minX), math.abs(cx - b.maxX), math.abs(cz - b.minZ), math.abs(cz - b.maxZ))
    local bestX, bestZ, bestDistanceSquared
    for ring = 0, lastRing do
        -- Every bucket in this ring is at least (ring - 1) buckets away
        local ringMinDistance = math.max(0, ring - 1) * ROAD_BUCKET_M
        local ringIsBeyondBest = bestDistanceSquared and ringMinDistance * ringMinDistance > bestDistanceSquared
        if ringIsBeyondBest then
            break
        end
        for _, cell in ipairs(ringBuckets(cx, cz, ring)) do
            local bucket = self.roadBuckets[bucketKey(cell[1], cell[2])]
            for _, segment in ipairs(bucket or {}) do
                local px, pz, d2 = closestOnSegment(segment, x, z)
                if not bestDistanceSquared or d2 < bestDistanceSquared then
                    bestX, bestZ, bestDistanceSquared = px, pz, d2
                end
            end
        end
    end
    if not bestX then
        return nil
    end
    return bestX, bestZ, math.sqrt(bestDistanceSquared)
end

---Decode a surface row into run end columns and their land.SurfaceType values,
---caching the result.
---@param row integer
---@return { ends: integer[], values: integer[] }
function TerrainModel:surfaceRow(row)
    local decoded = self.decodedRows[row]
    if decoded then
        return decoded
    end
    -- Expand value, run length pairs into run end columns
    local runs = parseNumbers(self.surface.rows[row])
    decoded = { ends = {}, values = {} }
    local column = 0
    for i = 1, #runs, 2 do
        column = column + runs[i + 1]
        decoded.values[#decoded.values + 1] = runs[i]
        decoded.ends[#decoded.ends + 1] = column
    end
    self.decodedRows[row] = decoded
    return decoded
end

---@param x number DCS x
---@param z number DCS z
---@return boolean onRoad True within ROAD_HALF_WIDTH_M of a road line
function TerrainModel:isOnRoad(x, z)
    local maxDistanceSquared = ROAD_HALF_WIDTH_M * ROAD_HALF_WIDTH_M
    for bx = math.floor((x - ROAD_HALF_WIDTH_M) / ROAD_BUCKET_M), math.floor((x + ROAD_HALF_WIDTH_M) / ROAD_BUCKET_M) do
        for bz = math.floor((z - ROAD_HALF_WIDTH_M) / ROAD_BUCKET_M), math.floor((z + ROAD_HALF_WIDTH_M) / ROAD_BUCKET_M) do
            for _, segment in ipairs(self.roadBuckets[bucketKey(bx, bz)] or {}) do
                local _, _, d2 = closestOnSegment(segment, x, z)
                if d2 <= maxDistanceSquared then
                    return true
                end
            end
        end
    end
    return false
end

---@param x number DCS x
---@param z number DCS z
---@return integer surfaceType land.SurfaceType; LAND outside the grid
function TerrainModel:surfaceAt(x, z)
    if self:isOnRoad(x, z) then
        return SURFACE_ROAD
    end
    local grid = self.surface
    local row = math.floor((grid.northX - x) / grid.cellSize) + 1
    local column = math.floor((z - grid.westZ) / grid.cellSize)
    local insideRows = row >= 1 and row <= #grid.rows
    local insideColumns = column >= 0 and column < grid.columns
    if not (insideRows and insideColumns) then
        return SURFACE_LAND
    end
    local decoded = self:surfaceRow(row)
    -- Binary search for the run containing the column
    local lo, hi = 1, #decoded.ends
    while lo < hi do
        local mid = math.floor((lo + hi) / 2)
        if decoded.ends[mid] > column then
            hi = mid
        else
            lo = mid + 1
        end
    end
    return decoded.values[lo]
end

---Read one elevation cell. Cells past an edge have the height of the edge.
---@param grid TerrainGrid
---@param row integer 0 is the north row
---@param column integer 0 is the west column
---@return integer height Meters
local function elevationCell(grid, row, column)
    row = math.max(0, math.min(grid.rows - 1, row))
    column = math.max(0, math.min(grid.columns - 1, column))
    local offset = (row * grid.columns + column) * 2
    local low, high = grid.data:byte(offset + 1, offset + 2)
    local value = high * 256 + low
    return value >= 32768 and value - 65536 or value
end

---Interpolate the ground height between the four nearest elevation cells.
---@param x number DCS x
---@param z number DCS z
---@return number height Meters above sea level; 0 at sea
function TerrainModel:heightAt(x, z)
    local grid = self.grids.elevation
    -- A cell's height is at its center
    local rowPosition = (grid.northX - x) / grid.cellSize - 0.5
    local columnPosition = (z - grid.westZ) / grid.cellSize - 0.5
    local row, column = math.floor(rowPosition), math.floor(columnPosition)
    local south, east = rowPosition - row, columnPosition - column
    local northHeight = elevationCell(grid, row, column) * (1 - east) + elevationCell(grid, row, column + 1) * east
    local southHeight = elevationCell(grid, row + 1, column) * (1 - east)
        + elevationCell(grid, row + 1, column + 1) * east
    return northHeight * (1 - south) + southHeight * south
end

---@param grid TerrainGrid
---@param row integer 0 is the north row
---@param column integer 0 is the west column
---@return boolean
local function isTownCell(grid, row, column)
    local isInside = row >= 0 and row < grid.rows and column >= 0 and column < grid.columns
    if not isInside then
        return false
    end
    local bytesPerRow = math.ceil(grid.columns / 8)
    local byte = grid.data:byte(row * bytesPerRow + math.floor(column / 8) + 1)
    -- The first column of each byte is its highest bit
    return math.floor(byte / 2 ^ (7 - column % 8)) % 2 == 1
end

---List the buildings near a point. The export has no buildings, so the model puts
---one at the center of every town cell. Real towns also have open cells.
---@param x number DCS x
---@param z number DCS z
---@param radius number Meters
---@return { x: number, z: number }[]
function TerrainModel:buildingsNear(x, z, radius)
    local grid = self.grids.towns
    local buildings = {}
    local firstRow = math.floor((grid.northX - x - radius) / grid.cellSize)
    local lastRow = math.floor((grid.northX - x + radius) / grid.cellSize)
    local firstColumn = math.floor((z - radius - grid.westZ) / grid.cellSize)
    local lastColumn = math.floor((z + radius - grid.westZ) / grid.cellSize)
    for row = firstRow, lastRow do
        for column = firstColumn, lastColumn do
            local buildingX = grid.northX - (row + 0.5) * grid.cellSize
            local buildingZ = grid.westZ + (column + 0.5) * grid.cellSize
            local isNear = (buildingX - x) ^ 2 + (buildingZ - z) ^ 2 <= radius * radius
            if isNear and isTownCell(grid, row, column) then
                buildings[#buildings + 1] = { x = buildingX, z = buildingZ }
            end
        end
    end
    return buildings
end

---Convert DCS x, z to latitude and longitude.
---@param x number
---@param z number
---@return number lat Degrees
---@return number lon Degrees
function TerrainModel:toLatLon(x, z)
    return tmInverse(self.projection, z, x)
end

---Convert latitude and longitude to DCS x, z.
---@param lat number Degrees
---@param lon number Degrees
---@return number x
---@return number z
function TerrainModel:fromLatLon(lat, lon)
    local easting, northing = tmForward(self.projection, lat, lon)
    return northing, easting
end

---Convert latitude and longitude to an MGRS table as coord.LLtoMGRS returns
---it. Ignores the Norway and Svalbard zone exceptions, which no DCS map covers.
---@param lat number Degrees
---@param lon number Degrees
---@return { UTMZone: string, MGRSDigraph: string, Easting: number, Northing: number }
function TerrainModel.toMGRS(lat, lon)
    local zone = math.floor((lon + 180) / UTM_ZONE_WIDTH_DEG) + 1
    local bandIndex = math.floor((lat - MGRS_SOUTH_LIMIT_DEG) / MGRS_BAND_HEIGHT_DEG) + 1
    bandIndex = math.max(1, math.min(#MGRS_BAND_LETTERS, bandIndex))
    local band = MGRS_BAND_LETTERS:sub(bandIndex, bandIndex)
    local utm = {
        centralMeridian = (zone - 1) * UTM_ZONE_WIDTH_DEG - 180 + UTM_ZONE_WIDTH_DEG / 2,
        scaleFactor = UTM_SCALE_FACTOR,
        falseEasting = UTM_FALSE_EASTING,
        falseNorthing = lat < 0 and UTM_FALSE_NORTHING_SOUTH or 0,
    }
    local easting, northing = tmForward(utm, lat, lon)

    local columnLetters = MGRS_COLUMN_LETTERS[(zone - 1) % #MGRS_COLUMN_LETTERS + 1]
    local column = math.floor(easting / MGRS_SQUARE_M)
    local rowOffset = zone % 2 == 0 and MGRS_EVEN_ZONE_ROW_OFFSET or 0
    local row = (math.floor(northing / MGRS_SQUARE_M) + rowOffset) % #MGRS_ROW_LETTERS + 1
    return {
        UTMZone = zone .. band,
        MGRSDigraph = columnLetters:sub(column, column) .. MGRS_ROW_LETTERS:sub(row, row),
        Easting = easting % MGRS_SQUARE_M,
        Northing = northing % MGRS_SQUARE_M,
    }
end

return TerrainModel
