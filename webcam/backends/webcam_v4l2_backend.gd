class_name WebcamV4l2Backend
extends WebcamBackend

## Lecture de la webcam par v4l2-ctl (v4l-utils, dans l'image) : la camera
## envoie du MJPEG, v4l2-ctl l'ecrit sur sa sortie standard
## (--stream-to-hdr=- : chaque image precedee d'un en-tete de 8 octets,
## "rdhV" puis sa taille en u32 gros-boutiste), un thread le lit par un tube
## (OS.execute_with_pipe, comme la carte d'interface dans
## dart_board_input.gd) et pousse chaque JPEG tel quel dans le tampon commun.
## Rien n'est decode pendant une partie ; l'apercu decode la derniere image
## (au plus Webcam.PREVIEW_MAX_FPS par seconde) dans le WorkerThreadPool.
##
## Camera : le lien udev /dev/v4l/by-id/*-video-index0 (le noeud de capture
## d'une camera USB, a l'exclusion de son noeud de metadonnees et des noeuds
## CIF / ISP de la camera CSI), cherche toutes les POLL_INTERVAL_S secondes
## tant qu'il n'y en a pas ; a defaut de /dev/v4l/by-id, le premier noeud du
## groupe "(usb-...)" de `v4l2-ctl --list-devices`. Format : MJPEG
## Webcam.TARGET_WIDTH x TARGET_HEIGHT si la camera le propose, sinon le plus
## grand jusqu'a cette largeur, a TARGET_FPS images/s au plus.
##
## Fin du flux (camera debranchee, v4l2-ctl arrete) : la lecture du tube
## renvoie un bloc vide (get_error() n'est pas un critere : toute lecture
## partielle le met a ERR_FILE_CANT_READ). La capture est alors relancee au
## prochain passage du minuteur, comme quand plus aucune image n'arrive
## depuis WATCHDOG_MS.
##
## Processus restes d'une instance precedente du jeu (tuee ou plantee) : les
## processus fils de Godot heritent de ses tubes, si bien que v4l2-ctl peut
## survivre au jeu en gardant la camera. Avant chaque lancement, les
## processus qui tiennent la camera (sauf le jeu lui-meme) sont donc tues
## (_release_device), sur le noeud USB seulement.

const TOOL := "/usr/bin/v4l2-ctl"
const BY_ID_DIR := "/dev/v4l/by-id"
const BY_ID_SUFFIX := "-video-index0"
## Erreurs de v4l2-ctl (sa sortie d'erreur ne doit jamais remplir un tube).
const LOG_PATH := "/tmp/udg-webcam.log"
const POLL_INTERVAL_S := 2.0
## Plus d'image depuis ce delai : la capture est relancee.
const WATCHDOG_MS := 3000
## Premiere image attendue au plus tard apres ce delai.
const FIRST_FRAME_TIMEOUT_MS := 6000
const READ_CHUNK := 65536
const HEADER_SIZE := 8
const MAX_FRAME_BYTES := 8 * 1024 * 1024
## Attente max de la fin du thread de lecture apres l'arret de v4l2-ctl.
const JOIN_TIMEOUT_MS := 1000

## Threads de lecture qui ne se sont pas arretes a temps (voir _join_reader) :
## gardes ici plutot que detruits en cours d'execution.
static var _orphan_threads: Array[Thread] = []

var _preview := false
var _stopped := false
var _poll_timer: Timer
var _discover_thread: Thread
## Camera et format choisis : {"width", "height", "fps"}.
var _device := ""
var _format: Dictionary = {}
var _pid := -1
var _read_thread: Thread
## Lu par le thread de lecture.
var _stop_requested := false
var _spawn_msec := 0

## Partages avec le thread de lecture, proteges par _mutex.
var _mutex := Mutex.new()
var _latest_jpg := PackedByteArray()
var _latest_serial := 0
var _last_frame_msec := 0
var _got_frame := false

