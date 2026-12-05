class_name PlayerTurnBanner
extends Control

## Bandeau 3D de debut de tour, joue en meme temps que l'annonce vocale du
## joueur (voir GameScreen.announce_player) : "Player #n" en lettres
## HemiHead sans plaque et, en dessous, le nom du joueur s'il en a un autre
## que son nom par defaut ("Player #2", voir GamePlayers). Les lettres
## arrivent de l'avant (du cote de la camera) en apparaissant en fondu, avec
## un decalage d'une lettre a l'autre : celles du centre de la ligne d'abord,
## puis de proche en proche jusqu'aux bords. Une fois les lettres en place,
## un spot les balaye de gauche a droite, comme le titre de l'ecran titre
## (TitleIntro3D). Puis elles partent sur les cotes en s'effacant : celles de
## la moitie gauche de la ligne vers la gauche, les autres vers la droite,
## celles des bords d'abord, avec un decalage d'une lettre a l'autre. Il
## couvre la zone de score de l'ecran de jeu (sous le panneau lateral et le
## bandeau inferieur, voir game_screen.tscn) et ne bloque pas les
## interactions avec l'ecran en dessous.
##
## Rendu dans un SubViewport transparent, en HDR 2D pour un fondu continu
## (alpha flottant, voir GameSelect._setup_carousel_layer), qui n'est mis a
## jour que pendant l'animation.

const FONT := preload("res://assets/udg-3d-assets/hemihead/HemiHeadNoBacking.glb")
## Panorama de l'environnement pour le renderer Compatibility de la carte
## (voir TitleIntro3D.SKY_COMPATIBILITY_PATH).
const SKY_COMPATIBILITY_PATH := "res://assets/udg-3d-assets/environment/hotel_room_compat.hdr"
## Lettres accentuees et leur equivalent sans accent, a la meme position : le
## jeu de caracteres n'a que A-Z, a-z, 0-9, "-" et "#" (en minuscules ici,
## voir _displayable() pour les majuscules) : a, c, e, i, n, o, u, y.
const ACCENTED := "àáâãäåçèéêëìíîïñòóôõöøùúûüýÿ"
const UNACCENTED := "aaaaaaceeeeiiiinoooooouuuuyy"

@export_group("Texte")
## Agrandissement de "Player #n" (1 = taille des caracteres generes).
@export var player_scale: float = 2.0
## Agrandissement du nom du joueur.
@export var name_scale: float = 1.4
## Largeur maximale d'une ligne, en metres : un nom plus long est reduit.
@export var max_width: float = 1.15
## Ecart entre le bas de "Player #n" et le haut du nom, en metres.
@export var line_gap: float = 0.035
## Espace entre deux mots, a l'echelle des caracteres.
@export var word_gap: float = 0.03
## Hauteur du centre du bandeau par rapport au centre de la zone, en metres.
@export var block_offset_y: float = 0.02

@export_group("Arrivee")
## Distance de depart des lettres devant leur place, vers la camera, en metres.
@export var approach_distance: float = 0.7
@export var letter_duration: float = 0.55
## Decalage entre deux lettres voisines, du centre de la ligne vers ses bords.
@export var letter_stagger: float = 0.07
## Retard de l'arrivee du nom sur celle de "Player #n".
@export var name_delay: float = 0.15

@export_group("Spot")
## Attente entre l'arrivee de la derniere lettre et le debut du balayage.
@export var sweep_delay: float = 0.1
@export var sweep_duration: float = 1.0
## Faible, comme celui du titre : le spot est presque dans l'axe du reflet
## des faces avant vers la camera, et le metal brule vite en blanc.
@export var spot_energy: float = 0.5
## Position du spot par rapport au point vise sur la ligne mediane du bandeau.
## A sa hauteur, son reflet vers la camera tombe entre les deux lignes et les
## eclaire toutes deux ; place plus haut, comme celui du titre, il
## n'eclairerait que la ligne du haut.
@export var spot_offset := Vector3(0.0, 0.0, 0.45)

@export_group("Depart")
## Attente entre la fin du balayage et le depart des lettres.
@export var hold_duration: float = 0.3
@export var exit_duration: float = 0.45
## Deplacement horizontal de chaque lettre pendant qu'elle s'efface, en metres.
@export var exit_distance: float = 0.45
## Decalage entre deux lettres voisines, des bords de la ligne vers son centre.
@export var exit_stagger: float = 0.05

