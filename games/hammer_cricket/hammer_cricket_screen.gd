class_name HammerCricketScreen
extends GameScreen

## Ecran de jeu de Hammer Cricket, base sur le template GameScreen. Regles
## dans HammerCricketRules ; le panneau (HammerCricketScorePanel) affiche la
## cible du round, le rappel de la penalite Hammer, les multiplicateurs de la
## volee en cours avec ce qu'a rapporte chaque flechette deja lancee, le
## resultat de la derniere volee et une ligne par joueur (le ou les meneurs en
## dore).
##
## Quand les 3 flechettes de la volee manquent toutes la cible valide (ou au
## Next d'une volee sans flechette valide), le bandeau 3D du joueur arrive
## comme celui de debut de tour et le marteau du logo vient frapper ses
## lettres, qui volent en eclats (PlayerTurnBanner.show_hammered) ; a
## l'impact, le mot "HAMMER!" s'abat sur la zone de score et la fait trembler.
## Jets ignores pendant l'animation ; "Remove your darts" attend sa fin.
##
## Comme dans Bob's 27, la volee en cours est recalculee a chaque jet depuis
## l'instantane de son debut, et chaque volee terminee garde le sien dans
## _turn_history pour Cancel hit.

const TITLE_FONT := preload("res://assets/fonts/HemiHead-BoldItalic.otf")
## Marteau du logo, qui frappe le bandeau du joueur (voir _show_hammer).
const HAMMER_SCENE := preload("res://games/hammer_cricket/hammer.glb")
## Mot "HAMMER!" (voir _drop_hammer_word) : il tombe de HAMMER_START_SCALE a sa
## taille en HAMMER_FALL_DURATION, en accelerant comme un marteau, puis la
## zone de score tremble HAMMER_SHAKE_DURATION secondes.
const HAMMER_FONT_SIZE := 220
const HAMMER_COLOR := Color(0.93, 0.1, 0.06)
const HAMMER_OUTLINE_COLOR := Color(1, 0.78, 0.25)
const HAMMER_START_SCALE := 2.6
const HAMMER_FALL_DURATION := 0.2
const HAMMER_TILT_DEGREES := -7.0
const HAMMER_SHAKE_DURATION := 0.35
const HAMMER_SHAKE_PIXELS := 18.0
## Le mot reste HAMMER_HOLD_DURATION secondes apres le tremblement, puis
## s'efface en HAMMER_FADE_DURATION pour laisser voir la penalite.
const HAMMER_HOLD_DURATION := 0.7
const HAMMER_FADE_DURATION := 0.4
## Attente entre l'impact du marteau et la chute du mot : le temps de voir les
## lettres voler en eclats, que le mot cacherait.
const HAMMER_WORD_DELAY := 0.3
## Mise en avant du titre quand un nouveau round commence (cible Wild
## devoilee, departage) : il grossit brievement puis revient a sa taille.
const TITLE_POP_SCALE := 1.3
const TITLE_POP_DURATION := 0.35

@onready var score_panel: HammerCricketScorePanel = $ScoreArea/ScorePanel

var _players: Array[String] = []
var _state: Dictionary = {}
var _turn_start_state: Dictionary = {}
var _turn_hits: Array[DartHit] = []
var _turn_history: Array[Dictionary] = []
var _turn_finalized := false
## Round affiche au dernier debut de tour, pour mettre en avant la cible d'un
## nouveau round.
var _shown_round := 0
var _hammer_label: Label
## Vrai des que le marteau est tombe pendant la volee en cours.
var _hammer_played := false
var _hammer_tween: Tween
## Place du panneau de score dans la zone de score (MarginContainer) avant
## qu'il ne tremble, et vrai tant qu'il n'y est pas revenu.
var _panel_rest := Vector2.ZERO
var _panel_shaken := false
var _title_tween: Tween

func _ready() -> void:
	super._ready()
	next_player_requested.connect(_on_next_player_requested)
	previous_player_requested.connect(_on_previous_player_requested)
	throw_cancelled.connect(_on_throw_cancelled)
	turn_banner.hammer_struck.connect(_drop_hammer_word)
	_create_hammer_label()

