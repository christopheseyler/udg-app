extends Node

## Webcam des joueurs (autoload Webcam, issue #10) : la webcam USB filme les
## joueurs pour la photo de leur fiche et le replay du lancer gagnant.
##
## La camera est lue par v4l2-ctl (WebcamV4l2Backend, v4l-utils dans
## l'image) : ses images MJPEG arrivent par un tube et sont gardees telles
## quelles, decodees seulement pour l'apercu et la photo. Retenu apres
## mesure sur la carte contre le CameraServer de Godot, qui ne donne pas
## l'image cote CPU : relecture GPU (~8 ms par image sur le thread
## principal) et nouvel encodage JPEG, pour 15 images/s enregistrees au lieu
## de 30. Avec la variable d'environnement UDG_WEBCAM_FAKE=1, une fausse
## camera (WebcamFakeBackend) genere des images, pour travailler sur PC ;
## sans elle, hors de la carte (pas de v4l2-ctl), is_supported() est faux et
## les ecrans cachent la camera.
##
## Les utilisateurs (page Camera des reglages, profil d'un joueur, ecran de
## jeu) appellent start(self) / stop(self) : la camera tourne tant qu'il en
## reste un et que le reglage "enabled" est actif, et ne fournit d'apercu que
## si l'un d'eux en a demande un.
##
## Les images recues sont gardees RING_SECONDS secondes dans un tampon
## circulaire (JPEG tels quels, horodates), ou le replay du lancer gagnant
## puise (get_clip). La camera est montee a
## l'envers : les images sont gardees comme elle les envoie, et retournees a
## l'affichage (TextureRect.flip_h / flip_v = UPSIDE_DOWN) et a la prise de
## photo (take_photo).
##
## Reglages dans user://settings.cfg, section "camera".

signal settings_changed
signal status_changed
## Emis a chaque nouvelle image d'apercu.
signal preview_updated
## Emis une fois par seconde pendant la capture, avec les mesures a jour
## (voir stats).
signal stats_updated

enum Status { DISABLED, UNSUPPORTED, IDLE, SEARCHING, NO_CAMERA, STREAMING, ERROR }

const SETTINGS_PATH := "user://settings.cfg"
const SECTION := "camera"

## La camera est montee a l'envers : rotation de 180 degres a l'affichage et
## sur les photos.
const UPSIDE_DOWN := true
## Format vise : MJPEG 1280x720 a 30 images/s.
const TARGET_WIDTH := 1280
const TARGET_HEIGHT := 720
const TARGET_FPS := 30
## Cadence maximale de l'apercu (decodage JPEG).
const PREVIEW_MAX_FPS := 15.0
## Duree gardee dans le tampon, et plafond memoire.
const RING_SECONDS := 20.0
const RING_MAX_BYTES := 150 * 1024 * 1024
## Ticks d'horloge par seconde de /proc/<pid>/stat (CLK_TCK).
const CLOCK_TICKS := 100.0

var enabled := false
var status := Status.DISABLED
## Nom de la camera et format en cours (affiches par la page Camera).
var device_name := ""
var format_text := ""
## Message d'erreur (status ERROR).
var error_text := ""
## Instant (Time.get_ticks_msec) de la premiere image de la capture en cours.
var streaming_since_msec := 0
## Instant du dernier jet compte par le jeu (mark_hit).
var last_hit_msec := 0
## Mesures de la derniere seconde : camera_fps, recorded_fps, main_ms,
## worker_ms, dropped, ring_mb, engine_fps, cpu, helper_cpu (-1 si inconnu).
var stats: Dictionary = {}

var _fake := OS.get_environment("UDG_WEBCAM_FAKE") == "1"
## instance_id de l'utilisateur -> apercu demande.
var _users: Dictionary = {}
var _backend: WebcamBackend
## Numero de capture : tout ce qui arrive d'une capture arretee (thread,
## tache) porte un ancien numero et est ignore.
var _session := 0