## Apercu.
var _texture := ImageTexture.new()
var _texture_size := Vector2i.ZERO
var _decoded_serial := 0
var _decode_task := -1
## Resultat de la tache de decodage en cours (lu une fois terminee).
var _decode_result: Image
var _last_decode_msec := 0
var _decode_warned := false

static func is_available() -> bool:
	return OS.get_name() == "Linux" and FileAccess.file_exists(TOOL)

func start_capture() -> void:
	Webcam.report_status(session, Webcam.Status.SEARCHING)
	_poll_timer = Timer.new()
	_poll_timer.wait_time = POLL_INTERVAL_S
	_poll_timer.timeout.connect(_poll)
	add_child(_poll_timer)
	_poll_timer.start()
	_poll()

func stop_capture() -> void:
	_stopped = true
	if _poll_timer:
		_poll_timer.stop()
	_kill_stream()
	if _discover_thread:
		_discover_thread.wait_to_finish()
		_discover_thread = null
	if _decode_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_decode_task)
		_decode_task = -1

func set_preview(on: bool) -> void:
	_preview = on

func get_preview_texture() -> Texture2D:
	return _texture

## Derniere image recue, decodee a la demande (la plus fraiche possible pour
## une photo).
func latest_image() -> Image:
	_mutex.lock()
	var jpg := _latest_jpg
	_mutex.unlock()
	if jpg.is_empty():
		return null
	var image := Image.new()
	return image if image.load_jpg_from_buffer(jpg) == OK else null

func get_helper_pid() -> int:
	return _pid

func _process(_delta: float) -> void:
	if _stopped:
		return
	var now := Time.get_ticks_msec()
	if _pid > 0:
		_mutex.lock()
		var got := _got_frame
		var last := _last_frame_msec
		_mutex.unlock()
		if (got and now - last > WATCHDOG_MS) or (not got and now - _spawn_msec > FIRST_FRAME_TIMEOUT_MS):
			push_warning("Webcam : plus d'image de %s, capture relancee" % _device)
			_kill_stream()
			Webcam.report_status(session, Webcam.Status.SEARCHING)
	_update_preview(now)

# --- Recherche de la camera -------------------------------------------------

func _poll() -> void:
	if _stopped or _pid > 0 or _discover_thread != null:
		return
	var device := _find_device()
	if device.is_empty() and DirAccess.dir_exists_absolute(BY_ID_DIR):
		Webcam.report_status(session, Webcam.Status.NO_CAMERA)
		return
	if not device.is_empty() and device == _device and not _format.is_empty():
		_spawn()
		return
	# Format a lire (ou camera a chercher sans /dev/v4l/by-id) : v4l2-ctl
	# prend quelques dizaines de ms, hors du thread principal.
	_discover_thread = Thread.new()
	_discover_thread.start(_discover.bind(device))

## Noeud /dev/videoN de la premiere camera USB, "" sans camera.
static func _find_device() -> String:
	var dir := DirAccess.open(BY_ID_DIR)
	if dir == null:
		return ""
	var names := dir.get_files()
	names.sort()
	for entry in names:
		if entry.ends_with(BY_ID_SUFFIX):
			var link := BY_ID_DIR.path_join(entry)
			var target := dir.read_link(link)
			return "/dev/" + target.get_file() if not target.is_empty() else link
	return ""

## Tourne dans _discover_thread : camera (si inconnue) et format.
func _discover(device: String) -> void:
	var dev := device if not device.is_empty() else _find_usb_device_in_list()
	var format: Dictionary = {}
	var label := ""
	if not dev.is_empty():
		var output := []
		OS.execute(TOOL, ["-d", dev, "--list-formats-ext"], output, true)
		format = choose_format(str(output[0]) if not output.is_empty() else "")
		label = _device_name(dev)
	call_deferred("_on_discovered", dev, format, label)

