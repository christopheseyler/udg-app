class_name PlayerProfilePanel
extends VBoxContainer

## Profil d'un joueur de la base (PlayerDatabase) : photo, nom et
## statistiques. open() affiche un joueur inscrit, open_new() prepare
## l'inscription d'un nouveau joueur (enregistre seulement a Save / Select).
## Le nom s'affiche en lecture ; le bouton crayon a cote le passe en saisie
## (name_edit_started / name_edit_finished : l'ecran parent affiche / masque
## le clavier). Un nouveau joueur s'ouvre directement en saisie du nom.
## Photo : le bouton File ("Photo" sans camera) choisit une image sur le
## disque (cle USB, ...). Avec la webcam (Webcam.enabled, issue #10), le
## cadre d'un nouveau joueur montre l'apercu en direct, et le bouton Camera
## lance un compte a rebours 3-2-1 puis prend la photo (carre au centre de
## l'image) ; "Retake" recommence. La photo n'est enregistree qu'a Save /
## Select. Le panneau tient la camera tant que l'apercu est affiche.
## Save enregistre et revient a la liste (saved), Select enregistre et
## donne ce joueur a la place en cours d'edition (selected), Back abandonne
## les modifications (back_pressed).
## Le nom ne peut etre ni vide ni deja pris par un autre joueur inscrit.

signal back_pressed
signal saved
signal selected(player_name: String)
signal name_edit_started
signal name_edit_finished

const PHOTO_PLACEHOLDER := preload("res://assets/ui/setup/icon_person.svg")
const PENCIL := preload("res://assets/ui/setup/icon_pencil.png")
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

@onready var photo_rect: TextureRect = $Content/PhotoColumn/PhotoFrame/Photo
@onready var flash_rect: ColorRect = $Content/PhotoColumn/PhotoFrame/Flash
@onready var countdown_label: Label = $Content/PhotoColumn/PhotoFrame/CountdownLabel
@onready var frame_label: Label = $Content/PhotoColumn/PhotoFrame/FrameLabel
@onready var camera_button: Button = $Content/PhotoColumn/PhotoButtons/CameraButton
@onready var file_button: Button = $Content/PhotoColumn/PhotoButtons/FileButton
@onready var name_label: Label = $Content/Info/NameRow/NameLabel
@onready var name_edit: LineEdit = $Content/Info/NameRow/NameEdit
@onready var edit_name_button: Button = $Content/Info/NameRow/EditNameButton
@onready var hint_label: Label = $Content/Info/HintLabel
@onready var stats_label: Label = $Content/Info/StatsLabel
@onready var back_button: Button = $Buttons/BackButton
@onready var save_button: Button = $Buttons/SaveButton
@onready var select_button: Button = $Buttons/SelectButton

## Identifiant du joueur affiche ("" pour un nouveau joueur).
var _id := ""
## Image choisie, importee a l'enregistrement.
var _pending_photo := ""
## Photo prise a la webcam, enregistree a Save / Select (exclut _pending_photo).
var _pending_image: Image
## Photo affichee hors apercu (enregistree, choisie ou prise).
var _still: Texture2D
var _file_dialog: FileDialog
## Le cadre montre l'apercu de la webcam (la camera tourne si le panneau est
## affiche, voir _sync_camera).
var _live := false
## Le panneau est inscrit aupres de Webcam.
var _camera_held := false
## Compte a rebours en cours : secondes restantes (0 : en attente d'image).
var _counting := false
var _count := 0
var _wait_started_msec := 0
## Change a chaque arret / depart du compte a rebours : les minuteries d'un
## compte a rebours abandonne ne font plus rien.
var _countdown_serial := 0

## Vignette de la photo du joueur `id` (ou silhouette s'il n'en a pas).
static func photo_thumbnail(id: String, size: int) -> TextureRect:
	var rect := TextureRect.new()
	var photo := PlayerDatabase.get_photo(id)
	rect.texture = photo if photo else PHOTO_PLACEHOLDER
	rect.custom_minimum_size = Vector2(size, size)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect

func _ready() -> void:
	edit_name_button.add_child(_centered_icon(PENCIL, 56))
	name_edit.text_changed.connect(func(_text: String): _update_buttons())
	name_edit.text_submitted.connect(func(_text: String): _finish_name_edit())
	edit_name_button.pressed.connect(func():
		if name_edit.visible:
			_finish_name_edit()
		else:
			_start_name_edit())
	file_button.pressed.connect(_choose_photo)
	camera_button.pressed.connect(_start_countdown)
	back_button.pressed.connect(func():
		_set_live(false)
		back_pressed.emit())
	save_button.pressed.connect(func(): _save_and(saved.emit))
	select_button.pressed.connect(func(): _save_and(func(): selected.emit(name_edit.text.strip_edges())))
	for button in [edit_name_button, camera_button, file_button, back_button, save_button, select_button]:
		PressScale.attach(button)
	for button: Button in [camera_button, file_button]:
		_narrow_side_margins(button)
	Webcam.settings_changed.connect(_on_webcam_changed)
	Webcam.status_changed.connect(_on_webcam_changed)
	visibility_changed.connect(_sync_camera)
	_refresh_photo_buttons()

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_ENTER_TREE:
			# L'ecran de selection sort de l'arbre pendant une partie : apercu
			# repris au retour.
			if is_node_ready():
				_sync_camera()
		NOTIFICATION_EXIT_TREE:
			_release_camera()

