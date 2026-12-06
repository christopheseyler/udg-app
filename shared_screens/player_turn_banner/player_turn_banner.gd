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
## Le 321 Zap s'en sert aussi pour le joueur zappe (show_zapped()) : memes
## lettres et meme arrivee, puis elles tremblent de plus en plus fort en
## virant au jaune lumineux de l'eclair du logo, et l'image "Zap!" apparait
## pendant qu'elles flambent d'un coup et s'effacent en s'ecartant du centre
## comme soufflees par une explosion.
##
## Et Hammer Cricket pour le joueur qui prend un Hammer (show_hammered()) :
## memes lettres et meme arrivee, puis le marteau du logo part de l'avant-plan
## et file vers les lettres en tournoyant, la tete la premiere. Des l'impact
## (flash et secousse, signal hammer_struck), les lettres volent en eclats
## dans toutes les directions en tournoyant et en retombant, et le marteau
## rebondit vers l'avant et sort du bandeau.
##
## Et le X01 pour le joueur qui doit donner des flechettes en mode "Give-me
## your darts" (show_given_darts()) : memes lettres et meme arrivee, puis les
## flechettes qu'il donne apparaissent une a une sous son nom, en zoom arriere
## et en fondu. Elles restent un instant, puis lettres et flechettes se
## dispersent au hasard dans toutes les directions, comme les eclats du
## Hammer.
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
## Materiau que prennent les lettres du joueur zappe : celui de l'eclair du
## logo du 321 Zap (zap_321_logo_bolt.tscn), en plus sature pour que le
## tonemapping AgX du bandeau, qui blanchit les couleurs lumineuses, le garde
## jaune.
const ZAP_ALBEDO := Color(1.0, 0.82, 0.0)
const ZAP_EMISSION := Color(1.0, 0.72, 0.0)
const ZAP_METALLIC := 0.4
const ZAP_ROUGHNESS := 0.35
## Glow du zap avec le renderer Compatibility de la carte, dont le halo est
## plus faible que celui du Mobile a reglages egaux et blanchit tout aux
## fortes emissions : seuil plus bas, emission plus forte pendant la charge
## et plus faible a l'embrasement (remplacent glow_energy et burst_energy).
const COMPATIBILITY_GLOW_THRESHOLD := 0.6
const COMPATIBILITY_GLOW_INTENSITY := 1.0
const COMPATIBILITY_GLOW_ENERGY := 1.5
const COMPATIBILITY_BURST_ENERGY := 4.0

## Emis quand le marteau frappe les lettres (show_hammered()).
signal hammer_struck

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

@export_group("Zap")
## Duree pendant laquelle les lettres tremblent de plus en plus fort en virant
## au jaune lumineux, une fois arrivees.
@export var charge_duration: float = 0.8
## Ecart maximal d'une lettre a sa place quand elle tremble, en metres.
@export var shake_amplitude: float = 0.01
## Energie de l'emission des lettres une fois jaunes et au plus fort de leur
## embrasement (renderer Mobile ; voir COMPATIBILITY_GLOW_ENERGY).
@export var glow_energy: float = 1.2
@export var burst_energy: float = 8.0
## Duree de l'embrasement des lettres, qui s'effacent en meme temps.
@export var burst_duration: float = 0.45
## Zoom "explosif" des lettres pendant leur embrasement, depuis le centre du
## bandeau, tres rapide au debut : leurs ecarts au centre sont multiplies par
## 1 + explode_spread et leur taille par 1 + explode_grow (elles s'ecartent
## plus qu'elles ne grossissent), et elles avancent vers la camera de
## explode_depth metres.
@export var explode_spread: float = 0.6
@export var explode_grow: float = 0.4
@export var explode_depth: float = 0.05
## Taille de l'image "Zap!" (en pixels de l'ecran), son agrandissement quand
## elle apparait et la duree de son apparition.
@export var stamp_size := Vector2(1000, 500)
@export var stamp_start_scale: float = 1.6
@export var stamp_in_duration: float = 0.3
## Duree d'affichage de l'image "Zap!", puis de son effacement.
@export var stamp_hold: float = 1.0
@export var stamp_fade: float = 0.3

