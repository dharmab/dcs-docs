-- Map geometry
--
-- Calculates distances, bearings, and offsets between map positions, and
-- generates random positions within circles and rings. Other scripts use
-- these calculations to place units, route ships and aircraft, and report
-- bearing and range.

-- Guard against multiple script loads
if _G.Spatial then
    Logging:create("Spatial").info("script already loaded")
    return
end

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
---Returns `{ x = 0, y = 0 }, 0` when `from` and `to` coincide.
---@param from Vec2
---@param to Vec2
---@return Vec2 direction Unit vector
---@return number distance Meters
function Spatial:getDirection(from, to)
    local dx = to.x - from.x
    local dy = to.y - from.y
    local distance = math.sqrt(dx * dx + dy * dy)
    if distance == 0 then
        return { x = 0, y = 0 }, 0
    end
    return { x = dx / distance, y = dy / distance }, distance
end

---Convert a Vec3 (x north, y up, z east) to a Vec2 (x north, y east).
---@param vec3 Vec3
---@return Vec2
function Spatial:toVec2(vec3)
    return { x = vec3.x, y = vec3.z }
end

---Convert a Vec2 to a Vec3 on the ground.
---@param pos Vec2
---@return Vec3
function Spatial:toVec3OnGround(pos)
    return { x = pos.x, y = land.getHeight(pos), z = pos.y }
end

---Calculate the arithmetic mean position of a non-empty list of points.
---@param points Vec2[] At least one point
---@return Vec2 centroid Mean position of the points
function Spatial:centroid(points)
    local centroid = { x = 0, y = 0 }
    for _, point in ipairs(points) do
        centroid.x = centroid.x + point.x
        centroid.y = centroid.y + point.y
    end
    centroid.x = centroid.x / #points
    centroid.y = centroid.y / #points
    return centroid
end

---Build a unit vector pointing along `angle`.
---@param angle number Radians clockwise from north
---@return Vec2
function Spatial:unitVector(angle)
    return { x = math.cos(angle), y = math.sin(angle) }
end

---Offset a point by `forward` meters along `course` and `right` meters to its right.
---@param origin Vec2
---@param course number Radians clockwise from north
---@param forward number Meters
---@param right number Meters
---@return Vec2
function Spatial:offsetPoint(origin, course, forward, right)
    return {
        x = origin.x + forward * math.cos(course) - right * math.sin(course),
        y = origin.y + forward * math.sin(course) + right * math.cos(course),
    }
end

---Get the diameter of a level turn.
---@param trueAirspeed number m/s
---@param bank number Radians
---@return number diameter Meters
function Spatial:turnDiameter(trueAirspeed, bank)
    return 2 * trueAirspeed * trueAirspeed / (Measure.gravity * math.tan(bank))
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

---Return a uniformly distributed random number in `[min, max)`.
---@param min number
---@param max number
---@return number value Uniformly distributed in [min, max)
function Spatial:randomBetween(min, max)
    return min + math.random() * (max - min)
end

---Return a uniformly distributed random number in `[-magnitude, magnitude)`.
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

Logging:create("Spatial").info("script loaded")