func open(id: String) -> void:
	var player := PlayerDatabase.get_player(id)
	_id = id
	_clear_pending()
	name_edit.text = player.get("name", "")
	var photo := PlayerDatabase.get_photo(id)
	_still = photo if photo else PHOTO_PLACEHOLDER
	_set_live(false)
	stats_label.text = _stats_text(player.get("stats", {}))
	_show_name_label()
	_update_buttons()

func open_new(suggested_name: String) -> void:
	_id = ""
	_clear_pending()
	name_edit.text = suggested_name
	_still = PHOTO_PLACEHOLDER
	_set_live(_camera_available())
	stats_label.text = _stats_text({})
	_update_buttons()
	_start_name_edit()

## Copie les styles du bouton avec une marge laterale reduite.
func _narrow_side_margins(button: Button) -> void:
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]:
		var style := button.get_theme_stylebox(state).duplicate() as StyleBox
		style.content_margin_left = PHOTO_BUTTON_SIDE_MARGIN
		style.content_margin_right = PHOTO_BUTTON_SIDE_MARGIN
		button.add_theme_stylebox_override(state, style)

## Icone du kit centree dans un bouton (la texture deborde de UiKit.PAD).
func _centered_icon(texture: Texture2D, visual_size: int) -> Control:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(UiKit.image(texture, visual_size))
	return center

func _start_name_edit() -> void:
	name_label.visible = false
	name_edit.visible = true
	name_edit.grab_focus()
	name_edit.select_all()
	name_edit_started.emit()

func _finish_name_edit() -> void:
	if not name_edit.visible:
		return
	if not _name_error(name_edit.text.strip_edges()).is_empty():
		return
	_show_name_label()
	name_edit_finished.emit()

func _show_name_label() -> void:
	name_label.text = name_edit.text.strip_edges()
	name_edit.visible = false
	name_label.visible = true

func _stats_text(stats: Dictionary) -> String:
	if stats.is_empty():
		return "No statistics yet."
	var lines: PackedStringArray = []
	for key in stats:
		lines.append("%s: %s" % [str(key).capitalize(), str(stats[key])])
	return "\n".join(lines)

func _name_error(player_name: String) -> String:
	if player_name.is_empty():
		return "Enter a name."
	if PlayerDatabase.has_name(player_name, _id):
		return "This name is already registered."
	return ""

func _update_buttons() -> void:
	var error := _name_error(name_edit.text.strip_edges())
	hint_label.text = error
	save_button.disabled = not error.is_empty()
	select_button.disabled = not error.is_empty()

func _save_and(then: Callable) -> void:
	var player_name := name_edit.text.strip_edges()
	if not _name_error(player_name).is_empty():
		return
	_finish_name_edit()
	_set_live(false)
	if _id.is_empty():
		_id = PlayerDatabase.add_player(player_name)
	else:
		PlayerDatabase.rename_player(_id, player_name)
	if _pending_image:
		PlayerDatabase.set_photo_image(_id, _pending_image)
	elif not _pending_photo.is_empty():
		PlayerDatabase.set_photo(_id, _pending_photo)
	_clear_pending()
	then.call()

func _clear_pending() -> void:
	_pending_photo = ""
	_pending_image = null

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
		hint_label.text = "This image cannot be read."
		return
	_clear_pending()
	_pending_photo = path
	_still = ImageTexture.create_from_image(image)
	_set_live(false)

# --- Webcam -------------------------------------------------------------------

func _camera_available() -> bool:
	return Webcam.is_supported() and Webcam.enabled

## Bouton Camera seulement avec la webcam ; File prend alors la moitie.
func _refresh_photo_buttons() -> void:
	camera_button.visible = _camera_available()
	camera_button.disabled = _counting
	camera_button.text = "Retake" if _pending_image else "Camera"
	file_button.text = "File" if camera_button.visible else "Photo"
	file_button.add_theme_font_size_override("font_size",
			FILE_FONT_PAIRED if camera_button.visible else FILE_FONT_ALONE)

## Passe le cadre en apercu de la webcam (on) ou en photo fixe (off).
func _set_live(on: bool) -> void:
	_live = on and _camera_available()
	_sync_camera()

## Tient la camera tant que l'apercu est voulu et le panneau affiche ; met a
## jour le cadre.
func _sync_camera() -> void:
	var want := _live and is_inside_tree() and is_visible_in_tree() and _camera_available()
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
	if not _camera_available():
		_live = false
	_sync_camera()

func _refresh_frame() -> void:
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
	_refresh_photo_buttons()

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
	if not _camera_available():
		return
	_set_live(true)
	_countdown_serial += 1
	_counting = true
	_count = 0
	_wait_started_msec = Time.get_ticks_msec()
	_refresh_photo_buttons()
	_countdown_step(_countdown_serial)

func _stop_countdown() -> void:
	_countdown_serial += 1
	_counting = false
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
