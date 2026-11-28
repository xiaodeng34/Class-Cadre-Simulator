var m = get_tree().current_scene
m._on_choice_selected({"button_index": 1})
Dialogic.end_timeline()
await get_tree().process_frame
await get_tree().process_frame
return {
	"enabled": m.lobby.interaction_enabled,
	"in_event": m._in_event,
	"cap_visible": m.lobby.capitalist.visible,
	"cap_pos": m.lobby.capitalist.position,
}
