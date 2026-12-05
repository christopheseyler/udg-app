extends Control

## Ecran de selection de jeu. S'ouvre sur le fond assombri par l'ecran
## titre, puis le carrousel apparait : carrousel 3D de logos de jeux disposes
## sur un cylindre (voir GameCarousel3D), rendu dans un SubViewport
## transparent au-dessus du fond. Le logo en face du joueur est net, les
## autres s'estompent progressivement selon leur angle sur le cylindre.
## Navigation par gesture (glisser au tactile ou a la souris) : la
## transparence et la position se mettent a jour en temps reel pendant
## le geste, puis le carrousel se cale sur le logo le plus proche au
## relachement. Bouton PlayButton pour valider la selection.

## Les jeux proposes sont definis dans games/ (voir game_registry.gd).
## La musique des menus (MenuMusic) demarre en fondu a l'ouverture de cet
## ecran, s'arrete en fondu au lancement d'une partie et reprend au retour.

const PLAYERS_ORDER_SCREEN := preload("res://shared_screens/players_order_screen/players_order_screen.tscn")
const SETTINGS_SCREEN := preload("res://main_screens/settings_screen/settings_screen.tscn")

@export var settle_duration: float = 0.35

@export_group("Bouton Jouer")
@export var button_press_scale: float = 0.88
@export var button_press_offset: float = 8.0
@export var button_press_duration: float = 0.07

@export_group("Intro")
@export var carousel_fade_in_duration: float = 0.8

@export_group("Selection")
@export var select_duration: float = 0.6

@onready var carousel_layer: SubViewportContainer = $Carousel3DLayer
@onready var carousel: GameCarousel3D = $Carousel3DLayer/SubViewport/GameCarousel3D
@onready var play_button: TextureButton = $PlayButton
@onready var setup_panel: GameSetupPanel = $SetupPanel
@onready var players_panel: GamePlayers = $PlayersPanel
@onready var options_panel: GameOptions = $OptionsPanel
@onready var rules_panel: RulesPanel = $RulesPanel
@onready var keyboard: PanelContainer = $OnscreenKeyboard
@onready var settings_button: Button = $SettingsButton

var games: Array[GameDefinition] = GameRegistry.create_all()
var current_index: int = 0
var _intro_done := false
var _selecting := false
var _selection_amount := 0.0
var _scroll_offset: float = 0.0

var _dragging: bool = false
var _drag_start_x: float = 0.0
var _drag_start_offset: float = 0.0
var _tween: Tween

var _play_button_base_position: Vector2
var _button_tween: Tween

func _ready() -> void:
	MenuMusic.play()
	_setup_carousel_layer()
	carousel.set_games(games)
	_update_carousel()
	_setup_play_button()
	_setup_panels()
	settings_button.pressed.connect(_on_settings_pressed)

	if has_node("LeftButton"):
		$LeftButton.pressed.connect(func(): _go_to_index(current_index - 1))
	if has_node("RightButton"):
		$RightButton.pressed.connect(func(): _go_to_index(current_index + 1))

	_play_intro()

## Ouverture : le carrousel et le bouton apparaissent en fondu sur le
## fond deja assombri. Les interactions sont bloquees pendant le fondu.
func _play_intro() -> void:
	carousel_layer.modulate.a = 0.0
	play_button.modulate.a = 0.0
	play_button.disabled = true

	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(carousel_layer, "modulate:a", 1.0, carousel_fade_in_duration)
	tween.tween_property(play_button, "modulate:a", 1.0, carousel_fade_in_duration)
	tween.set_parallel(false)
	tween.tween_callback(_on_intro_finished)

func _on_intro_finished() -> void:
	_intro_done = true
	play_button.disabled = false

func _on_settings_pressed() -> void:
	var screen: SettingsScreen = SETTINGS_SCREEN.instantiate()
	screen.z_index = 300
	add_child(screen)
	screen.back_pressed.connect(screen.queue_free)

## Le carrousel estompe ses logos par l'alpha de son image 3D (voir
## GameLogo3D.set_opacity()), et le glow de son environnement fait briller
## l'eclair de 3-2-1 Zap. Son SubViewport est donc en HDR 2D avec les deux
## renderers : sans HDR, le renderer Mobile stocke l'image en RGB10A2, avec
## 2 bits d'alpha (quatre niveaux d'estompage seulement), et le renderer
## Compatibility de la carte n'applique pas le glow a un SubViewport
## transparent. En HDR 2D, l'image passe en flottant ; avec le renderer Mobile,
## la texture du SubViewport devient aussi lineaire, et le FXAA la repasse en
## sRGB. Celle du renderer Compatibility reste en sRGB.
func _setup_carousel_layer() -> void:
	($Carousel3DLayer/SubViewport as SubViewport).use_hdr_2d = true
	var linear := RenderingServer.get_current_rendering_method() == "mobile"
	(carousel_layer.material as ShaderMaterial).set_shader_parameter("linear_input", linear)

