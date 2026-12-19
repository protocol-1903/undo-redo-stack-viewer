-- ============================================================================
-- HUMAN-CREATED SOFTWARE
-- Human-authored. Original work. Not AI-generated.
-- AI training, fine-tuning, dataset creation, and model evaluation prohibited.
-- See LICENSE for complete terms.
-- ============================================================================

---@namespace undo-redo-stack-viewer

local glib = require "__glib__.glib"

local handlers = {}

---@class storage
---@field players table<uint32, {selected: "undo"|"redo"}>
storage = {}

script.on_init(function()
  storage.players = storage.players or {}
end)

---@param event EventData.on_player_created
script.on_event(defines.events.on_player_created, function(event)
  storage.players[event.player_index] = { selected = "undo" }
end)

---@param event EventData.on_player_removed
script.on_event(defines.events.on_player_removed, function(event)
  storage.players[event.player_index] = nil
end)

---@param player_index uint32
---@return LuaGuiElement
local function build_gui(player_index)
  local player = game.get_player(player_index)
  return player.gui.screen["undo-redo-viewer"] or glib.add(player.gui.screen, {
    args = { type = "frame", name = "undo-redo-viewer", direction = "vertical" },
    elem_mods = { auto_center = true },
    style_mods = { natural_width = 300 },
    _closed = handlers.confirm,
    {
      args = { type = "flow" },
      style_mods = { horizontal_spacing = 8 },
      drag_target = "undo-redo-viewer",
      {
        args = { type = "label", caption = { "undo-redo-viewer.title" }, style = "frame_title" },
        style_mods = { top_margin = -3, bottom_margin = 3 },
        drag_target = "undo-redo-viewer",
      },
      {
        args = { type = "empty-widget", style = "draggable_space_header" },
        style_mods = { right_margin = 4, horizontally_stretchable = true, height = 24 },
        drag_target = "undo-redo-viewer",
      },
      {
        args = { type = "sprite-button", style = "close_button", sprite = "utility/close" },
        _click = handlers.close,
      },
    },
    {
      args = { type = "frame", name = "main", style = "inside_shallow_frame_with_padding", direction = "vertical" },
      {
        args = { type = "radiobutton", name = "undo", caption = { "", { "controls.undo" }, ",", { "undo-redo-viewer.items", 0 } }, state = false },
        _click = handlers.change_context,
      },
      {
        args = { type = "radiobutton", name = "redo", caption = { "", { "controls.redo" }, ",", { "undo-redo-viewer.items", 0 } }, state = false },
        _click = handlers.change_context,
      },
      {
        args = { type = "line", name = "line" },
        style_mods = { horizontally_stretchable = true },
      },
      {
        args = { type = "flow", name = "stack", direction = "vertical" },
      },
    },
  })
end

---@class NestedContent
---@field name string|LocalisedString
---@field content NestedContent[]
---@field simple_content (string|LocalisedString)[]

---@param content NestedContent
local function build_nested_content_tree(flow, content)
  flow = glib.add(flow, {
    args = { type = "flow", direction = "vertical" },
    {
      args = { type = "flow", name = "label", direction = "horizontal" },
      {
        args = { type = "sprite-button", style = "mini_button_aligned_to_text_vertically", sprite = "utility/expand", auto_toggle = true },
        _click = handlers.expand_section,
      },
      {
        args = { type = "label", caption = content.name },
      },
    },
    {
      args = { type = "flow", name = "content", direction = "vertical", visible = false },
      style_mods = { left_margin = 10 }, -- INDENT HERE
    },
  })
  for _, text in pairs(content.simple_content) do
    glib.add(flow.content, { args = { type = "label", caption = text } })
  end
  for _, nested in pairs(content.content) do
    build_nested_content_tree(flow.content, nested)
  end
end

---@param entity BlueprintEntity
---@return NestedContent
local function build_nested_entity_content(entity)
  ---@type NestedContent
  local content = {
    name = "target: BlueprintEntity",
    content = {},
    simple_content = {
      "name: " .. entity.name,
      "position: " .. serpent.line(entity.position),
      "direction: " .. tostring(entity.direction or defines.direction.north),
      "mirror: " .. tostring(entity.mirror or false),
      "quality: " .. tostring(entity.quality or "normal"),
      entity.items and "items: BlueprintInsertPlan[]" or nil,
      -- TODO tags?
    },
  }
  return content