func _on_discovered(device: String, format: Dictionary, label: String) -> void:
	if _discover_thread:
		_discover_thread.wait_to_finish()
		_discover_thread = null
	if _stopped:
		return
	if device.is_empty():
		Webcam.report_status(session, Webcam.Status.NO_CAMERA)
		return
	if format.is_empty():
		Webcam.report_status(session, Webcam.Status.ERROR, "%s has no MJPEG format." % label)
		return
	_device = device
	_format = format
	Webcam.report_device(session, label, "%dx%d MJPEG, %d fps" % [format.width, format.height, format.fps])
	_spawn()

## Sans /dev/v4l/by-id : premier noeud du groupe "(usb-...)" de
## `v4l2-ctl --list-devices` (thread de recherche).
static func _find_usb_device_in_list() -> String:
	var output := []
	OS.execute(TOOL, ["--list-devices"], output, true)
	var in_usb := false
	for line in (str(output[0]) if not output.is_empty() else "").split("\n"):
		if line.is_empty():
			continue
		if not line.begins_with("\t") and not line.begins_with(" "):
			in_usb = line.contains("(usb-")
		elif in_usb and line.strip_edges().begins_with("/dev/video"):
			return line.strip_edges()
	return ""

## Nom de la camera (sysfs), ou le noeud a defaut.
static func _device_name(device: String) -> String:
	var path := "/sys/class/video4linux/%s/name" % device.get_file()
	var label := FileAccess.get_file_as_string(path).strip_edges() if FileAccess.file_exists(path) else ""
	return label if not label.is_empty() else device

## Choisit le format dans la sortie de `v4l2-ctl --list-formats-ext` :
## {"width", "height", "fps"}, ou {} sans MJPEG.
static func choose_format(text: String) -> Dictionary:
	var sizes: Dictionary = {}
	var in_mjpg := false
	var size := Vector2i.ZERO
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("["):
			in_mjpg = line.contains("'MJPG'")
			size = Vector2i.ZERO
		elif in_mjpg and line.begins_with("Size:"):
			# "Size: Discrete 1280x720"
			var dims := line.get_slice(" ", line.get_slice_count(" ") - 1).split("x")
			size = Vector2i(int(dims[0]), int(dims[1])) if dims.size() == 2 else Vector2i.ZERO
			if size != Vector2i.ZERO:
				sizes[size] = []
		elif in_mjpg and size != Vector2i.ZERO and line.begins_with("Interval:"):
			# "Interval: Discrete 0.033s (30.000 fps)"
			var open := line.find("(")
			if open >= 0:
				sizes[size].append(float(line.substr(open + 1).get_slice(" ", 0)))
	if sizes.is_empty():
		return {}
	var target := Vector2i(Webcam.TARGET_WIDTH, Webcam.TARGET_HEIGHT)
	var best := target if sizes.has(target) else Vector2i.ZERO
	if best == Vector2i.ZERO:
		for candidate: Vector2i in sizes:
			if candidate.x <= target.x and candidate.x * candidate.y > best.x * best.y:
				best = candidate
	if best == Vector2i.ZERO:
		for candidate: Vector2i in sizes:
			if best == Vector2i.ZERO or candidate.x * candidate.y < best.x * best.y:
				best = candidate
	var fps := 0
	var slowest := 0
	for rate: float in sizes[best]:
		if rate <= Webcam.TARGET_FPS + 0.5:
			fps = maxi(fps, roundi(rate))
		slowest = roundi(rate) if slowest == 0 else mini(slowest, roundi(rate))
	if fps == 0:
		fps = slowest if slowest > 0 else Webcam.TARGET_FPS
	return {"width": best.x, "height": best.y, "fps": fps}

# --- Flux ---------------------------------------------------------------------