## Voile sombre derriere les lettres, pour qu'elles se detachent du panneau de
## score ; il apparait et disparait avec elles.
@onready var _backdrop: TextureRect = $Backdrop
@onready var _viewport: SubViewport = $Layer/SubViewport
@onready var _lines: Node3D = $Layer/SubViewport/Stage/Lines
@onready var _spot: SpotLight3D = $Layer/SubViewport/Stage/Spot

var _tween: Tween
## Demi-largeur de la ligne la plus large du bandeau en cours, en metres :
## le balayage du spot part et finit au-dela.
var _half_width := 0.0
## Nom par defaut d'un joueur, qui n'est pas affiche sous "Player #n".
var _default_name := RegEx.create_from_string("^" + PlayerEditPanel.DEFAULT_NAME_PREFIX + "\\d+$")

func _ready() -> void:
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		var sky := ($Layer/SubViewport/Stage/WorldEnvironment as WorldEnvironment).environment.sky
		(sky.sky_material as PanoramaSkyMaterial).panorama = load(SKY_COMPATIBILITY_PATH)
	_viewport.use_hdr_2d = true
	# Avec le renderer Mobile, la texture d'un SubViewport en HDR 2D est
	# lineaire : le FXAA la repasse en sRGB (voir intro_fxaa.gdshader).
	(($Layer as SubViewportContainer).material as ShaderMaterial).set_shader_parameter(
		"linear_input", RenderingServer.get_current_rendering_method() == "mobile")
	# Les caracteres sont lus des maintenant plutot qu'au premier tour.
	HemiHeadText.has_glyph("#", FONT)
	_stop()

## Joue le bandeau du joueur `index` (0 = "Player #1", ordre de passage) et
## de nom `player_name`. Remplace le bandeau en cours, s'il y en a un.
func show_player(index: int, player_name: String) -> void:
	_clear()
	var texts: Array[Array] = [["Player #%d" % (index + 1), player_scale]]
	var shown_name := _displayable(player_name)
	if shown_name != "" and not _default_name.search(player_name.strip_edges()):
		texts.append([shown_name, name_scale])

	# Lignes empilees de haut en bas, leur bloc centre sur block_offset_y.
	var lines: Array[Array] = []        # [pivots de la ligne, agrandissement]
	var top := 0.0
	var bottom := 0.0
	_half_width = 0.0
	for k in texts.size():
		var line := Node3D.new()
		_lines.add_child(line)
		var text := HemiHeadText.new(line, texts[k][0], 1, word_gap, FONT)
		var line_scale := minf(texts[k][1], max_width / maxf(text.bounds.size.x, 0.001))
		line.scale = Vector3.ONE * line_scale
		_half_width = maxf(_half_width, text.bounds.size.x * line_scale / 2.0)
		if k == 0:
			top = text.bounds.end.y * line_scale
		else:
			line.position.y = bottom - line_gap - text.bounds.end.y * line_scale
		bottom = line.position.y + text.bounds.position.y * line_scale
		var pivots: Array[Node3D] = []
		for word in text.words:
			pivots.append_array(word)
		lines.append([pivots, line_scale])
	_lines.position.y = block_offset_y - (top + bottom) / 2.0

	visible = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_tween = create_tween().set_parallel()
	_backdrop.modulate.a = 0.0
	_tween.tween_property(_backdrop, "modulate:a", 1.0, letter_duration)
	for k in lines.size():
		_bring_in(lines[k][0], lines[k][1], name_delay * k)
	_tween.chain().tween_interval(sweep_delay)
	_tween.chain().tween_callback(_spot.show)
	_tween.chain().tween_method(_sweep, 0.0, 1.0, sweep_duration) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.chain().tween_callback(_spot.hide)
	_tween.chain().tween_interval(hold_duration)
	_tween.chain().tween_callback(_take_away.bind(lines))

## Ajoute a _tween l'arrivee des lettres `pivots` d'une ligne agrandie de
## `line_scale` : chacune part de approach_distance devant sa place,
## transparente, et s'y pose en apparaissant, apres `delay` plus un retard
## qui croit avec sa distance au centre de la ligne (celles du centre
## d'abord).
func _bring_in(pivots: Array[Node3D], line_scale: float, delay: float) -> void:
	var reach := 0.0
	for pivot in pivots:
		reach = maxf(reach, absf(pivot.position.x))
	# Les lettres des bords partent un demi-nombre de lettres apres le centre.
	var spread := letter_stagger * (pivots.size() - 1) / 2.0
	for pivot in pivots:
		var start := delay + (absf(pivot.position.x) / reach * spread if reach > 0.0 else 0.0)
		var rest_z := pivot.position.z
		var material := _fade_material(pivot.get_child(0) as MeshInstance3D)
		pivot.position.z += approach_distance / line_scale
		_tween.tween_property(pivot, "position:z", rest_z, letter_duration) \
			.set_delay(start).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_tween.tween_property(material, "albedo_color:a", 1.0, letter_duration) \
			.set_delay(start).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

