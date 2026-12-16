-- j417-speakers-volume: keep the volume of the "iPad-Lautsprecher" filter sink
-- (node j417_speakers, 60-j417-speakers.conf) across restarts.
--
-- The filter takes a volume only while it runs. WirePlumber restores stream
-- volumes when the node appears, when it is still idle, so that was lost; the
-- node then reported its default 1.0 and WirePlumber saved that over the
-- user's value: 100 % after every boot. Here the volume is set again whenever
-- the sink becomes idle or running (once it has run, the filter keeps a volume
-- also while suspended) and saved only after that. Only the very first sound
-- after a start may begin a few milliseconds at the filter's default before
-- the volume is set. The node carries state.restore-props = false, which keeps
-- WirePlumber's own restore out.

log = Log.open_topic ("s-j417-volume")

local state = State ("j417-speakers-volume")
local stored = state:load ()
local live = {}   -- bound-id -> true once the sink runs with our volume set
local started = {} -- bound-id -> true once we set the volume for this node

local function props_of (node)
  for p in node:iterate_params ("Props") do
    local t = p:parse ()
    if t and t.pod_type == "Object" and t.properties then
      return t.properties
    end
  end
end

local function apply (node)
  local v = tonumber (stored.volume)
  if v == nil then
    return
  end
  local p = props_of (node)
  if p and p.channelVolumes and p.channelVolumes [1] and
      math.abs (p.channelVolumes [1] - v) < 1e-6 and
      tostring (p.mute == true) == (stored.mute or "false") then
    return
  end
  local n = (p and p.channelVolumes) and #p.channelVolumes or 2
  local vols = { "Spa:Float" }
  for _ = 1, n do
    table.insert (vols, v)
  end
  log:info (node, "setting volume " .. v)
  node:set_param ("Props", Pod.Object {
    "Spa:Pod:Object:Param:Props", "Props",
    channelVolumes = Pod.Array (vols),
    mute = stored.mute == "true",
  })
end

SimpleEventHook {
  name = "node/j417-speakers-volume-start",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "node-state-changed" },
      Constraint { "node.name", "=", "j417_speakers" },
    },
  },
  execute = function (event)
    local node = event:get_subject ()
    local id = node ["bound-id"]
    local new = event:get_properties () ["event.subject.new-state"]
    if new == "idle" or new == "running" then
      -- Only the first time: once the filter has run it keeps its volume.
      -- Setting the stored value again on every later start undid a change
      -- the user was just making (the desktop's volume feedback sound starts
      -- the sink while the slider still moves).
      if started [id] then
        return
      end
      started [id] = true
      live [id] = nil
      apply (node)
      -- what the node reports while it starts is not the user's value
      Core.timeout_add (300, function ()
        live [id] = true
        return false
      end)
    elseif new ~= "suspended" then
      live [id] = nil
      started [id] = nil
    end
  end
}:register ()

SimpleEventHook {
  name = "node/j417-speakers-volume-save",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "node-params-changed" },
      Constraint { "event.subject.param-id", "=", "Props" },
      Constraint { "node.name", "=", "j417_speakers" },
    },
  },
  execute = function (event)
    local node = event:get_subject ()
    if not live [node ["bound-id"]] then
      return
    end
    local p = props_of (node)
    if not p or not p.channelVolumes or not p.channelVolumes [1] then
      return
    end
    local v = tostring (p.channelVolumes [1])
    local m = tostring (p.mute == true)
    if v ~= stored.volume or m ~= stored.mute then
      stored.volume = v
      stored.mute = m
      state:save (stored)
      log:info (node, "saved volume " .. v)
    end
  end
}:register ()