## Lance v4l2-ctl et le thread qui lit sa sortie (thread principal
## seulement : un processus lance au meme moment depuis un autre thread
## pourrait heriter du tube).
func _spawn() -> void:
	_release_device(_device)
	var command := "exec %s -d %s --set-fmt-video=width=%d,height=%d,pixelformat=MJPG --set-parm=%d --stream-mmap=4 --stream-to-hdr=- 2>%s" % [
		TOOL, _device, _format.width, _format.height, _format.fps, LOG_PATH]
	var process := OS.execute_with_pipe("sh", ["-c", command])
	if process.is_empty():
		Webcam.report_status(session, Webcam.Status.ERROR, "v4l2-ctl cannot be started.")
		return
	if process.get("stderr") is FileAccess:
		process.stderr.close()
	_pid = process.pid
	_stop_requested = false
	_mutex.lock()
	_got_frame = false
	_last_frame_msec = 0
	_mutex.unlock()
	_spawn_msec = Time.get_ticks_msec()
	_read_thread = Thread.new()
	_read_thread.start(_read_loop.bind(process.stdio))

## Tue les processus qui tiennent la camera, sauf le jeu, et attend leur fin
## (au plus une seconde).
func _release_device(device: String) -> void:
	var me := OS.get_process_id()
	var script := ("for p in $(fuser %s 2>/dev/null); do [ \"$p\" = \"%d\" ] || kill -9 \"$p\" 2>/dev/null; done; "
		+ "i=0; while [ $i -lt 20 ]; do b=0; for p in $(fuser %s 2>/dev/null); do [ \"$p\" = \"%d\" ] || b=1; done; "
		+ "[ $b = 0 ] && break; sleep 0.05; i=$((i+1)); done") % [device, me, device, me]
	OS.execute("sh", ["-c", script])

## Arrete v4l2-ctl et le thread de lecture.
func _kill_stream() -> void:
	_stop_requested = true
	if _pid > 0:
		# Tue v4l2-ctl (et le recolte) : son tube se ferme, la lecture en
		# cours dans le thread se termine.
		OS.kill(_pid)
		_pid = -1
	_join_reader()
	_mutex.lock()
	_got_frame = false
	_last_frame_msec = 0
	_latest_jpg = PackedByteArray()
	_mutex.unlock()

func _join_reader() -> void:
	if _read_thread == null:
		return
	var deadline := Time.get_ticks_msec() + JOIN_TIMEOUT_MS
	while _read_thread.is_alive() and Time.get_ticks_msec() < deadline:
		OS.delay_msec(5)
	if _read_thread.is_alive():
		# Un autre processus garde le tube ouvert : ne pas bloquer le jeu.
		push_warning("Webcam : le thread de lecture ne s'arrete pas")
		_orphan_threads.append(_read_thread)
	else:
		_read_thread.wait_to_finish()
	_read_thread = null

## Tourne dans _read_thread : decoupe la sortie de v4l2-ctl en images.
func _read_loop(file: FileAccess) -> void:
	var buffer := PackedByteArray()
	while not _stop_requested:
		var chunk := file.get_buffer(READ_CHUNK)
		if chunk.is_empty():
			break
		buffer.append_array(chunk)
		var pos := 0
		while buffer.size() - pos >= HEADER_SIZE:
			if not _is_header(buffer, pos):
				var next := _find_header(buffer, pos + 1)
				if next < 0:
					# Garde de quoi reconnaitre un en-tete coupe en deux.
					pos = maxi(pos, buffer.size() - 3)
					break
				pos = next
				continue
			var size := (buffer[pos + 4] << 24) | (buffer[pos + 5] << 16) | (buffer[pos + 6] << 8) | buffer[pos + 7]
			if size <= 0 or size > MAX_FRAME_BYTES:
				pos += 1
				continue
			if buffer.size() - pos < HEADER_SIZE + size:
				break
			_on_frame(buffer.slice(pos + HEADER_SIZE, pos + HEADER_SIZE + size))
			pos += HEADER_SIZE + size
		if pos > 0:
			buffer = buffer.slice(pos)
	file.close()
	if not _stop_requested:
		call_deferred("_on_stream_lost")

