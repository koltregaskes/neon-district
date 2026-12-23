extends SceneTree
## Plays one recorded input stream on a fresh simulation and prints the final state hash.
## Environment: PLAY_REPLAY (file). Exit 1 if the run diverges from the checkpoints stored in the file.

func _init() -> void:
	var data := SimData.new()
	if not data.load_all():
		print("REPLAY FAIL: data did not load"); quit(2); return
	var rep := PlayReplay.new()
	if not rep.load_file(OS.get_environment("PLAY_REPLAY")):
		print("REPLAY FAIL: could not read ", OS.get_environment("PLAY_REPLAY")); quit(2); return
	if rep.tuning_hash != data.tuning_hash:
		print("REPLAY FAIL: recorded with different tuning"); quit(2); return
	var h := rep.run(data, true)
	print("REPLAY seed=%d ticks=%d hash=%s recorded=%s %s" % [rep.seed_value, rep.ticks, h, rep.final_hash, "MATCH" if h == rep.final_hash else "DIFFERENT"])
	quit(0 if h == rep.final_hash else 1)