func _update_carousel() -> void:
	carousel.update_layout(_scroll_offset, _selection_amount, current_index)

func _gui_input(event: InputEvent) -> void:
	if not _intro_done:
		return
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		if event.pressed:
			_start_drag(event.position.x)
		elif _dragging:
			_end_drag()
	elif event is InputEventScreenDrag and _dragging:
		_update_drag(event.position.x)
	elif event is InputEventMouseMotion and _dragging and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		_update_drag(event.position.x)

func _start_drag(x: float) -> void:
	if _tween:
		_tween.kill()
	_dragging = true
	_drag_start_x = x
	_drag_start_offset = _scroll_offset

func _update_drag(x: float) -> void:
	var delta_x := x - _drag_start_x
	_scroll_offset = fposmod(_drag_start_offset - delta_x / carousel.pixels_per_game(), float(games.size()))
	_update_carousel()

func _end_drag() -> void:
	_dragging = false
	current_index = roundi(_scroll_offset) % games.size()
	_settle_to_current()

func _go_to_index(index: int) -> void:
	var n := games.size()
	current_index = ((index % n) + n) % n
	_settle_to_current()

## Anime _scroll_offset vers current_index en empruntant le chemin le
## plus court sur le cylindre (defilement infini : peut continuer au-dela
## de 0 ou de n-1 plutot que de revenir en arriere en traversant l'ecran).
func _settle_to_current() -> void:
	if _tween:
		_tween.kill()
	var n := games.size()
	var shortest_diff := wrapf(float(current_index) - _scroll_offset, -n / 2.0, n / 2.0)
	var target := _scroll_offset + shortest_diff
	_tween = create_tween()
	_tween.tween_method(_set_scroll_offset, _scroll_offset, target, settle_duration) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.finished.connect(func(): _scroll_offset = fposmod(_scroll_offset, float(n)))

func _set_scroll_offset(value: float) -> void:
	_scroll_offset = value
	_update_carousel()

## Prepare le bouton texture "start_button" : centre le pivot pour que
## l'enfoncement se fasse depuis son centre, et branche l'animation de
## pression sur button_down/button_up (independants de "pressed", qui
## ne se declenche qu'au relachement a l'interieur du bouton).
func _setup_play_button() -> void:
	# Selection du jeu : son de selection plutot que le clic (UiSounds).
	UiSounds.use_select_sound(play_button)
	play_button.pivot_offset = play_button.size / 2.0
	_play_button_base_position = play_button.position
	play_button.button_down.connect(_on_play_button_down)
	play_button.button_up.connect(_on_play_button_up)
	play_button.pressed.connect(_on_play_pressed)

func _on_play_button_down() -> void:
	if _button_tween:
		_button_tween.kill()
	_button_tween = create_tween()
	_button_tween.set_parallel(true)
	_button_tween.tween_property(play_button, "scale", Vector2.ONE * button_press_scale, button_press_duration)
	_button_tween.tween_property(play_button, "position:y", _play_button_base_position.y + button_press_offset, button_press_duration)

func _on_play_button_up() -> void:
	if _button_tween:
		_button_tween.kill()
	_button_tween = create_tween()
	_button_tween.set_parallel(true)
	_button_tween.tween_property(play_button, "scale", Vector2.ONE, button_press_duration)
	_button_tween.tween_property(play_button, "position:y", _play_button_base_position.y, button_press_duration)

func _on_play_pressed() -> void:
	if _selecting:
		return
	_selecting = true
	_intro_done = false
	play_button.disabled = true

	var selected_game := games[current_index]
	print("Jeu selectionne : ", selected_game.id)
	_configure_panels_for(selected_game)
	_animate_selection(1.0).finished.connect(setup_panel.show_panel)

## Anime _selection_amount (0 = carrousel, 1 = jeu selectionne) : le logo
## choisi zoome legerement et se centre au milieu de l'ecran, les autres
## logos disparaissent en fondu en glissant lateralement (vers la gauche ou
## la droite selon leur position d'origine) et le bouton s'efface en fondu.
## Anime dans les deux sens : 0 revient au carrousel (bouton Back).
func _animate_selection(target: float) -> Tween:
	if _tween:
		_tween.kill()
	_scroll_offset = float(current_index)

	_tween = create_tween().set_parallel(true)
	_tween.tween_method(_set_selection_amount, _selection_amount, target, select_duration) 		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(play_button, "modulate:a", 1.0 - target, select_duration)
	return _tween