@export_group("Hammer")
## Agrandissement du marteau (1 = taille du modele).
@export var hammer_scale: float = 1.2
## Point frappe par le milieu de la face du marteau, par rapport au centre du
## bandeau, et sa profondeur devant les lettres, en metres.
@export var hammer_target := Vector3(0.0, 0.0, 0.06)
## Depart du marteau (son centre de gravite) par rapport au centre du
## bandeau, en metres : a l'avant-plan, pres de la camera (z = 1,3), au bord
## droit du bandeau.
@export var hammer_start := Vector3(0.3, 0.05, 0.85)
## Duree du vol jusqu'a l'impact, nombre de tours du marteau sur lui-meme
## pendant le vol (bout par-dessus bout) et acceleration (exposant de
## l'avancee : 1 a vitesse constante).
@export var hammer_flight_duration: float = 0.6
@export var hammer_turns: float = 2.0
@export var hammer_flight_ease: float = 1.4
## Rebond du marteau des l'impact : vitesse de depart (m/s, vers l'avant),
## pesanteur (m/s^2), rotation en sens inverse du vol (rad/s) et duree, le
## temps de sortir du bandeau.
@export var hammer_bounce_velocity := Vector3(0.9, 0.6, 0.8)
@export var hammer_bounce_gravity: float = 4.0
@export var hammer_bounce_spin: float = 8.0
@export var hammer_bounce_duration: float = 0.6
## Eclats : duree (les lettres s'effacent dans ses deux derniers tiers),
## vitesse de depart au hasard entre x et y (m/s), freinee par l'air (divisee
## par e toutes les scatter_drag secondes : les lettres partent d'un coup),
## part de leur direction qui les eloigne du point d'impact et part vers le
## haut (le reste au hasard), pesanteur (m/s^2) et vitesse de rotation
## maximale (rad/s).
@export var scatter_duration: float = 0.9
@export var scatter_speed := Vector2(2.0, 4.0)
@export var scatter_drag: float = 0.25
@export var scatter_outward: float = 0.7
@export var scatter_lift: float = 0.5
@export var scatter_gravity: float = 1.2
@export var scatter_spin: float = 14.0
## Secousse de la camera a l'impact (en metres) et flash au point d'impact,
## qui retombent en impact_duration.
@export var impact_shake: float = 0.02
@export var impact_duration: float = 0.3

@export_group("Flechettes donnees")
## Agrandissement des flechettes (1 = taille du modele).
@export var dart_scale: float = 2.3
## Inclinaison des flechettes sur la verticale, la pointe en bas a gauche, et
## vers la camera, l'empennage devant, en degres.
@export var dart_tilt: float = 40.0
@export var dart_lean: float = 20.0
## Ecart horizontal entre deux flechettes voisines, en metres, reduit si la
## rangee depasse max_width.
@export var dart_spacing: float = 0.16
## Ecart entre le bas du nom et le haut de la rangee de flechettes, en metres.
@export var dart_gap: float = 0.04
## Attente entre la pose de la derniere lettre et l'apparition de la premiere
## flechette, decalage entre deux flechettes et duree de l'apparition de
## chacune.
@export var dart_delay: float = 0.1
@export var dart_stagger: float = 0.3
@export var dart_duration: float = 0.45
## Taille d'une flechette au debut de son apparition, par rapport a sa taille
## finale (zoom arriere).
@export var dart_zoom: float = 3.0
## Attente, toutes les flechettes posees, avant la dispersion.
@export var give_hold: float = 0.8

## Voile sombre derriere les lettres, pour qu'elles se detachent du panneau de
## score ; il apparait et disparait avec elles.
@onready var _backdrop: TextureRect = $Backdrop
@onready var _viewport: SubViewport = $Layer/SubViewport
@onready var _environment: Environment = ($Layer/SubViewport/Stage/WorldEnvironment as WorldEnvironment).environment
@onready var _lines: Node3D = $Layer/SubViewport/Stage/Lines
@onready var _spot: SpotLight3D = $Layer/SubViewport/Stage/Spot
## Image du zap ("Zap!"), devant les lettres.
@onready var _stamp: TextureRect = $Stamp
@onready var _camera: Camera3D = $Layer/SubViewport/Stage/Camera3D
## Pivot du marteau de show_hammered(), a son centre de gravite (le modele
## en enfant).
@onready var _hammer: Node3D = $Layer/SubViewport/Stage/Hammer
## Flash de l'impact du marteau, devant les lettres. En 2D plutot qu'une
## lumiere 3D, qui ajouterait des shaders a compiler au moment de l'impact
## (voir prepare_hammer()).
@onready var _flash: TextureRect = $Flash