## Donne a la lettre `mesh` son propre materiau, celui du jeu de caracteres en
## transparence, alpha a 0 : son fondu (albedo_color.a). Le renderer Mobile
## et le Compatibility de la carte ignorent GeometryInstance3D.transparency
## (Forward+ seulement). La pre-passe de profondeur ne laisse s'estomper que
## les faces visibles de la lettre, sans montrer ses faces cachees au travers ;
## les faces arriere, jamais vues, ne sont pas dessinees.
func _fade_material(mesh: MeshInstance3D) -> StandardMaterial3D:
	var material := mesh.get_active_material(0).duplicate() as StandardMaterial3D
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	material.cull_mode = BaseMaterial3D.CULL_BACK
	material.albedo_color.a = 0.0
	mesh.material_override = material
	return material

## Position du spot a l'instant `t` (0 a 1) du balayage : place devant la
## ligne mediane du bandeau et vise sur elle, il va de gauche a droite en
## partant et finissant a une largeur de faisceau des bords de la ligne la
## plus large, et s'allume et s'eteint hors des lettres (voir
## TitleIntro3D._sweep_spot()).
func _sweep(t: float) -> void:
	var reach := _half_width + spot_offset.length() * tan(deg_to_rad(_spot.spot_angle))
	var target := Vector3(lerpf(-reach, reach, t), block_offset_y, 0.0)
	_spot.position = target + spot_offset
	_spot.look_at(target)
	_spot.light_energy = spot_energy * clampf(sin(t * PI) * 3.0, 0.0, 1.0)

## Depart du bandeau : les lettres de chaque ligne des `lines` ([pivots,
## agrandissement]) partent sur le cote de la ligne ou elles sont, a gauche
## ou a droite de son centre, en accelerant et en s'effacant. Celles des
## bords partent d'abord, puis de proche en proche jusqu'au centre : une
## lettre ne rattrape jamais la suivante. Le voile s'efface avec elles, puis
## le bandeau est masque.
func _take_away(lines: Array[Array]) -> void:
	_tween = create_tween().set_parallel()
	var last := 0.0
	for line in lines:
		var pivots: Array[Node3D] = line[0]
		var reach := 0.0
		for pivot in pivots:
			reach = maxf(reach, absf(pivot.position.x))
		var spread := exit_stagger * (pivots.size() - 1) / 2.0
		last = maxf(last, spread)
		for pivot in pivots:
			var x := pivot.position.x
			var start := (1.0 - absf(x) / reach) * spread if reach > 0.0 else 0.0
			var side := -1.0 if x < 0.0 else 1.0
			_tween.tween_property(pivot, "position:x", x + side * exit_distance / line[1], exit_duration) \
				.set_delay(start).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			_tween.tween_property((pivot.get_child(0) as MeshInstance3D).material_override,
				"albedo_color:a", 0.0, exit_duration).set_delay(start) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_tween.tween_property(_backdrop, "modulate:a", 0.0, exit_duration + last)
	_tween.chain().tween_callback(_stop)

## `player_name` reduit aux caracteres du jeu HemiHead : lettres accentuees
## remplacees par leur lettre sans accent, autres caracteres retires (les
## espaces restent). Vide s'il n'en reste rien d'affichable.
func _displayable(player_name: String) -> String:
	var shown := ""
	for ch in player_name.strip_edges():
		if ch == " " or HemiHeadText.has_glyph(ch, FONT):
			shown += ch
			continue
		var plain := ACCENTED.find(ch.to_lower())
		if plain >= 0:
			var base := UNACCENTED[plain]
			shown += base if ch == ch.to_lower() else base.to_upper()
	return shown.strip_edges()

## Arrete l'animation en cours et retire les lettres, le bandeau reste
## affiche (voir show_player()).
func _clear() -> void:
	if _tween:
		_tween.kill()
		_tween = null
	_spot.hide()
	for line in _lines.get_children():
		_lines.remove_child(line)
		line.queue_free()

## Fin du bandeau : masque, il n'est plus rendu.
func _stop() -> void:
	_clear()
	visible = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