var _mutex := Mutex.new()
## Tampon circulaire : {"t": msec, "jpg": PackedByteArray}, du plus ancien au
## plus recent. Protege par _mutex (rempli depuis des threads).
var _ring: Array[Dictionary] = []
var _ring_bytes := 0
## Compteurs de la seconde en cours (proteges par _mutex).
var _camera_frames := 0
var _recorded_frames := 0
var _main_usec := 0
var _main_count := 0
var _worker_usec := 0
var _worker_count := 0
var _dropped := 0

var _stats_timer: Timer
var _stats_last_msec := 0
var _cpu_last_ticks := -1
var _helper_last_ticks := -1
var _helper_last_pid := -1

func _ready() -> void:
	_load_settings()
	_stats_timer = Timer.new()
	_stats_timer.wait_time = 1.0
	_stats_timer.timeout.connect(_update_stats)
	add_child(_stats_timer)
	_update()

func _exit_tree() -> void:
	_stop_backend()

# --- Reglages -------------------------------------------------------------

## Vrai si une camera peut etre lue sur ce systeme (v4l2-ctl present, ou
## fausse camera).
func is_supported() -> bool:
	return _fake or WebcamV4l2Backend.is_available()

## Vrai si la fausse camera remplace la vraie (UDG_WEBCAM_FAKE=1).
func is_fake() -> bool:
	return _fake

func set_enabled(on: bool) -> void:
	if on == enabled:
		return
	enabled = on
	_save_settings()
	settings_changed.emit()
	_update()

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	enabled = bool(cfg.get_value(SECTION, "enabled", false))

func _save_settings() -> void:
	var cfg := ConfigFile.new()
	# Garde les autres sections du fichier.
	cfg.load(SETTINGS_PATH)
	cfg.set_value(SECTION, "enabled", enabled)
	# Reglage de l'essai des deux lectures, abandonne.
	if cfg.has_section_key(SECTION, "backend"):
		cfg.erase_section_key(SECTION, "backend")
	if cfg.save(SETTINGS_PATH) != OK:
		push_warning("Webcam : ecriture de %s impossible" % SETTINGS_PATH)

# --- Utilisateurs -----------------------------------------------------------

## user a besoin de la camera (preview : il affiche l'apercu). Peut etre
## appele plusieurs fois (change seulement preview).
func start(user: Object, preview := false) -> void:
	_users[user.get_instance_id()] = preview
	_update()

func stop(user: Object) -> void:
	if _users.erase(user.get_instance_id()):
		_update()

## Demarre, arrete ou ajuste la capture selon le reglage et les utilisateurs.
func _update() -> void:
	for id in _users.keys():
		if not is_instance_id_valid(id):
			_users.erase(id)
	var preview := false
	for id in _users:
		preview = preview or _users[id]
	if not is_supported():
		_stop_backend()
		_set_status(Status.UNSUPPORTED)
	elif not enabled:
		_stop_backend()
		_set_status(Status.DISABLED)
	elif _users.is_empty():
		_stop_backend()
		_set_status(Status.IDLE)
	else:
		if _backend == null:
			_start_backend()
		if _backend:
			_backend.set_preview(preview)

func _start_backend() -> void:
	if _fake:
		_backend = WebcamFakeBackend.new()
	else:
		_backend = WebcamV4l2Backend.new()
	_new_session()
	_backend.session = _session
	device_name = ""
	format_text = ""
	error_text = ""
	streaming_since_msec = 0
	_reset_stats()
	add_child(_backend)
	_stats_timer.start()
	_backend.start_capture()

func _stop_backend() -> void:
	if _backend == null:
		return
	var old := _backend
	_backend = null
	_new_session()
	old.stop_capture()
	remove_child(old)
	old.queue_free()
	_stats_timer.stop()
	_clear_ring()
	stats = {}
	streaming_since_msec = 0

func _new_session() -> void:
	_mutex.lock()
	_session += 1
	_mutex.unlock()

# --- Appels des backends ----------------------------------------------------