end

---@param player_index uint32
local function update_gui(player_index)
  local player = game.get_player(player_index) ---@cast player -?
  local parent = player.gui.screen["undo-redo-viewer"]
  if not parent then return end
  local stack = player.undo_redo_stack
  local context = storage.players[player_index].selected

  local item_count = stack["get_" .. context .. "_item_count"]()
  local undo_caption = parent.main.undo.caption
  undo_caption[4][2] = stack.get_undo_item_count()
  parent.main.undo.caption = undo_caption
  local redo_caption = parent.main.redo.caption
  redo_caption[4][2] = stack.get_redo_item_count()
  parent.main.redo.caption = redo_caption
  parent.main.undo.state = context == "undo"
  parent.main.redo.state = context == "redo"
  parent.main.stack.clear()
  for i = 1, item_count do
    ---@type UndoRedoAction[]
    local actions = stack["get_" .. context .. "_item"](i)
    ---@type NestedContent
    local content = {
      name = { "undo-redo-viewer.actions", #actions, actions[1].type },
      content = {},
      simple_content = {},
    }
    for _, action in pairs(actions) do
      ---@type NestedContent
      local nest = {
        name = { "", action.type, "  :  " },
        content = {},
        simple_content = {},
      }

      if action.type == "built-entity" then
        nest.name[4] = prototypes.entity[action.target.name].localised_name
        nest.content = { build_nested_entity_content(action.target) }
        nest.simple_content = {
          { "undo-redo-viewer.surface-index", action.surface_index or "nil" },
        }
      elseif action.type == "removed-entity" then
        nest.name[4] = prototypes.entity[action.target.name].localised_name
        nest.content = { build_nested_entity_content(action.target) }
        nest.simple_content = {
          { "undo-redo-viewer.surface-index", action.surface_index or "nil" },
        }
      elseif action.type == "built-tile" then
        nest.name[4] = action.previous_tile and prototypes.tile[action.previous_tile].localised_name
        nest.name[5] = " -> "
        nest.name[6] = prototypes.tile[action.new_tile].localised_name
        nest.simple_content = {
          { "undo-redo-viewer.new-tile",      action.new_tile or "nil" },
          { "undo-redo-viewer.previous-tile", action.previous_tile or "nil" },
          { "undo-redo-viewer.position",      serpent.line(action.position) },
          { "undo-redo-viewer.surface-index", action.surface_index or "nil" },
        }
      elseif action.type == "removed-tile" then
        nest.name[4] = prototypes.tile[action.previous_tile].localised_name
        nest.simple_content = {
          { "undo-redo-viewer.position",      serpent.line(action.position) },
          { "undo-redo-viewer.surface-index", action.surface_index or "nil" },
        }
      else
      end

      content.content[#content.content + 1] = nest
    end
    build_nested_content_tree(parent.main.stack, content)
  end
end

---@param event EventData.on_gui_click
handlers.close = function(event)
  local player = game.get_player(event.player_index) ---@cast player -?
  player.gui.screen["undo-redo-viewer"].destroy()
end

---@param event EventData.on_gui_click
handlers.change_context = function(event)
  storage.players[event.player_index].selected = event.element.name --[[@as "undo"|"redo"]]
  update_gui(event.player_index)
end

---@param event EventData.on_gui_click
handlers.expand_section = function(event)
  ---@diagnostic disable-next-line: assign-type-mismatch
  event.element.parent.parent.content.visible = event.element.toggled
end

glib.register_handlers(handlers)

script.on_event(
  {
    defines.events.on_built_entity,
    defines.events.on_player_mined_entity,
    defines.events.on_player_mined_item,
    defines.events.on_player_mined_tile,
    defines.events.on_player_built_tile,
    defines.events.on_player_deconstructed_area,
    defines.events.on_player_rotated_entity,
    defines.events.on_undo_applied,
    defines.events.on_redo_applied,
    defines.events.on_circuit_wire_added,
    defines.events.on_circuit_wire_removed,
  }, function(event)
    if not event.player_index then return end
    update_gui(event.player_index)
  end)

---@param event EventData.CustomInputEvent
script.on_event("open-undo-redo-viewer", function(event)
  build_gui(event.player_index)
  update_gui(event.player_index)
end)