var _tween: Tween
## Apparition de l'image "Zap!", arretee avec le bandeau.
var _stamp_tween: Tween
## Demi-largeur de la ligne la plus large du bandeau en cours, en metres :
## le balayage du spot part et finit au-dela.
var _half_width := 0.0
## Lettres du bandeau en cours, toutes lignes confondues : {pivot, material,
## rest (position de repos du pivot), scale (agrandissement de sa ligne),
## centre (centre du bandeau, dans le repere de sa ligne), albedo, metallic,
## roughness (valeurs d'origine du materiau)} ; les eclats de show_hammered()
## y ajoutent velocity (m/s), spin_axis et spin (rad/s).
var _letters: Array[Dictionary] = []
## Vrai pendant l'animation d'un joueur zappe, qui prend un Hammer ou qui donne
## des flechettes (show_zapped(), show_hammered(), show_given_darts()).
var _penalty := false
## Marteau de show_hammered() (voir prepare_hammer()) : sa scene, son modele
## et le milieu de sa face de frappe par rapport a son centre de gravite (a
## l'echelle du bandeau).
var _hammer_scene: PackedScene
var _hammer_model: Node3D
var _hammer_face := Vector3.ZERO
## Vol du marteau : depart et arrivee de son centre de gravite, orientation a
## l'impact, et point frappe.
var _hammer_from := Vector3.ZERO
var _hammer_to := Vector3.ZERO
var _hammer_basis := Basis()
var _impact_point := Vector3.ZERO
## Flechette de show_given_darts() (voir prepare_darts()) : sa scene, son
## exemplaire en attente (dessine minuscule a chaque bandeau), le centre de
## son modele et sa longueur a l'echelle du bandeau.
var _dart_scene: PackedScene
var _dart_warm: Node3D
var _dart_centre := Vector3.ZERO
var _dart_length := 0.0
## Bas de la derniere ligne du bandeau en cours, dans le repere de _lines.
var _lines_bottom := 0.0
## Nom par defaut d'un joueur, qui n'est pas affiche sous "Player #n".
var _default_name := RegEx.create_from_string("^" + PlayerEditPanel.DEFAULT_NAME_PREFIX + "\\d+$")

func _ready() -> void:
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		(_environment.sky.sky_material as PanoramaSkyMaterial).panorama = load(SKY_COMPATIBILITY_PATH)
		_environment.glow_hdr_threshold = COMPATIBILITY_GLOW_THRESHOLD
		_environment.glow_intensity = COMPATIBILITY_GLOW_INTENSITY
		glow_energy = COMPATIBILITY_GLOW_ENERGY
		burst_energy = COMPATIBILITY_BURST_ENERGY
	_viewport.use_hdr_2d = true
	# Avec le renderer Mobile, la texture d'un SubViewport en HDR 2D est
	# lineaire : le FXAA la repasse en sRGB (voir intro_fxaa.gdshader).
	(($Layer as SubViewportContainer).material as ShaderMaterial).set_shader_parameter(
		"linear_input", RenderingServer.get_current_rendering_method() == "mobile")
	_stamp.size = stamp_size
	_stamp.pivot_offset = stamp_size / 2.0
	# Les caracteres sont lus des maintenant plutot qu'au premier tour.
	HemiHeadText.has_glyph("#", FONT)
	_stop()

## Joue le bandeau du joueur `index` (0 = "Player #1", ordre de passage) et
## de nom `player_name`. Remplace le bandeau en cours, s'il y en a un.
func show_player(index: int, player_name: String) -> void:
	_clear()
	var lines := _build(_texts([index], [player_name]), false)
	_tween.chain().tween_interval(sweep_delay)
	_tween.chain().tween_callback(_spot.show)
	_tween.chain().tween_method(_sweep, 0.0, 1.0, sweep_duration) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.chain().tween_callback(_spot.hide)
	_tween.chain().tween_interval(hold_duration)
	_tween.chain().tween_callback(_take_away.bind(lines))

## Joue le zap des joueurs `indices` (ordre de passage), de noms `names` :
## leur bandeau arrive comme celui de debut de tour, ses lettres tremblent de
## plus en plus fort en virant au jaune lumineux, puis `stamp` (l'image
## "Zap!") apparait pendant qu'elles s'embrasent et s'effacent. Il dure
## zap_duration(indices, names) ; remplace le bandeau en cours.
func show_zapped(indices: Array[int], names: Array[String], stamp: Texture2D) -> void:
	_clear()
	_penalty = true
	_build(_texts(indices, names), true)
	_environment.glow_enabled = true
	_stamp.texture = stamp
	_tween.chain().tween_method(_charge, 0.0, 1.0, charge_duration)
	_tween.chain().tween_callback(_show_stamp)
	_tween.tween_method(_burst, 0.0, 1.0, burst_duration)
	_tween.chain().tween_interval(maxf(stamp_hold - burst_duration, 0.0))
	_tween.chain().tween_property(_stamp, "modulate:a", 0.0, stamp_fade)
	_tween.tween_property(_backdrop, "modulate:a", 0.0, stamp_fade)
	_tween.chain().tween_callback(_stop)