func setup(players: Array[String], options: Dictionary) -> void:
	_players = players.duplicate()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	_state = HammerCricketRules.new_state(_players, options.get("variant", "Open"),
		options.get("wild", "Off"), rng)
	last_round = HammerCricketRules.ROUNDS
	darts_per_turn = HammerCricketRules.MULTIPLIERS.size()
	reset_turn()
	clear_history()
	_turn_history.clear()
	_shown_round = 0
	score_panel.set_players(_players)
	score_panel.set_volley_visible(true)
	turn_banner.prepare_hammer(HAMMER_SCENE)
	_start_turn()

func _start_turn() -> void:
	_turn_start_state = HammerCricketRules.copy(_state)
	_turn_hits = []
	_turn_finalized = false
	_hide_hammer()
	_show_round()
	if _state.round > _shown_round:
		_pop_title.call_deferred()
	_shown_round = _state.round
	announce_player(HammerCricketRules.current_player(_state))
	_refresh_panel()

## Numero du round dans le panneau lateral ("Tiebreak" pendant le departage).
func _show_round() -> void:
	set_round(_state.round)
	if _state.tiebreak:
		round_label.text = "Tiebreak"

func _on_dart_hit(hit: DartHit) -> void:
	if _game_over or confirm_overlay.visible or remove_darts_screen.visible 			or turn_banner.is_playing_penalty():
		return
	if get_remaining_darts() <= 0:
		return
	_turn_hits.append(hit)
	add_throw(hit, HammerCricketRules.is_valid(hit, HammerCricketRules.target(_state), _state.masters))
	if _turn_hits.size() == darts_per_turn and HammerCricketRules.valid_count(_state, _turn_hits) == 0:
		_show_hammer()
		# "Remove your darts" (demande par add_throw) attend la fin de
		# l'animation.
		start_remove_darts_after_throw(_hammer_display_duration())
	_refresh_panel()

## Fin de volee : applique son resultat (penalite comprise) avant "Remove
## your darts", qui attend la fin du Hammer s'il tombe maintenant (Next
## presse avant la 3e flechette).
func _start_remove_darts() -> void:
	if not _turn_finalized:
		_state = HammerCricketRules.copy(_turn_start_state)
		var hammer := HammerCricketRules.valid_count(_state, _turn_hits) == 0
		HammerCricketRules.apply_volley(_state, _turn_hits)
		_turn_finalized = true
		_refresh_panel()
		if hammer and not _hammer_played:
			DartInputManager.stop_turn()
			_show_hammer()
			start_remove_darts_after_throw(_hammer_display_duration())
			return
	super._start_remove_darts()

func _on_next_player_requested() -> void:
	if _players.is_empty():
		return
	_turn_history.append({"state": _turn_start_state, "hits": _turn_hits.duplicate()})
	HammerCricketRules.advance(_state)
	if _state.over:
		_announce_result()
		return
	_start_turn()

func _on_previous_player_requested() -> void:
	if _turn_history.is_empty():
		return
	var entry: Dictionary = _turn_history.pop_back()
	_turn_start_state = entry.state
	_state = HammerCricketRules.copy(_turn_start_state)
	_turn_hits = entry.hits.duplicate()
	_turn_finalized = false
	_shown_round = _state.round
	_show_round()
	_refresh_panel()

func _on_throw_cancelled() -> void:
	if not _turn_hits.is_empty():
		_turn_hits.pop_back()
	if _turn_finalized:
		_state = HammerCricketRules.copy(_turn_start_state)
		_turn_finalized = false
	_hide_hammer()
	_refresh_panel()

