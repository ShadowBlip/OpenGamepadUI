@icon("res://assets/editor-icons/streamline--desktop-game-solid.svg")
extends Node
class_name Gamescope

## Manages gamescope.
##
## The [Gamescope] class is responsible for loading a [GamescopeInstance] and
## calling its 'process()' method each frame.

@export var instance: GamescopeInstance = load("res://core/systems/gamescope/gamescope.tres") as GamescopeInstance

# Keep a reference to xwayland instances so they are not cleaned up automatically
var _xwaylands: Array[GamescopeDBusXWayland]
var logger := Log.get_logger("Gamescope")
var _retry_time := 0.0


func _ready() -> void:
	# The gamescope-dbus daemon may not have published a display yet when OGUI
	# starts alongside gamescope. Wait briefly so consumers that cache an
	# XWayland at load time do not cache a null result.
	var deadline := Time.get_ticks_msec() + 1000
	while instance.rescan() == 0:
		if Time.get_ticks_msec() > deadline:
			break
		OS.delay_msec(100)

	_xwaylands = instance.get_xwaylands()
	if _xwaylands.is_empty():
		logger.warn("Gamescope not detected. Unexpected behavior expected.")
	else:
		logger.info("Detected %d Gamescope display(s)" % _xwaylands.size())


func _process(_delta: float) -> void:
	if not instance:
		return

	# Keep looking for gamescope in case it starts after OpenGamepadUI
	if _xwaylands.is_empty():
		_retry_time -= _delta
		if _retry_time <= 0.0:
			_retry_time = 1.0
			if instance.rescan() > 0:
				_xwaylands = instance.get_xwaylands()
				logger.info("Detected %d Gamescope display(s)" % _xwaylands.size())

	instance.process()