## Duree de show_zapped(indices, names), de l'arrivee des lettres a
## l'effacement de l'image "Zap!".
func zap_duration(indices: Array[int], names: Array[String]) -> float:
	return _arrival_duration(_texts(indices, names)) + charge_duration \
		+ maxf(stamp_hold, burst_duration) + stamp_fade

## Joue le Hammer du joueur `index` (ordre de passage), de nom `player_name` :
## son bandeau arrive comme celui de debut de tour, puis le marteau de la
## scene `hammer` (voir prepare_hammer()) part de l'avant-plan et file vers
## les lettres en tournoyant ; elles volent en eclats des l'impact. Emet
## hammer_struck a l'impact, au bout de hammer_impact_delay() ; dure
## hammer_duration(). Remplace le bandeau en cours.
func show_hammered(index: int, player_name: String, hammer: PackedScene) -> void:
	_clear()
	_penalty = true
	prepare_hammer(hammer)
	_aim_hammer()
	_build(_texts([index], [player_name]), false)
	_tween.chain().tween_method(_fly, 0.0, 1.0, hammer_flight_duration)
	_tween.chain().tween_callback(_strike)
	_tween.chain().tween_method(_scatter, 0.0, scatter_duration, scatter_duration)
	_tween.tween_method(_shock, 0.0, 1.0, impact_duration)
	_tween.tween_method(_bounce, 0.0, hammer_bounce_duration, hammer_bounce_duration)
	_tween.tween_property(_backdrop, "modulate:a", 0.0, scatter_duration / 2.0) \
		.set_delay(scatter_duration / 2.0)
	_tween.chain().tween_callback(_stop)

## Delai entre show_hammered(index, player_name) et l'impact du marteau.
func hammer_impact_delay(index: int, player_name: String) -> float:
	return _arrival_duration(_texts([index], [player_name])) + hammer_flight_duration

## Duree de show_hammered(index, player_name), jusqu'a la disparition des
## eclats et du marteau.
func hammer_duration(index: int, player_name: String) -> float:
	return hammer_impact_delay(index, player_name) + maxf(scatter_duration, hammer_bounce_duration)

## Joue le don de flechettes des joueurs `indices` (ordre de passage), de noms
## `names`, en mode "Give-me your darts" du X01 : leur bandeau arrive comme
## celui de debut de tour, puis `count` flechettes de la scene `dart` (voir
## prepare_darts()) apparaissent une a une sous les lettres, en zoom arriere et
## en fondu ; apres give_hold, lettres et flechettes se dispersent au hasard.
## Remplace le bandeau en cours.
func show_given_darts(indices: Array[int], names: Array[String], count: int, dart: PackedScene) -> void:
	_clear()
	_penalty = true
	prepare_darts(dart)
	var texts := _texts(indices, names)
	_build(texts, false, dart_gap + _dart_extent().y)
	_bring_darts(count, _arrival_duration(texts) + dart_delay)
	_tween.chain().tween_interval(give_hold)
	_tween.chain().tween_callback(_launch.bind(Vector3(0.0, block_offset_y, 0.0), 0.0))
	_tween.chain().tween_method(_scatter, 0.0, scatter_duration, scatter_duration)
	_tween.tween_property(_backdrop, "modulate:a", 0.0, scatter_duration / 2.0) \
		.set_delay(scatter_duration / 2.0)
	_tween.chain().tween_callback(_stop)

## Pose une fois pour toutes la flechette de la scene `dart` pour
## show_given_darts() (pointe en bas du modele, selon -Y). Comme le marteau
## (voir prepare_hammer()), un exemplaire est dessine minuscule et cache
## derriere les lettres a chaque bandeau, avec le materiau en transparence des
## flechettes animees : ses shaders sont compiles des le premier bandeau de la
## partie. A appeler des le debut de la partie.
func prepare_darts(dart: PackedScene) -> void:
	if _dart_scene == dart:
		return
	if _dart_warm:
		_dart_warm.queue_free()
	_dart_scene = dart
	_dart_warm = dart.instantiate() as Node3D
	var box := _model_bounds(_dart_warm)
	_dart_centre = box.get_center()
	_dart_length = box.size.y * dart_scale
	_dart_material(_dart_warm)
	_dart_warm.transform = Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0.0, block_offset_y, -0.3))
	_hammer.get_parent().add_child(_dart_warm)