func _refresh_panel() -> void:
	var view := _state if _turn_finalized or _game_over else _turn_start_state
	var target := HammerCricketRules.target(view)
	var label := HammerCricketRules.target_label(target)
	var title := "Target: %s" % label
	if _game_over:
		title = "Game over"
	elif view.tiebreak:
		title = "Tiebreak: %s" % label
	elif HammerCricketRules.is_wild(view):
		title = "Wild target: %s" % label
	var subtitle := ""
	if not _game_over:
		subtitle = "Hammer: -%d" % HammerCricketRules.hammer_penalty(target)
		if view.masters:
			subtitle = "%s only · %s" % ["Bull 50" if target == DartHit.BULL else "Triple %s" % label, subtitle]
	score_panel.set_header(title, subtitle, view.last_result)
	_refresh_volley(view)

	var current := HammerCricketRules.current_player(view)
	var best: int = view.scores.max()
	var everyone_level: bool = view.scores.min() == best
	for i in _players.size():
		var score: int = view.scores[i]
		var hint := ""
		var playing: bool = i == current and not _game_over
		if view.tiebreak_scores.has(i):
			hint = "Tiebreak: %+d" % view.tiebreak_scores[i]
		elif view.tiebreak and view.order.has(i):
			hint = "Tiebreak"
		if playing:
			# Volee en cours, comptee depuis son debut : la penalite des que
			# les 3 flechettes ont rate (ou la volee terminee), sinon ce qui
			# est deja acquis. Une fois la volee appliquee (view = _state), le
			# score affiche la contient deja.
			var gain := HammerCricketRules.volley_gain(_turn_start_state, _turn_hits)
			var complete := _turn_finalized or _turn_hits.size() >= darts_per_turn
			var hammer := complete and HammerCricketRules.valid_count(_turn_start_state, _turn_hits) == 0
			var penalty := HammerCricketRules.hammer_penalty(target)
			if not _turn_finalized and not view.tiebreak:
				score += -penalty if hammer else gain
			if hammer:
				hint = "HAMMER -%d" % penalty
			elif gain > 0:
				hint = "+%d this turn" % gain
			else:
				hint = "All miss = Hammer"
			if view.tiebreak:
				hint = "Tiebreak · " + hint
		score_panel.set_row(i, str(score), hint, not everyone_level and view.scores[i] == best)
	score_panel.set_current_player(current if not _game_over else -1)

## Bande des multiplicateurs : chaque flechette lancee avec ses points.
func _refresh_volley(view: Dictionary) -> void:
	score_panel.set_volley_visible(not _game_over)
	if _game_over:
		return
	var darts: Array[String] = []
	var counted: Array[bool] = []
	for i in _turn_hits.size():
		var hit := _turn_hits[i]
		var points := HammerCricketRules.dart_points(view, hit, i)
		var valid := HammerCricketRules.is_valid(hit, HammerCricketRules.target(view), view.masters)
		darts.append("%s +%d" % [hit.get_label(), points] if valid else hit.get_label())
		counted.append(valid)
	var next := _turn_hits.size() if not _turn_finalized and _turn_hits.size() < darts_per_turn else -1
	score_panel.set_volley(HammerCricketRules.multipliers(view), darts, counted, next)

func _announce_result() -> void:
	var standings := rank_standings(HammerCricketRules.standings_entries(_state), HammerCricketRules.better)
	var winners: Array[String] = []
	for entry in standings:
		if entry.rank == 1:
			winners.append(entry.name)
	_hide_hammer()
	announce_rank(winners, 1)
	finish_game(standings)
	_refresh_panel()

## Mot "HAMMER!" centre sur la zone de score, au-dessus du bandeau 3D (et sous
## les ecrans d'overlay), masque par defaut.
func _create_hammer_label() -> void:
	_hammer_label = Label.new()
	_hammer_label.text = "HAMMER!"
	_hammer_label.add_theme_font_override("font", TITLE_FONT)
	_hammer_label.add_theme_font_size_override("font_size", HAMMER_FONT_SIZE)
	_hammer_label.add_theme_color_override("font_color", HAMMER_COLOR)
	_hammer_label.add_theme_color_override("font_outline_color", HAMMER_OUTLINE_COLOR)
	_hammer_label.add_theme_constant_override("outline_size", 22)
	_hammer_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	_hammer_label.add_theme_constant_override("shadow_offset_x", 8)
	_hammer_label.add_theme_constant_override("shadow_offset_y", 10)
	_hammer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hammer_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hammer_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hammer_label.visible = false
	add_child(_hammer_label)
	move_child(_hammer_label, turn_banner.get_index() + 1)
	# Le bandeau couvre exactement la zone de score.
	_hammer_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		_hammer_label.set_offset(side, turn_banner.get_offset(side))