## Vrai si session est la capture en cours.
func is_current(session: int) -> bool:
	_mutex.lock()
	var current := session == _session
	_mutex.unlock()
	return current

## Change l'etat affiche (thread principal).
func report_status(session: int, new_status: Status, message := "") -> void:
	if not is_current(session) or (new_status == status and message == error_text):
		return
	if new_status == Status.STREAMING and status != Status.STREAMING:
		streaming_since_msec = Time.get_ticks_msec()
	elif new_status != Status.STREAMING:
		streaming_since_msec = 0
	error_text = message
	_set_status(new_status, true)

## Nom et format de la camera ouverte (thread principal).
func report_device(session: int, label: String, format: String) -> void:
	if not is_current(session):
		return
	device_name = label
	format_text = format
	status_changed.emit()

func report_preview(session: int) -> void:
	if is_current(session):
		preview_updated.emit()

## Ajoute une image JPEG au tampon. Appelable depuis n'importe quel thread.
func push_frame(session: int, jpg: PackedByteArray, t_msec := -1) -> void:
	if t_msec < 0:
		t_msec = Time.get_ticks_msec()
	_mutex.lock()
	if session == _session:
		_ring.append({"t": t_msec, "jpg": jpg})
		_ring_bytes += jpg.size()
		var oldest := t_msec - int(RING_SECONDS * 1000.0)
		while not _ring.is_empty() and (_ring[0].t < oldest or _ring_bytes > RING_MAX_BYTES):
			_ring_bytes -= _ring[0].jpg.size()
			_ring.pop_front()
		_recorded_frames += 1
	_mutex.unlock()

## Mesures (appelables depuis n'importe quel thread).
func note_camera_frame(session: int) -> void:
	_mutex.lock()
	if session == _session:
		_camera_frames += 1
	_mutex.unlock()

func note_main_time(session: int, usec: int) -> void:
	_mutex.lock()
	if session == _session:
		_main_usec += usec
		_main_count += 1
	_mutex.unlock()

func note_worker_time(session: int, usec: int) -> void:
	_mutex.lock()
	if session == _session:
		_worker_usec += usec
		_worker_count += 1
	_mutex.unlock()

func note_dropped(session: int) -> void:
	_mutex.lock()
	if session == _session:
		_dropped += 1
	_mutex.unlock()

# --- Pour les ecrans ------------------------------------------------------

## Texture d'apercu du backend en cours (null sans capture). A relire sur
## status_changed : elle change avec le backend.
func get_preview_texture() -> Texture2D:
	return _backend.get_preview_texture() if _backend else null

## Derniere image de la camera, a l'endroit (copie), ou null.
func take_photo() -> Image:
	var image: Image = _backend.latest_image() if _backend else null
	if image == null:
		var frames := get_clip(newest_frame_msec(), newest_frame_msec())
		if not frames.is_empty():
			image = Image.new()
			if image.load_jpg_from_buffer(frames[-1].jpg) != OK:
				image = null
	if image == null or image.is_empty():
		return null
	image = image.duplicate()
	if UPSIDE_DOWN:
		image.rotate_180()
	return image

## Le jeu vient de compter un jet : debut de la fenetre du replay.
func mark_hit() -> void:
	last_hit_msec = Time.get_ticks_msec()

## Instant de l'image la plus recente du tampon (0 s'il est vide).
func newest_frame_msec() -> int:
	_mutex.lock()
	var t: int = _ring[-1].t if not _ring.is_empty() else 0
	_mutex.unlock()
	return t

## Images du tampon prises entre from_msec et to_msec (inclus), dans
## l'ordre : {"t": msec, "jpg": PackedByteArray}. A ne pas modifier.
func get_clip(from_msec: int, to_msec: int) -> Array[Dictionary]:
	var frames: Array[Dictionary] = []
	_mutex.lock()
	for frame in _ring:
		if frame.t >= from_msec and frame.t <= to_msec:
			frames.append(frame)
	_mutex.unlock()
	return frames

