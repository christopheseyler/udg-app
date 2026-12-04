class_name WebcamClipPlayer
extends TextureRect

## Rejoue en boucle un extrait de la webcam derriere l'ecran du gagnant
## (issue #10) : images JPEG horodatees de Webcam.get_clip(), affichees a leur
## rythme d'enregistrement sur tout l'ecran, assombries pour garder le nom et
## la coupe lisibles. La derniere image reste affichee HOLD_LAST_S avant de
## reprendre au debut.
##
## Les images sont decodees une a une dans le WorkerThreadPool, une image en
## avance : si le decodage prend du retard, des images sont sautees plutot que
## de ralentir l'extrait. L'image de la camera est retournee a l'affichage
## (Webcam.UPSIDE_DOWN).

## Luminosite de l'extrait (1 : image d'origine).
const BRIGHTNESS := 0.5
const FADE_IN_S := 0.6
const HOLD_LAST_S := 1.0

## Images de l'extrait : {t: msec, jpg: PackedByteArray}, dans l'ordre.
var _frames: Array[Dictionary] = []
## Position dans l'extrait (secondes depuis la premiere image).
var _clock := 0.0
var _duration := 0.0
## Image affichee (-1 : aucune depuis le debut du tour en cours).
var _index := -1
## Tour de boucle : un decodage lance pendant un tour precedent est ignore.
var _loop := 0
## Decodage en cours (-1 : aucun) et son resultat, lu une fois termine.
var _task := -1
var _task_index := -1
var _task_loop := 0
var _task_image: Image
## Image decodee qui attend son heure.
var _next_image: Image
var _next_index := -1
## Duree moyenne d'un decodage, pour le lancer assez tot.
var _decode_s := 0.02
var _task_started_usec := 0
var _texture: ImageTexture
var _fade: Tween

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	flip_h = Webcam.UPSIDE_DOWN
	flip_v = Webcam.UPSIDE_DOWN
	visible = false
	set_process(false)

func _exit_tree() -> void:
	stop()

func is_playing() -> bool:
	return not _frames.is_empty()

## Joue `frames` (Webcam.get_clip) en boucle ; rien avec moins de 2 images.
func play(frames: Array[Dictionary]) -> void:
	stop()
	if frames.size() < 2:
		return
	_frames = frames
	_duration = (frames[-1].t - frames[0].t) / 1000.0
	_clock = 0.0
	_index = -1
	_loop += 1
	texture = null
	modulate = Color(BRIGHTNESS, BRIGHTNESS, BRIGHTNESS, 0.0)
	visible = true
	set_process(true)
	_request(0)

func stop() -> void:
	set_process(false)
	if _fade:
		_fade.kill()
		_fade = null
	_finish_task()
	_task_image = null
	_next_image = null
	_frames = []
	texture = null
	visible = false

func _process(delta: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		_collect_task()
	# L'horloge part a l'affichage de la premiere image.
	if _index >= 0:
		_clock += delta
		if _clock > _duration + HOLD_LAST_S:
			_restart_loop()
	if _next_image and _frame_time(_next_index) <= _clock:
		_show(_next_image, _next_index)
		_next_image = null
	if _task < 0 and _next_image == null:
		var target := _frame_at(_clock + _decode_s)
		if target <= _index:
			target = _index + 1
		if target < _frames.size():
			_request(target)

## Secondes entre la premiere image et l'image `index`.
func _frame_time(index: int) -> float:
	return (_frames[index].t - _frames[0].t) / 1000.0

## Derniere image dont l'heure est passee a `clock`.
func _frame_at(clock: float) -> int:
	var index := maxi(_index, 0)
	while index + 1 < _frames.size() and _frame_time(index + 1) <= clock:
		index += 1
	return index

func _restart_loop() -> void:
	_clock = 0.0
	_index = -1
	_loop += 1
	_next_image = null
	# La derniere image reste affichee jusqu'au decodage de la premiere.
	if _task < 0:
		_request(0)

func _request(index: int) -> void:
	_task_index = index
	_task_loop = _loop
	_task_image = null
	_task_started_usec = Time.get_ticks_usec()
	var jpg: PackedByteArray = _frames[index].jpg
	_task = WorkerThreadPool.add_task(_decode.bind(jpg), false, "Webcam clip decode")

func _decode(jpg: PackedByteArray) -> void:
	var image := Image.new()
	if image.load_jpg_from_buffer(jpg) == OK:
		_task_image = image

func _finish_task() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

func _collect_task() -> void:
	_finish_task()
	var elapsed := (Time.get_ticks_usec() - _task_started_usec) / 1000000.0
	_decode_s = lerpf(_decode_s, elapsed, 0.2)
	var image := _task_image
	_task_image = null
	if _task_loop != _loop:
		# Decodage lance avant un retour au debut.
		if _index < 0:
			_request(0)
		return
	if image == null:
		# Image illisible : sautee.
		if _index < 0:
			_index = _task_index
		return
	if _index < 0:
		# Premiere image du tour : affichee tout de suite.
		_show(image, _task_index)
	else:
		_next_image = image
		_next_index = _task_index

func _show(image: Image, index: int) -> void:
	_index = index
	if _texture == null or _texture.get_size() != Vector2(image.get_size()) \
			or _texture.get_format() != image.get_format():
		_texture = ImageTexture.create_from_image(image)
	else:
		_texture.update(image)
	if texture != _texture:
		texture = _texture
	if _fade == null and modulate.a < 1.0:
		_fade = create_tween()
		_fade.tween_property(self, "modulate:a", 1.0, FADE_IN_S)