func _set_selection_amount(value: float) -> void:
	_selection_amount = value
	_update_carousel()

## Branche les panneaux de configuration : Players / Options / Rules s'ouvrent
## au-dessus du panneau de boutons (un seul a la fois), Back ferme tout et
## revient au carrousel, Start lance la partie.
func _setup_panels() -> void:
	setup_panel.back_pressed.connect(_on_back_pressed)
	setup_panel.players_pressed.connect(_toggle_sub_panel.bind(players_panel))
	setup_panel.options_pressed.connect(_toggle_sub_panel.bind(options_panel))
	setup_panel.rules_pressed.connect(_toggle_sub_panel.bind(rules_panel))
	setup_panel.start_pressed.connect(_on_start_pressed)
	players_panel.name_edit_opened.connect(keyboard.show)
	players_panel.name_edit_closed.connect(keyboard.hide)

## Adapte les panneaux au jeu choisi : nombre max de joueurs, options et
## regles (les boutons Options / Rules sont desactives si le jeu n'en a pas).
func _configure_panels_for(game: GameDefinition) -> void:
	players_panel.set_max_players(game.max_players)
	options_panel.set_options(game.options)
	setup_panel.set_options_enabled(not game.options.is_empty())
	rules_panel.set_rules(game.rules)
	setup_panel.set_rules_enabled(not game.rules.is_empty())

func _toggle_sub_panel(panel: SlidePanel) -> void:
	keyboard.hide()
	for other: SlidePanel in [players_panel, options_panel, rules_panel]:
		if other != panel:
			other.hide_panel()
	if panel.is_open:
		panel.hide_panel()
	else:
		panel.show_panel()
	setup_panel.set_open_panels(players_panel.is_open, options_panel.is_open, rules_panel.is_open)

func _on_back_pressed() -> void:
	keyboard.hide()
	players_panel.hide_panel()
	options_panel.hide_panel()
	rules_panel.hide_panel()
	setup_panel.set_open_panels(false, false, false)
	setup_panel.hide_panel()
	_animate_selection(0.0).finished.connect(_on_selection_cancelled)

func _on_selection_cancelled() -> void:
	_selecting = false
	_intro_done = true
	play_button.disabled = false

func _on_start_pressed() -> void:
	var player_names := players_panel.get_player_names()
	var game := games[current_index]
	# Pas assez de joueurs pour ce jeu : ouvre le panneau des joueurs.
	if player_names.is_empty() or player_names.size() < game.min_players:
		if not players_panel.is_open:
			_toggle_sub_panel(players_panel)
		return

	if game.uses_players_order and player_names.size() > 1:
		_show_players_order(player_names)
	else:
		_start_game(player_names)

## Affiche l'ecran d'ordre de passage par-dessus les panneaux : Back revient a
## la configuration, Confirm lance la partie avec l'ordre choisi.
func _show_players_order(player_names: Array[String]) -> void:
	var order_screen: PlayersOrderScreen = PLAYERS_ORDER_SCREEN.instantiate()
	order_screen.z_index = 300
	add_child(order_screen)
	UiSounds.play_window()
	order_screen.set_players(player_names)
	order_screen.set_reverse_order(games[current_index].reverse_players_order)
	order_screen.back_pressed.connect(order_screen.queue_free)
	order_screen.order_confirmed.connect(func(ordered: Array[String]):
		order_screen.queue_free()
		_start_game(ordered))

## Remplace l'ecran de selection par l'ecran du jeu choisi. L'ecran de
## selection est retire de l'arbre mais conserve tel quel (jeu choisi, joueurs,
## options, panneau de configuration) : quitter le jeu (Back confirme) le
## remet en place, comme avant le Start.
func _start_game(player_names: Array[String]) -> void:
	var game := games[current_index]
	var options := options_panel.get_values()
	print("Start : ", {"game": game.id, "players": player_names, "options": options})
	if game.screen_scene == null:
		return

	var tree := get_tree()
	var game_screen: GameScreen = game.screen_scene.instantiate()
	game_screen.back_confirmed.connect(func():
		game_screen.queue_free()
		tree.root.add_child(self)
		tree.current_scene = self
		MenuMusic.play())
	tree.root.add_child(game_screen)
	game_screen.set_game_name(game.name)
	game_screen.player_names = player_names.duplicate()
	game_screen.setup(player_names, options)
	tree.current_scene = game_screen
	tree.root.remove_child(self)
	MenuMusic.stop()