## Hammer du joueur en cours : son bandeau arrive et le marteau le frappe
## (le mot "HAMMER!" tombe a l'impact, voir _drop_hammer_word).
func _show_hammer() -> void:
	_hide_hammer()
	_hammer_played = true
	var index := HammerCricketRules.current_player(_turn_start_state)
	turn_banner.show_hammered(index, _players[index], HAMMER_SCENE)

## Duree de l'animation du Hammer du joueur en cours, jusqu'a l'effacement du
## mot "HAMMER!".
func _hammer_display_duration() -> float:
	var index := HammerCricketRules.current_player(_turn_start_state)
	var word := HAMMER_WORD_DELAY + HAMMER_FALL_DURATION + HAMMER_SHAKE_DURATION 		+ HAMMER_HOLD_DURATION + HAMMER_FADE_DURATION
	return maxf(turn_banner.hammer_duration(index, _players[index]),
		turn_banner.hammer_impact_delay(index, _players[index]) + word)

## Le marteau a frappe : apres HAMMER_WORD_DELAY, le mot arrive de haut et de
## grand en accelerant, se pose en penchant, puis la zone de score tremble.
func _drop_hammer_word() -> void:
	_hammer_label.visible = true
	_hammer_label.pivot_offset = _hammer_label.size / 2.0
	_hammer_label.scale = Vector2.ONE * HAMMER_START_SCALE
	_hammer_label.rotation_degrees = HAMMER_TILT_DEGREES * 2.0
	_hammer_label.modulate.a = 0.0
	_panel_rest = score_panel.position
	_panel_shaken = true
	_hammer_tween = create_tween()
	_hammer_tween.tween_interval(HAMMER_WORD_DELAY)
	_hammer_tween.tween_property(_hammer_label, "scale", Vector2.ONE, HAMMER_FALL_DURATION) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_hammer_tween.parallel().tween_property(_hammer_label, "rotation_degrees", HAMMER_TILT_DEGREES, HAMMER_FALL_DURATION) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_hammer_tween.parallel().tween_property(_hammer_label, "modulate:a", 1.0, HAMMER_FALL_DURATION * 0.5)
	_hammer_tween.tween_method(_shake_score_panel, 1.0, 0.0, HAMMER_SHAKE_DURATION)
	_hammer_tween.tween_interval(HAMMER_HOLD_DURATION)
	_hammer_tween.tween_property(_hammer_label, "modulate:a", 0.0, HAMMER_FADE_DURATION)
	_hammer_tween.tween_callback(_hammer_label.hide)

func _hide_hammer() -> void:
	_hammer_played = false
	turn_banner.hide_penalty()
	if _hammer_tween:
		_hammer_tween.kill()
		_hammer_tween = null
	if _hammer_label:
		_hammer_label.visible = false
	if _panel_shaken:
		_shake_score_panel(0.0)
		_panel_shaken = false

## Decale le panneau de score au hasard autour de sa place, d'au plus
## `strength` fois HAMMER_SHAKE_PIXELS (0 : a sa place).
func _shake_score_panel(strength: float) -> void:
	var offset := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * HAMMER_SHAKE_PIXELS * strength
	score_panel.position = _panel_rest + offset

func _pop_title() -> void:
	var label: Label = score_panel.target_label
	if _title_tween:
		_title_tween.kill()
	label.pivot_offset = label.size / 2.0
	label.scale = Vector2.ONE * TITLE_POP_SCALE
	_title_tween = create_tween()
	_title_tween.tween_property(label, "scale", Vector2.ONE, TITLE_POP_DURATION) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
