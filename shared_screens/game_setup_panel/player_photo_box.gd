class_name PlayerPhotoBox
extends VBoxContainer

## Photo d'un joueur avec ses boutons, partagee par le profil
## (PlayerProfilePanel) et l'edition d'un joueur (PlayerEditPanel) : un cadre
## carre et, dessous, Camera et File.
##
## - File ("Photo" sans camera, masque si allow_file est faux) choisit une
##   image sur le disque (cle USB, ...).
## - Avec la webcam (Webcam.enabled, issue #10), le cadre peut montrer
##   l'apercu en direct (show_photo(..., true)), et Camera lance un compte a
##   rebours 3-2-1 puis prend la photo (carre au centre de l'image) ;
##   "Retake" recommence.
##
## La photo prise ou choisie reste en attente jusqu'a save_pending(), appele
## par le panneau a l'enregistrement. La boite tient la camera tant que
## l'apercu est affiche (boite visible et dans l'arbre).

## Photo prise ou image choisie (en attente d'enregistrement).
signal photo_changed
## Image choisie illisible.
signal photo_error(message: String)

const PHOTO_PLACEHOLDER := preload("res://assets/ui/setup/icon_person.svg")
const PHOTO_FILTERS: Array[String] = ["*.png, *.jpg, *.jpeg, *.webp ; Images"]
## Nombre de secondes du compte a rebours avant la photo.
const COUNTDOWN := 3
## Delai apres le debut de la capture avant le compte a rebours : la camera
## regle son exposition.
const SETTLE_MS := 1000
## Abandon du compte a rebours si la camera ne donne pas d'image.
const CAMERA_TIMEOUT_MS := 8000
const POLL_INTERVAL_S := 0.2
## Taille du texte du bouton File, seul ou a cote de Camera.
const FILE_FONT_ALONE := 44
const FILE_FONT_PAIRED := 30
## Marge laterale du texte des boutons Camera / File (PillButton : 40, trop
## large pour deux boutons sous la photo).
const PHOTO_BUTTON_SIDE_MARGIN := 10.0

## Cote du cadre de la photo.
@export var frame_size := 280
## Bouton File (choix d'une image sur le disque).
@export var allow_file := true

@onready var photo_frame: Control = $PhotoFrame
@onready var photo_rect: TextureRect = $PhotoFrame/Photo
@onready var flash_rect: ColorRect = $PhotoFrame/Flash
@onready var countdown_label: Label = $PhotoFrame/CountdownLabel
@onready var frame_label: Label = $PhotoFrame/FrameLabel
@onready var camera_button: Button = $PhotoButtons/CameraButton
@onready var file_button: Button = $PhotoButtons/FileButton

## Image choisie, importee a l'enregistrement.
var _pending_path := ""
## Photo prise a la webcam, enregistree a l'enregistrement (exclut
## _pending_path).
var _pending_image: Image
## Photo affichee hors apercu (enregistree, choisie ou prise).
var _still: Texture2D = PHOTO_PLACEHOLDER
var _file_dialog: FileDialog
## Le cadre montre l'apercu de la webcam (la camera tourne si la boite est
## affichee, voir _sync_camera).
var _live := false
## La boite est inscrite aupres de Webcam.
var _camera_held := false
## Compte a rebours en cours (_count : secondes restantes, 0 en attente
## d'image).
var _counting := false
var _count := 0
var _wait_started_msec := 0
## Change a chaque arret / depart du compte a rebours : les minuteries d'un
## compte a rebours abandonne ne font plus rien.
var _countdown_serial := 0

## La webcam peut prendre des photos (camera geree et activee).
static func camera_available() -> bool:
	return Webcam.is_supported() and Webcam.enabled

func _ready() -> void:
	photo_frame.custom_minimum_size = Vector2(frame_size, frame_size)
	file_button.pressed.connect(_choose_photo)
	camera_button.pressed.connect(_start_countdown)
	for button: Button in [camera_button, file_button]:
		PressScale.attach(button)
		_narrow_side_margins(button)
		# Le clavier a l'ecran ecrit dans le champ qui a le focus : le nom en
		# cours de saisie le garde.
		button.focus_mode = Control.FOCUS_NONE
	Webcam.settings_changed.connect(_on_webcam_changed)
	Webcam.status_changed.connect(_on_webcam_changed)
	visibility_changed.connect(_sync_camera)
	_refresh_frame()

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_ENTER_TREE:
			# L'ecran de selection sort de l'arbre pendant une partie : apercu
			# repris au retour.
			if is_node_ready():
				_sync_camera()
		NOTIFICATION_EXIT_TREE:
			_release_camera()

## Affiche `still` (photo enregistree, ou null pour la silhouette) et oublie
## la photo en attente ; `live` montre plutot l'apercu de la webcam.
func show_photo(still: Texture2D, live := false) -> void:
	_clear_pending()
	_still = still if still else PHOTO_PLACEHOLDER
	_set_live(live)

## Arrete l'apercu (le cadre garde la photo affichee).
func stop_camera() -> void:
	_set_live(false)

func has_pending() -> bool:
	return _pending_image != null or not _pending_path.is_empty()

## Enregistre la photo en attente comme photo du joueur `id`.
func save_pending(id: String) -> void:
	if _pending_image:
		PlayerDatabase.set_photo_image(id, _pending_image)
	elif not _pending_path.is_empty():
		PlayerDatabase.set_photo(id, _pending_path)
	_clear_pending()

func _clear_pending() -> void:
	_pending_path = ""
	_pending_image = null

## Copie les styles du bouton avec une marge laterale reduite.
func _narrow_side_margins(button: Button) -> void:
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]:
		var style := button.get_theme_stylebox(state).duplicate() as StyleBox
		style.content_margin_left = PHOTO_BUTTON_SIDE_MARGIN
		style.content_margin_right = PHOTO_BUTTON_SIDE_MARGIN
		button.add_theme_stylebox_override(state, style)