# --- Interne ----------------------------------------------------------------

func _set_status(new_status: Status, force := false) -> void:
	if new_status == status and not force:
		return
	status = new_status
	status_changed.emit()

func _clear_ring() -> void:
	_mutex.lock()
	_ring.clear()
	_ring_bytes = 0
	_mutex.unlock()

func _reset_stats() -> void:
	_mutex.lock()
	_camera_frames = 0
	_recorded_frames = 0
	_main_usec = 0
	_main_count = 0
	_worker_usec = 0
	_worker_count = 0
	_dropped = 0
	_mutex.unlock()
	_stats_last_msec = Time.get_ticks_msec()
	_cpu_last_ticks = -1
	_helper_last_ticks = -1
	_helper_last_pid = -1

## Une fois par seconde pendant la capture : calcule stats (affichees par la
## page Camera des reglages).
func _update_stats() -> void:
	var now := Time.get_ticks_msec()
	var elapsed := maxf((now - _stats_last_msec) / 1000.0, 0.001)
	_stats_last_msec = now
	_mutex.lock()
	stats = {
		"camera_fps": _camera_frames / elapsed,
		"recorded_fps": _recorded_frames / elapsed,
		"main_ms": (_main_usec / 1000.0 / _main_count) if _main_count > 0 else 0.0,
		"worker_ms": (_worker_usec / 1000.0 / _worker_count) if _worker_count > 0 else 0.0,
		"dropped": _dropped,
		"ring_mb": _ring_bytes / 1048576.0,
		"ring_s": ((_ring[-1].t - _ring[0].t) / 1000.0) if _ring.size() > 1 else 0.0,
	}
	_camera_frames = 0
	_recorded_frames = 0
	_main_usec = 0
	_main_count = 0
	_worker_usec = 0
	_worker_count = 0
	_dropped = 0
	_mutex.unlock()
	stats.engine_fps = Engine.get_frames_per_second()
	stats.cpu = _cpu_percent("/proc/self/stat", elapsed, true)
	var helper_pid := _backend.get_helper_pid() if _backend else -1
	if helper_pid != _helper_last_pid:
		_helper_last_pid = helper_pid
		_helper_last_ticks = -1
	stats.helper_cpu = _cpu_percent("/proc/%d/stat" % helper_pid, elapsed, false) if helper_pid > 0 else -1.0
	stats_updated.emit()

## Mesures sur une ligne (page Camera).
func stats_text() -> String:
	if stats.is_empty():
		return ""
	var text := "camera %.1f fps, recorded %.1f fps, main %.2f ms, worker %.1f ms, dropped %d, ring %.0f MB / %.0f s, game %d fps" % [
		stats.camera_fps, stats.recorded_fps, stats.main_ms, stats.worker_ms, stats.dropped,
		stats.ring_mb, stats.ring_s, stats.engine_fps]
	if stats.get("cpu", -1.0) >= 0.0:
		text += ", CPU %.0f%%" % stats.cpu
	if stats.get("helper_cpu", -1.0) >= 0.0:
		text += " (+ v4l2-ctl %.0f%%)" % stats.helper_cpu
	return text

## Charge CPU (en % d'un coeur) depuis la derniere mesure, lue dans
## /proc/<pid>/stat (utime + stime) ; -1 si illisible (Windows, ...).
func _cpu_percent(path: String, elapsed: float, own: bool) -> float:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return -1.0
	var line := file.get_line()
	file.close()
	# Champs apres "(nom)" : etat = champ 3, utime = 14, stime = 15.
	var fields := line.substr(line.rfind(")") + 2).split(" ")
	if fields.size() < 13:
		return -1.0
	var ticks := int(fields[11]) + int(fields[12])
	var last := _cpu_last_ticks if own else _helper_last_ticks
	if own:
		_cpu_last_ticks = ticks
	else:
		_helper_last_ticks = ticks
	if last < 0:
		return -1.0
	return (ticks - last) / CLOCK_TICKS / elapsed * 100.0
