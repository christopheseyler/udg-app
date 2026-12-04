class_name WebcamFakeBackend
extends WebcamBackend

## Fausse camera (UDG_WEBCAM_FAKE=1) : genere des images 1280x720 a 30 i/s,
## a l'envers comme la vraie camera montee tete en bas (le "sol" vert est en
## haut de l'image brute, la lampe jaune en bas a droite), encodees en JPEG
## dans le tampon commun. Sert a travailler l'apercu, la photo et le replay
## sur PC. Une barre blanche traverse l'image en 4 s et une jauge rouge
## compte les secondes (sur 10 s), pour juger du timing du replay.

const WIDTH := 1280
const HEIGHT := 720
const FPS := 30
const JPEG_QUALITY := 0.8

var _timer: Timer
var _frame := 0
var _image: Image
var _texture := ImageTexture.new()
var _preview := false
var _encode_task := -1
var _started := false

func start_capture() -> void:
	Webcam.report_status(session, Webcam.Status.SEARCHING)
	Webcam.report_device(session, "Fake camera", "%dx%d MJPEG (fake), %d fps" % [WIDTH, HEIGHT, FPS])
	_timer = Timer.new()
	_timer.wait_time = 1.0 / FPS
	_timer.timeout.connect(_on_tick)
	add_child(_timer)
	_timer.start()

func stop_capture() -> void:
	if _timer:
		_timer.stop()
	_finish_encode()

func set_preview(on: bool) -> void:
	_preview = on

func get_preview_texture() -> Texture2D:
	return _texture

func latest_image() -> Image:
	return _image

func _process(_delta: float) -> void:
	if _encode_task >= 0 and WorkerThreadPool.is_task_completed(_encode_task):
		_finish_encode()

func _on_tick() -> void:
	Webcam.note_camera_frame(session)
	_frame += 1
	_image = _draw_frame(_frame)
	if _preview:
		var start := Time.get_ticks_usec()
		if _texture.get_size() != Vector2(WIDTH, HEIGHT):
			_texture.set_image(_image)
		else:
			_texture.update(_image)
		Webcam.note_main_time(session, Time.get_ticks_usec() - start)
		Webcam.report_preview(session)
	if not _started:
		_started = true
		Webcam.report_status(session, Webcam.Status.STREAMING)
	if _encode_task >= 0:
		Webcam.note_dropped(session)
		return
	_encode_task = WorkerThreadPool.add_task(_encode.bind(_image, Time.get_ticks_msec(), session))

func _finish_encode() -> void:
	if _encode_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_encode_task)
		_encode_task = -1

## Tourne dans le WorkerThreadPool.
func _encode(image: Image, t_msec: int, capture: int) -> void:
	var start := Time.get_ticks_usec()
	var jpg := image.save_jpg_to_buffer(JPEG_QUALITY)
	Webcam.note_worker_time(capture, Time.get_ticks_usec() - start)
	Webcam.push_frame(capture, jpg, t_msec)

## Image brute n (a l'envers : haut et bas, gauche et droite echanges).
func _draw_frame(n: int) -> Image:
	var image := Image.create_empty(WIDTH, HEIGHT, false, Image.FORMAT_RGB8)
	image.fill(Color(0.12, 0.16, 0.3))
	# Bandes de "mur".
	for i in 6:
		var shade := 0.18 + 0.05 * i
		image.fill_rect(Rect2i(0, 120 + i * 80, WIDTH, 80), Color(shade, shade * 0.9, shade * 1.4))
	# Sol vert en haut de l'image brute (en bas une fois retournee).
	image.fill_rect(Rect2i(0, 0, WIDTH, 120), Color(0.15, 0.55, 0.2))
	# Lampe en bas a droite (en haut a gauche une fois retournee).
	image.fill_rect(Rect2i(WIDTH - 200, HEIGHT - 120, 120, 60), Color(1.0, 0.85, 0.2))
	# Barre blanche qui traverse l'image en 4 s (de droite a gauche dans
	# l'image brute : de gauche a droite une fois retournee).
	var x := WIDTH - 40 - int(float(n % (4 * FPS)) / (4 * FPS) * (WIDTH - 40))
	image.fill_rect(Rect2i(x, 120, 40, HEIGHT - 120), Color(0.95, 0.95, 0.95))
	# Jauge des secondes sur 10 s, dans le sol.
	var seconds := int(n / float(FPS)) % 10
	for s in seconds + 1:
		image.fill_rect(Rect2i(WIDTH - 60 - s * 60, 30, 50, 60), Color(0.9, 0.15, 0.15))
	return image
