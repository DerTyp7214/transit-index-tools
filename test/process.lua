-- Smallest useful profile: a point, a line and an area layer
node_keys = { "natural=tree" }
way_keys = { "railway", "building" }

function node_function()
  Layer("trees", false)
  Attribute("name", Find("name"))
end

function way_function()
  if Holds("railway") then
    Layer("rails", false)
    AttributeNumeric("length", math.floor(Length() + 0.5))
  end
  if Holds("building") then
    Layer("areas", true)
  end
end