## Pose une fois pour toutes le modele de la scene `hammer` pour
## show_hammered() : le marteau du logo, debout (manche selon +Y, la tete en
## haut et dans l'axe x). En attendant son coup, il est dessine minuscule et
## cache derriere les lettres a chaque bandeau : le renderer Compatibility de
## la carte compile les shaders d'un materiau a son premier affichage, en
## figeant l'image, et ils le sont ainsi des le premier bandeau de la partie
## plutot qu'au depart du marteau. A appeler des le debut de la partie.
func prepare_hammer(hammer: PackedScene) -> void:
	if _hammer_scene == hammer:
		return
	if _hammer_model:
		_hammer_model.queue_free()
	_hammer_scene = hammer
	_hammer_model = hammer.instantiate() as Node3D
	var box := _model_bounds(_hammer_model)
	# Tete ronde : son axe est a un rayon (demi-epaisseur) du haut du modele.
	var head := Vector3(box.get_center().x, box.end.y - box.size.z / 2.0, box.get_center().z)
	# Centre de gravite sur le manche, pres de la tete, plus lourde.
	var centre := head + Vector3.DOWN * (head.y - box.position.y) * 0.3
	_hammer_face = (Vector3(box.position.x, head.y, head.z) - centre) * hammer_scale
	_hammer_model.transform = Transform3D(Basis.from_scale(Vector3.ONE * hammer_scale), -centre * hammer_scale)
	_hammer.add_child(_hammer_model)
	_park_hammer()

## Vrai pendant l'animation d'un joueur zappe, qui prend un Hammer ou qui donne
## des flechettes (show_zapped(), show_hammered(), show_given_darts()).
func is_playing_penalty() -> bool:
	return _penalty

## Arrete l'animation de show_zapped(), show_hammered() ou show_given_darts()
## si elle est en cours (pas le bandeau de debut de tour).
func hide_penalty() -> void:
	if _penalty:
		_stop()

## Duree de l'arrivee des lignes `texts` (voir _texts()), jusqu'a la pose de
## leur derniere lettre.
func _arrival_duration(texts: Array[Array]) -> float:
	var arrival := 0.0
	for k in texts.size():
		var glyphs := 0
		for ch in texts[k][0]:
			if HemiHeadText.has_glyph(ch, FONT):
				glyphs += 1
		arrival = maxf(arrival, name_delay * k + letter_stagger * maxi(glyphs - 1, 0) / 2.0 + letter_duration)
	return arrival

## Lignes du bandeau des joueurs `indices`, de noms `names` ([texte,
## agrandissement]) : "Player #n" ("Players #2 and #3" pour plusieurs
## joueurs) et, en dessous, leurs noms affichables (_displayable()), sauf si
## tous ont leur nom par defaut.
func _texts(indices: Array[int], names: Array[String]) -> Array[Array]:
	var numbers := PackedStringArray()
	var shown := PackedStringArray()
	var named := false
	for k in indices.size():
		numbers.append("#%d" % (indices[k] + 1))
		var player_name := names[k] if k < names.size() else ""
		var displayable := _displayable(player_name)
		if displayable != "":
			shown.append(displayable)
			named = named or not _default_name.search(player_name.strip_edges())
	var title := "Player " + numbers[0]
	if numbers.size() > 1:
		title = "Players %s and %s" % [" ".join(numbers.slice(0, -1)), numbers[-1]]
	var texts: Array[Array] = [[title, player_scale]]
	if named:
		texts.append([" and ".join(shown), name_scale])
	return texts

