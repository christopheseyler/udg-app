class_name SettingsCameraPage
extends VBoxContainer

## Onglet Camera de l'ecran Settings (issue #10) : interrupteur "Use camera"
## (Webcam.enabled), etat et mesures de la capture (voir l'autoload Webcam),
## et apercu en direct avec un repere de visee
## (tiers, croix) pour orienter et incliner la camera. "Full screen" ouvre le
## meme apercu sur tout l'ecran ; un appui n'importe ou le referme.
##
## La page tient la camera (Webcam.start avec apercu) tant qu'elle est
## affichee. L'image est retournee a l'affichage (Webcam.UPSIDE_DOWN) : la
## camera est montee a l'envers.

## Noeud qui recoit l'apercu plein ecran (la racine de l'ecran Settings).
@export var fullscreen_parent: Control

@onready var enable_toggle: CheckButton = $EnableRow/EnableToggle
@onready var fullscreen_button: Button = $EnableRow/FullScreenButton
@onready var status_label: Label = $StatusLabel
@onready var stats_label: Label = $StatsLabel
@onready var preview_rect: TextureRect = $Preview/Frame/Image
@onready var aim: WebcamAimOverlay = $Preview/Frame/Aim
@onready var placeholder_label: Label = $Preview/Frame/PlaceholderLabel

var _fullscreen: Control
var _fullscreen_rect: TextureRect
var _fullscreen_aim: WebcamAimOverlay

func _ready() -> void:
	preview_rect.flip_h = Webcam.UPSIDE_DOWN
	preview_rect.flip_v = Webcam.UPSIDE_DOWN
	enable_toggle.toggled.connect(Webcam.set_enabled)
	fullscreen_button.pressed.connect(_open_fullscreen)
	PressScale.attach(fullscreen_button)
	Webcam.settings_changed.connect(_refresh)
	Webcam.status_changed.connect(_refresh)
	Webcam.stats_updated.connect(_refresh_stats)
	Webcam.preview_updated.connect(_on_preview_updated)
	visibility_changed.connect(_on_visibility_changed)
	_build_fullscreen()
	_refresh()

func _exit_tree() -> void:
	Webcam.stop(self)

## Appele par l'ecran a chaque affichage ou masquage de l'onglet.
func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		Webcam.start(self, true)
	else:
		Webcam.stop(self)
		_close_fullscreen()

func _refresh() -> void:
	enable_toggle.set_pressed_no_signal(Webcam.enabled)
	enable_toggle.disabled = not Webcam.is_supported()
	status_label.text = _status_text()
	var texture := Webcam.get_preview_texture() if Webcam.status == Webcam.Status.STREAMING else null
	preview_rect.texture = texture
	_fullscreen_rect.texture = texture
	placeholder_label.visible = texture == null
	placeholder_label.text = _placeholder_text()
	fullscreen_button.disabled = texture == null
	if texture == null:
		_close_fullscreen()
	_refresh_stats()
	_on_preview_updated()

func _refresh_stats() -> void:
	stats_label.text = Webcam.stats_text() if Webcam.status == Webcam.Status.STREAMING else ""

func _on_preview_updated() -> void:
	aim.queue_redraw()
	if _fullscreen.visible:
		_fullscreen_aim.queue_redraw()

func _status_text() -> String:
	match Webcam.status:
		Webcam.Status.UNSUPPORTED:
			return "The camera is not available on this system."
		Webcam.Status.DISABLED:
			return "The camera is off."
		Webcam.Status.SEARCHING:
			return "Opening the camera..." if not Webcam.device_name.is_empty() else "Looking for the camera..."
		Webcam.Status.NO_CAMERA:
			return "No camera found. Plug a USB webcam."
		Webcam.Status.STREAMING:
			return "%s - %s" % [Webcam.device_name, Webcam.format_text]
		Webcam.Status.ERROR:
			return "Camera error: %s" % Webcam.error_text
	return ""

func _placeholder_text() -> String:
	match Webcam.status:
		Webcam.Status.DISABLED:
			return "Camera off"
		Webcam.Status.UNSUPPORTED:
			return "No camera on this system"
		Webcam.Status.NO_CAMERA:
			return "No camera"
		Webcam.Status.ERROR:
			return "Camera error"
	return "..."

# --- Plein ecran --------------------------------------------------------------

func _build_fullscreen() -> void:
	_fullscreen = Control.new()
	_fullscreen.visible = false
	_fullscreen.mouse_filter = Control.MOUSE_FILTER_STOP
	_fullscreen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fullscreen.gui_input.connect(_on_fullscreen_input)
	var background := ColorRect.new()
	background.color = Color.BLACK
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fullscreen.add_child(background)
	_fullscreen_rect = TextureRect.new()
	_fullscreen_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fullscreen_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fullscreen_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_fullscreen_rect.flip_h = Webcam.UPSIDE_DOWN
	_fullscreen_rect.flip_v = Webcam.UPSIDE_DOWN
	_fullscreen_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fullscreen.add_child(_fullscreen_rect)
	_fullscreen_aim = WebcamAimOverlay.new()
	_fullscreen_aim.image = _fullscreen_rect
	_fullscreen_aim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fullscreen.add_child(_fullscreen_aim)
	var hint := Label.new()
	hint.text = "Tap anywhere to close"
	hint.modulate = Color(1, 1, 1, 0.7)
	hint.add_theme_font_size_override("font_size", 32)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint.offset_bottom = -24
	_fullscreen.add_child(hint)
	(fullscreen_parent if fullscreen_parent else self).add_child.call_deferred(_fullscreen)

func _open_fullscreen() -> void:
	_fullscreen.visible = true
	_fullscreen_aim.queue_redraw()

func _close_fullscreen() -> void:
	if _fullscreen:
		_fullscreen.visible = false

func _on_fullscreen_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_close_fullscreen()
		_fullscreen.accept_event()