static func _is_header(buffer: PackedByteArray, pos: int) -> bool:
	return buffer[pos] == 0x72 and buffer[pos + 1] == 0x64 and buffer[pos + 2] == 0x68 and buffer[pos + 3] == 0x56

## Position du prochain en-tete complet a partir de from, -1 sinon.
static func _find_header(buffer: PackedByteArray, from: int) -> int:
	var i := buffer.find(0x72, from)
	while i >= 0 and i + 3 < buffer.size():
		if _is_header(buffer, i):
			return i
		i = buffer.find(0x72, i + 1)
	return -1

## Thread de lecture : une image complete.
func _on_frame(jpg: PackedByteArray) -> void:
	if jpg.size() < 4 or jpg[0] != 0xFF or jpg[1] != 0xD8:
		Webcam.note_dropped(session)
		return
	var now := Time.get_ticks_msec()
	Webcam.note_camera_frame(session)
	Webcam.push_frame(session, jpg, now)
	_mutex.lock()
	_latest_jpg = jpg
	_latest_serial += 1
	_last_frame_msec = now
	var first := not _got_frame
	_got_frame = true
	_mutex.unlock()
	if first:
		call_deferred("_on_first_frame")

func _on_first_frame() -> void:
	if not _stopped and _pid > 0:
		Webcam.report_status(session, Webcam.Status.STREAMING)

## v4l2-ctl s'est arrete de lui-meme (camera debranchee, erreur) : relance
## au prochain passage du minuteur.
func _on_stream_lost() -> void:
	if _stopped or _pid < 0:
		return
	_kill_stream()
	var error := _read_log()
	if error.is_empty() or _find_device().is_empty():
		Webcam.report_status(session, Webcam.Status.NO_CAMERA)
	else:
		Webcam.report_status(session, Webcam.Status.ERROR, error)

## Premiere ligne non vide du journal d'erreurs de v4l2-ctl.
static func _read_log() -> String:
	if not FileAccess.file_exists(LOG_PATH):
		return ""
	for line in FileAccess.get_file_as_string(LOG_PATH).split("\n"):
		if not line.strip_edges().is_empty():
			return line.strip_edges()
	return ""

# --- Apercu -------------------------------------------------------------------

func _update_preview(now: int) -> void:
	if _decode_task >= 0:
		if not WorkerThreadPool.is_task_completed(_decode_task):
			return
		WorkerThreadPool.wait_for_task_completion(_decode_task)
		_decode_task = -1
		var image := _decode_result
		_decode_result = null
		if image != null and _preview:
			var start := Time.get_ticks_usec()
			if image.get_size() != _texture_size:
				_texture.set_image(image)
				_texture_size = image.get_size()
			else:
				_texture.update(image)
			Webcam.note_main_time(session, Time.get_ticks_usec() - start)
			Webcam.report_preview(session)
	if not _preview or now - _last_decode_msec < 1000.0 / Webcam.PREVIEW_MAX_FPS:
		return
	_mutex.lock()
	var serial := _latest_serial
	var jpg := _latest_jpg
	_mutex.unlock()
	if serial == _decoded_serial or jpg.is_empty():
		return
	_decoded_serial = serial
	_last_decode_msec = now
	_decode_task = WorkerThreadPool.add_task(_decode.bind(jpg))

## Tourne dans le WorkerThreadPool.
func _decode(jpg: PackedByteArray) -> void:
	var start := Time.get_ticks_usec()
	var image := Image.new()
	if image.load_jpg_from_buffer(jpg) == OK:
		_decode_result = image
	else:
		_decode_result = null
		if not _decode_warned:
			_decode_warned = true
			push_warning("Webcam : image JPEG illisible")
	Webcam.note_worker_time(session, Time.get_ticks_usec() - start)