## Pose les lignes `texts` ([texte, agrandissement]) et lance leur arrivee
## dans un nouveau _tween (parallele) : le voile apparait et les lettres
## arrivent (_bring_in()). Les lettres prennent un materiau a elles, emissif
## si `glowing`. Le bloc centre sur block_offset_y comprend `reserve` metres
## laisses libres sous la derniere ligne (a partir de _lines_bottom). Rend
## les lignes ([pivots de la ligne, agrandissement]).
func _build(texts: Array[Array], glowing: bool, reserve: float = 0.0) -> Array[Array]:
	# Lignes empilees de haut en bas, leur bloc centre sur block_offset_y.
	var lines: Array[Array] = []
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
		for pivot in pivots:
			var material := _fade_material(pivot.get_child(0) as MeshInstance3D, glowing)
			_letters.append({"pivot": pivot, "material": material, "rest": pivot.position,
				"scale": line_scale, "albedo": material.albedo_color,
				"metallic": material.metallic, "roughness": material.roughness})
		lines.append([pivots, line_scale])
	_lines_bottom = bottom
	var middle := (top + bottom - reserve) / 2.0
	_lines.position.y = block_offset_y - middle
	for letter in _letters:
		var line := (letter.pivot as Node3D).get_parent() as Node3D
		letter.centre = Vector3(0.0, (middle - line.position.y) / letter.scale, 0.0)

	visible = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_tween = create_tween().set_parallel()
	_backdrop.modulate.a = 0.0
	_tween.tween_property(_backdrop, "modulate:a", 1.0, letter_duration)
	for k in lines.size():
		_bring_in(lines[k][0], lines[k][1], name_delay * k)
	return lines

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
		var material := (pivot.get_child(0) as MeshInstance3D).material_override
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
## les faces arriere, jamais vues, ne sont pas dessinees. Avec `glowing`,
## l'emission est activee des maintenant, eteinte (le zap l'allume) : l'activer
## en cours d'animation changerait de shader.
func _fade_material(mesh: MeshInstance3D, glowing: bool) -> StandardMaterial3D:
	var material := mesh.get_active_material(0).duplicate() as StandardMaterial3D
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	material.cull_mode = BaseMaterial3D.CULL_BACK
	material.albedo_color.a = 0.0
	if glowing:
		material.emission_enabled = true
		material.emission = ZAP_EMISSION
		material.emission_energy_multiplier = 0.0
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

## Montee du zap a l'instant `t` (0 a 1) : les lettres tremblent de plus en
## plus fort et prennent peu a peu le materiau de l'eclair du logo, jaune et
## lumineux (son emission brille avec le glow de l'environnement).
func _charge(t: float) -> void:
	var tint := ease(t, 0.6)
	for letter in _letters:
		_shake(letter, t)
		var material: StandardMaterial3D = letter.material
		var albedo: Color = letter.albedo
		material.albedo_color = Color(albedo.lerp(ZAP_ALBEDO, tint), 1.0)
		material.metallic = lerpf(letter.metallic, ZAP_METALLIC, tint)
		material.roughness = lerpf(letter.roughness, ZAP_ROUGHNESS, tint)
		material.emission_energy_multiplier = glow_energy * tint

## Embrasement des lettres a l'instant `u` (0 a 1), pendant que l'image
## "Zap!" apparait : leur emission bondit a burst_energy au premier quart, le
## zoom explosif les ecarte du centre du bandeau en les grossissant et elles
## s'effacent, en tremblant toujours de toute leur amplitude.
func _burst(u: float) -> void:
	var energy := lerpf(glow_energy, burst_energy, minf(u * 4.0, 1.0))
	# Effacees avant d'arriver aux bords du bandeau, ou elles seraient coupees.
	var alpha := 1.0 - smoothstep(0.05, 0.65, u)
	var blast := 1.0 - pow(2.0, -8.0 * u)
	for letter in _letters:
		var rest: Vector3 = letter.rest
		var centre: Vector3 = letter.centre
		var away := (rest - centre) * (1.0 + explode_spread * blast)
		var pivot: Node3D = letter.pivot
		pivot.position = Vector3(centre.x + away.x, centre.y + away.y,
			rest.z + explode_depth * blast / letter.scale) + _jitter(letter, 1.0)
		pivot.scale = Vector3.ONE * (1.0 + explode_grow * blast)
		var material: StandardMaterial3D = letter.material
		material.emission_energy_multiplier = energy
		material.albedo_color.a = alpha

## Ecarte la lettre `letter` de sa place au hasard, dans le plan de l'ecran,
## d'au plus `strength` fois shake_amplitude.
func _shake(letter: Dictionary, strength: float) -> void:
	(letter.pivot as Node3D).position = letter.rest + _jitter(letter, strength)

## Ecart au hasard de la lettre `letter`, dans le plan de l'ecran et dans le
## repere de sa ligne, d'au plus `strength` fois shake_amplitude a l'ecran.
func _jitter(letter: Dictionary, strength: float) -> Vector3:
	var offset := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), 0.0) * shake_amplitude * strength
	return offset / letter.scale

