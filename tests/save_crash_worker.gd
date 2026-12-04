extends SceneTree

const Store = preload("res://scripts/autoload/save_manager.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3:
		quit(2)
		return

	var store := Store.new()
	store.save_path = args[0]
	var loaded := store.load_state()
	if loaded != OK or store.active_run().is_empty():
		store.free()
		quit(3)
		return
	var result := OK
	match args[1]:
		"before":
			# Simulate interruption during preparation and the Windows inactive-slot rename.
			var pending := FileAccess.open(store.save_path + ".tmp", FileAccess.WRITE)
			if pending == null:
				result = FileAccess.get_open_error()
			else:
				pending.store_string("interrupted prepare")
				pending.flush()
				pending.close()
				var inactive := store.save_path + ".alt" if store._live_path == store.save_path else store.save_path
				result = DirAccess.remove_absolute(inactive)
		"after":
			result = store.settle_active_run(store.active_run()["id"])
		_:
			result = ERR_INVALID_PARAMETER
	store.free()
	if result != OK:
		quit(4)
		return

	var marker := FileAccess.open(args[2], FileAccess.WRITE)
	if marker == null:
		quit(5)
		return
	marker.store_string("ready")
	marker.close()
	await create_timer(20.0).timeout
	quit(6)
