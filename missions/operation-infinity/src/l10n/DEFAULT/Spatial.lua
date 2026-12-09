-- Guard against multiple script loads
if _G.SpatialLoaded then
    env.info("[Spatial] Script already loaded, skipping")
    return
end
_G.SpatialLoaded = true

---2D geometry functions for distance calculations and random positioning.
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

---Generate a uniformly distributed random point within a radius of a center point.
---@param center Vec2
---@param radius number
---@return Vec2
function Spatial:randomPointInRadius(center, radius)
    local angle = math.random() * 2 * math.pi
    local distance = math.sqrt(math.random()) * radius
    return {
        x = center.x + distance * math.cos(angle),
        y = center.y + distance * math.sin(angle),
    }
end

env.info("[Spatial] Loaded successfully")