## Fait apparaitre l'image "Zap!" au centre du bandeau, en arrivant plus
## grande et en se posant avec un leger rebond.
func _show_stamp() -> void:
	_stamp.position = (size - stamp_size) / 2.0
	_stamp.scale = Vector2.ONE * stamp_start_scale
	_stamp.modulate.a = 0.0
	_stamp.show()
	_stamp_tween = create_tween().set_parallel()
	_stamp_tween.tween_property(_stamp, "modulate:a", 1.0, stamp_in_duration * 0.4)
	_stamp_tween.tween_property(_stamp, "scale", Vector2.ONE, stamp_in_duration) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

## Vol du marteau : son centre de gravite va de hammer_start a la place qui
## met le milieu de sa face de frappe sur hammer_target, ou il arrive la tete
## dans l'axe du vol, la face devant (bout -x) et le manche en haut, derriere
## la tete.
func _aim_hammer() -> void:
	_impact_point = Vector3(hammer_target.x, block_offset_y + hammer_target.y, hammer_target.z)
	_hammer_from = Vector3(hammer_start.x, block_offset_y + hammer_start.y, hammer_start.z)
	var x := (_hammer_from - _impact_point).normalized()
	var y := (Vector3.DOWN - x * Vector3.DOWN.dot(x)).normalized()
	_hammer_basis = Basis(x, y, x.cross(y))
	_hammer_to = _impact_point - _hammer_basis * _hammer_face

## Marteau a l'instant `t` (0 a 1) de son vol : il avance en accelerant et
## tourne bout par-dessus bout (autour de son axe z), la tete passant par le
## haut pour s'abattre sur les lettres, jusqu'a l'orientation de
## l'impact.
func _fly(t: float) -> void:
	_hammer.transform = Transform3D(_hammer_basis * Basis(Vector3.BACK, TAU * hammer_turns * (1.0 - t)),
		_hammer_from.lerp(_hammer_to, pow(t, hammer_flight_ease)))

## Rebond du marteau a `t` secondes de l'impact : il repart vers l'avant en
## tournant en sens inverse et retombe, jusqu'a sortir du bandeau.
func _bounce(t: float) -> void:
	_hammer.transform = Transform3D(_hammer_basis * Basis(Vector3.BACK, hammer_bounce_spin * t),
		_hammer_to + hammer_bounce_velocity * t + Vector3.DOWN * (hammer_bounce_gravity * t * t / 2.0))

## Marteau en attente de son coup : minuscule et cache derriere les lettres
## (voir prepare_hammer()).
func _park_hammer() -> void:
	_hammer.transform = Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0.0, block_offset_y, -0.3))
	_hammer.visible = _hammer_model != null

## Impact du marteau : hammer_struck, flash au point frappe et depart des
## eclats (_launch()).
func _strike() -> void:
	hammer_struck.emit()
	_flash.position = _camera.unproject_position(_impact_point) - _flash.size / 2.0
	_flash.show()
	_launch(_impact_point, scatter_lift)

## Depart des eclats (_scatter()) : pour chaque lettre ou flechette, une
## vitesse au hasard (en partie vers l'exterieur du point `origin` et, de
## `lift`, vers le haut, en profondeur pas trop vers la camera) et une
## rotation au hasard. Sans `lift`, les eclats sous `origin` s'en ecartent
## aussi franchement que ceux du dessus.
func _launch(origin: Vector3, lift: float) -> void:
	for letter in _letters:
		var line := (letter.pivot as Node3D).get_parent() as Node3D
		var away: Vector3 = _lines.position + line.position + letter.rest * letter.scale - origin
		away.z = 0.0
		var direction := _random_direction() + away.normalized() * scatter_outward + Vector3.UP * lift
		direction.z = clampf(direction.z, -0.8, 0.4)
		letter.velocity = direction.normalized() * randf_range(scatter_speed.x, scatter_speed.y)
		letter.spin_axis = _random_direction()
		letter.spin = randf_range(-scatter_spin, scatter_spin)

## Eclats a `t` secondes de leur depart (_launch()) : les lettres et les
## flechettes partent d'un coup, freinees par l'air, tournoient en retombant
## et s'effacent.
func _scatter(t: float) -> void:
	var alpha := 1.0 - smoothstep(scatter_duration / 3.0, scatter_duration, t)
	var travel := scatter_drag * (1.0 - exp(-t / scatter_drag))
	var fall := Vector3.DOWN * (scatter_gravity * t * t / 2.0)
	for letter in _letters:
		var pivot: Node3D = letter.pivot
		pivot.position = letter.rest + (letter.velocity * travel + fall) / letter.scale
		pivot.basis = Basis(letter.spin_axis, letter.spin * t)
		(letter.material as StandardMaterial3D).albedo_color.a = alpha

