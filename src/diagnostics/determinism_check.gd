extends Control
## Runs the determinism suite ON DEVICE (Android) and shows / saves the hashes
## so they can be compared with tests/determinism/golden/sim_v1.json.

func _ready() -> void:
	var label := Label.new()
	label.text = "Running determinism suite..."
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(label)
	await get_tree().process_frame
	var res := DeterminismSuite.run_all()
	var text := "arch=%s os=%s\n" % [Engine.get_architecture_name(), OS.get_name()]
	for k: String in res:
		text += "%s chain=%s final=%s\n" % [k, res[k]["tick_chain"], res[k]["final"]]
	label.text = text
	print("DETERMINISM_DEVICE " + JSON.stringify(res))
	FileAccess.open("user://determinism_result.json", FileAccess.WRITE).store_string(JSON.stringify(res))
