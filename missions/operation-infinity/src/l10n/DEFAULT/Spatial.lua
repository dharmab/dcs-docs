-- Guard against multiple script loads
if _G.SpatialLoaded then
    env.info("[Spatial] Script already loaded, skipping")
    return
end
_G.SpatialLoaded = true

---2D geometry functions for distance calculations and random positioning.
---Map coordinates: x is north, y is east, angles are radians clockwise from
---north.
Spatial = {}

---Calculate the 2D Euclidean distance between two points.
---@param pos1 Vec2
---@param pos2 Vec2
---@return number distance
function Spatial:getDistance2D(pos1, pos2)
    local dx = pos1.x - pos2.x
    local dy = pos1.y - pos2.y
    return math.sqrt(dx * dx + dy * dy)
end

---Get the unit vector and distance from one point to another.
---@param from Vec2
---@param to Vec2
---@return Vec2 direction Unit vector
---@return number distance Meters
function Spatial:getDirection(from, to)
    local dx = to.x - from.x
    local dy = to.y - from.y
    local distance = math.sqrt(dx * dx + dy * dy)
    return { x = dx / distance, y = dy / distance }, distance
end

---Convert a Vec3 (x north, y up, z east) to a Vec2 (x north, y east).
---@param vec3 Vec3
---@return Vec2
function Spatial:toVec2(vec3)
    return { x = vec3.x, y = vec3.z }
end

---Get the point at a distance and angle from a center point.
---@param center Vec2
---@param angle number Radians clockwise from north
---@param distance number Meters
---@return Vec2
function Spatial:pointAt(center, angle, distance)
    return {
        x = center.x + distance * math.cos(angle),
        y = center.y + distance * math.sin(angle),
    }
end

---@param min number
---@param max number
---@return number value Uniformly distributed in [min, max)
function Spatial:randomBetween(min, max)
    return min + math.random() * (max - min)
end

---@param magnitude number
---@return number value Uniformly distributed in [-magnitude, magnitude)
function Spatial:randomSigned(magnitude)
    return self:randomBetween(-magnitude, magnitude)
end

---Generate a point at a random angle and a uniformly random distance in
---[minDistance, maxDistance] from a center point.
---@param center Vec2
---@param minDistance number Meters
---@param maxDistance number Meters
---@return Vec2
function Spatial:randomPointInRing(center, minDistance, maxDistance)
    local angle = math.random() * Measure.tau
    return self:pointAt(center, angle, self:randomBetween(minDistance, maxDistance))
end

---Generate a uniformly distributed random point within a radius of a center point.
---@param center Vec2
---@param radius number
---@return Vec2
function Spatial:randomPointInRadius(center, radius)
    local angle = math.random() * Measure.tau
    -- sqrt spreads points evenly over the disc instead of bunching them at the center
    return self:pointAt(center, angle, math.sqrt(math.random()) * radius)
end

env.info("[Spatial] Loaded successfully")