## Choc de l'impact du marteau a l'instant `t` (0 a 1) : la camera tremble et
## le flash grandit en s'effacant.
func _shock(t: float) -> void:
	var settle := (1.0 - t) * (1.0 - t)
	_camera.h_offset = randf_range(-1.0, 1.0) * impact_shake * settle
	_camera.v_offset = randf_range(-1.0, 1.0) * impact_shake * settle
	_flash.modulate.a = settle
	_flash.scale = Vector2.ONE * lerpf(0.5, 1.4, sqrt(t))

## Ajoute a _tween l'apparition de `count` flechettes en rangee sous les
## lettres, de gauche a droite, a partir de `delay` puis toutes les
## dart_stagger secondes : chacune part dart_zoom fois plus grande et
## transparente, et se reduit a sa taille en apparaissant. Elles rejoignent
## les lettres de _letters, pour la dispersion.
func _bring_darts(count: int, delay: float) -> void:
	var extent := _dart_extent()
	var row := Node3D.new()
	row.position.y = _lines_bottom - dart_gap - extent.y / 2.0
	_lines.add_child(row)
	var spacing := minf(dart_spacing, (max_width - extent.x) / maxf(count - 1, 1))
	var model_transform := Transform3D(_dart_basis() * Basis.from_scale(Vector3.ONE * dart_scale), Vector3.ZERO)
	model_transform.origin = -(model_transform.basis * _dart_centre)
	for k in count:
		var pivot := Node3D.new()
		pivot.position.x = (k - (count - 1) / 2.0) * spacing
		pivot.scale = Vector3.ONE * dart_zoom
		row.add_child(pivot)
		var model := _dart_scene.instantiate() as Node3D
		model.transform = model_transform
		pivot.add_child(model)
		var material := _dart_material(model)
		material.albedo_color.a = 0.0
		_letters.append({"pivot": pivot, "material": material, "rest": pivot.position, "scale": 1.0})
		var start := delay + dart_stagger * k
		_tween.tween_property(pivot, "scale", Vector3.ONE, dart_duration) \
			.set_delay(start).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_tween.tween_property(material, "albedo_color:a", 1.0, dart_duration * 0.6) \
			.set_delay(start).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

## Orientation d'une flechette de la rangee : inclinee de dart_tilt, la pointe
## en bas a gauche, penchee de dart_lean vers la camera par l'empennage, et
## tournee d'un huitieme de tour sur elle-meme pour montrer ses quatre ailes.
func _dart_basis() -> Basis:
	return Basis(Vector3.BACK, deg_to_rad(-dart_tilt)) * Basis(Vector3.RIGHT, deg_to_rad(dart_lean)) \
		* Basis(Vector3.UP, PI / 4.0)

## Largeur et hauteur a l'ecran d'une flechette de la rangee, de la pointe a
## l'empennage, en metres.
func _dart_extent() -> Vector2:
	var axis := _dart_basis() * Vector3(0.0, _dart_length, 0.0)
	return Vector2(absf(axis.x), absf(axis.y))

## Donne aux maillages de la flechette `model` un materiau a elle, celui de son
## modele en transparence (fondu par albedo_color.a, voir _fade_material()),
## et le rend. Les deux faces restent dessinees : les ailes de l'empennage sont
## des plans.
func _dart_material(model: Node3D) -> StandardMaterial3D:
	var material: StandardMaterial3D
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if not material:
			material = mesh.get_active_material(0).duplicate() as StandardMaterial3D
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
		mesh.material_override = material
	return material

## Encombrement des maillages de `model` dans son repere.
static func _model_bounds(model: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var to_model := Transform3D()
		var node: Node = mesh
		while node != model:
			to_model = (node as Node3D).transform * to_model
			node = node.get_parent()
		var part := to_model * mesh.mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	return box

## Direction au hasard, uniforme dans toutes les directions.
static func _random_direction() -> Vector3:
	return Vector3(randfn(0.0, 1.0), randfn(0.0, 1.0), randfn(0.0, 1.0)).normalized()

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
	if _stamp_tween:
		_stamp_tween.kill()
		_stamp_tween = null
	_stamp.hide()
	_stamp.modulate.a = 1.0
	_spot.hide()
	_environment.glow_enabled = false
	_park_hammer()
	_flash.hide()
	_camera.h_offset = 0.0
	_camera.v_offset = 0.0
	_penalty = false
	_letters.clear()
	for line in _lines.get_children():
		_lines.remove_child(line)
		line.queue_free()

## Fin du bandeau : masque, il n'est plus rendu.
func _stop() -> void:
	_clear()
	visible = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