func _choose_photo() -> void:
	if _file_dialog == null:
		_file_dialog = FileDialog.new()
		_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_file_dialog.filters = PackedStringArray(PHOTO_FILTERS)
		_file_dialog.title = "Choose a photo"
		_file_dialog.file_selected.connect(_on_photo_selected)
		add_child(_file_dialog)
	_file_dialog.popup_centered_ratio(0.7)

func _on_photo_selected(path: String) -> void:
	var image := Image.load_from_file(path)
	if image == null or image.is_empty():
		photo_error.emit("This image cannot be read.")
		return
	_clear_pending()
	_pending_path = path
	_still = ImageTexture.create_from_image(image)
	_set_live(false)
	photo_changed.emit()

# --- Webcam -------------------------------------------------------------------

## Bouton Camera seulement avec la webcam ; File prend alors la moitie.
func _refresh_buttons() -> void:
	camera_button.visible = camera_available()
	camera_button.disabled = _counting
	camera_button.text = "Retake" if _pending_image else "Camera"
	file_button.visible = allow_file
	file_button.text = "File" if camera_button.visible else "Photo"
	file_button.add_theme_font_size_override("font_size",
			FILE_FONT_PAIRED if camera_button.visible else FILE_FONT_ALONE)

## Passe le cadre en apercu de la webcam (on) ou en photo fixe (off).
func _set_live(on: bool) -> void:
	_live = on and camera_available()
	_sync_camera()

## Tient la camera tant que l'apercu est voulu et la boite affichee ; met a
## jour le cadre.
func _sync_camera() -> void:
	var want := _live and is_inside_tree() and is_visible_in_tree() and camera_available()
	if want and not _camera_held:
		_camera_held = true
		Webcam.start(self, true)
	elif not want:
		_release_camera()
	_refresh_frame()

func _release_camera() -> void:
	_stop_countdown()
	if _camera_held:
		_camera_held = false
		Webcam.stop(self)

func _on_webcam_changed() -> void:
	if not camera_available():
		_live = false
	_sync_camera()

func _refresh_frame() -> void:
	if not is_node_ready():
		return
	var texture: Texture2D = _still
	var message := ""
	var live := _live and _camera_held
	if live:
		if Webcam.status == Webcam.Status.STREAMING:
			texture = Webcam.get_preview_texture()
			live = texture != null
		else:
			message = _camera_message()
			live = false
	photo_rect.texture = texture
	# L'image de la camera est a l'envers ; l'apercu montre le carre central.
	photo_rect.flip_h = live and Webcam.UPSIDE_DOWN
	photo_rect.flip_v = live and Webcam.UPSIDE_DOWN
	photo_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if live \
			else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	photo_rect.modulate.a = 1.0 if message.is_empty() else 0.35
	frame_label.text = message
	frame_label.visible = not message.is_empty() and not countdown_label.visible
	_refresh_buttons()

func _camera_message() -> String:
	match Webcam.status:
		Webcam.Status.NO_CAMERA:
			return "No camera"
		Webcam.Status.ERROR:
			return "Camera error"
		Webcam.Status.DISABLED, Webcam.Status.UNSUPPORTED:
			return "Camera off"
	return "Opening the camera..."

## Bouton Camera / Retake : apercu, puis compte a rebours des que la camera
## donne une image stable.
func _start_countdown() -> void:
	if not camera_available():
		return
	_set_live(true)
	_countdown_serial += 1
	_counting = true
	_count = 0
	_wait_started_msec = Time.get_ticks_msec()
	_refresh_buttons()
	_countdown_step(_countdown_serial)

func _stop_countdown() -> void:
	_countdown_serial += 1
	_counting = false
	if countdown_label:
		countdown_label.visible = false

func _countdown_step(serial: int) -> void:
	if serial != _countdown_serial:
		return
	var streaming := Webcam.status == Webcam.Status.STREAMING
	if _count > 0 and not streaming:
		# Image perdue pendant le compte a rebours (camera debranchee, ...).
		_stop_countdown()
		_refresh_frame()
		return
	if _count == 0:
		# Attente d'une image stable (camera ouverte depuis SETTLE_MS).
		var now := Time.get_ticks_msec()
		var stable := streaming and now - Webcam.streaming_since_msec >= SETTLE_MS
		if not stable:
			if now - _wait_started_msec >= CAMERA_TIMEOUT_MS:
				_stop_countdown()
				_refresh_frame()
				return
			get_tree().create_timer(POLL_INTERVAL_S).timeout.connect(_countdown_step.bind(serial))
			return
		_count = COUNTDOWN
	elif _count == 1:
		_shoot()
		return
	else:
		_count -= 1
	countdown_label.text = str(_count)
	countdown_label.visible = true
	frame_label.visible = false
	UiSounds.play_click()
	get_tree().create_timer(1.0).timeout.connect(_countdown_step.bind(serial))

## Fin du compte a rebours : photo carree, retournee, au centre de l'image.
func _shoot() -> void:
	_stop_countdown()
	var image := Webcam.take_photo()
	if image == null or image.is_empty():
		_refresh_frame()
		return
	UiSounds.play_select()
	var side := mini(image.get_width(), image.get_height())
	image = image.get_region(Rect2i((image.get_width() - side) / 2,
			(image.get_height() - side) / 2, side, side))
	_clear_pending()
	_pending_image = image
	_still = ImageTexture.create_from_image(image)
	_set_live(false)
	flash_rect.modulate.a = 0.85
	create_tween().tween_property(flash_rect, "modulate:a", 0.0, 0.35)
	photo_changed.emit()
