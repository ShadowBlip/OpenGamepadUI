extends GutTest

var watcher := load("res://core/systems/network/steam_menu_watcher.tres") as SteamMenuWatcher


func before_each() -> void:
	watcher.hung = false
	watcher._edges.clear()
	watcher._ever_classified = true


func test_flap_declares_hung() -> void:
	watch_signals(watcher)
	for _i in watcher.FLAP_EDGES:
		watcher._note_flip()

	assert_true(watcher.hung, "enough flips inside the flap window should declare Steam hung")
	assert_signal_emitted(watcher, "hung_changed")


func test_quiet_flips_do_not_declare_hung() -> void:
	for _i in watcher.FLAP_EDGES - 1:
		watcher._note_flip()

	assert_false(watcher.hung, "fewer flips than the threshold should not declare Steam hung")


func test_flips_before_first_classification_do_not_declare_hung() -> void:
	watcher._ever_classified = false
	for _i in watcher.FLAP_EDGES:
		watcher._note_flip()

	assert_false(watcher.hung, "flips before the first classification should not declare Steam hung")
