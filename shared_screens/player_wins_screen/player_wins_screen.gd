class_name PlayerWinsScreen
extends Control

## Ecran partage affiche quand un joueur (ou plusieurs ex aequo) termine la
## partie a une place donnee : son nom accompagne de la coupe de son rang
## (#1, #2, #3), ou d'un simple texte "Rank #x" au-dela. show_rank()
## l'affiche ; continue_pressed est emis quand le joueur le ferme (voir
## GameScreen.announce_rank pour la suite : reprise de la partie ou ecran de
## classement).
##
## play_replay() rejoue derriere l'annonce du gagnant l'enregistrement de la
## webcam autour du jet gagnant (issue #10) : de CLIP_BEFORE_MS avant le jet a
## CLIP_AFTER_MS apres, en boucle (WebcamClipPlayer). Sans camera, ou sans
## images enregistrees, l'ecran reste tel quel.

signal continue_pressed

## Coupes des trois premieres places, dans l'ordre des rangs.
const CUP_TEXTURES: Array[Texture2D] = [
	preload("res://assets/game_screen/ranking/cup_1.png"),
	preload("res://assets/game_screen/ranking/cup_2.png"),
	preload("res://assets/game_screen/ranking/cup_3.png"),
]

## Extrait rejoue : de CLIP_BEFORE_MS avant le jet gagnant a CLIP_AFTER_MS
## apres.
const CLIP_BEFORE_MS := 8000
const CLIP_AFTER_MS := 2000
## Attente maximale de la fin de l'extrait (images apres le jet).
const CLIP_WAIT_MAX_MS := 3000
const CLIP_POLL_S := 0.1
## Marge sous Webcam.RING_SECONDS : un jet plus ancien n'est plus enregistre,
## les dernieres secondes sont rejouees a la place.
const HIT_AGE_MARGIN_S := 3.0

@onready var winner_label: Label = $Center/Content/WinnerLabel
@onready var cup: TextureRect = $Center/Content/Cup
@onready var rank_label: Label = $Center/Content/RankLabel
@onready var continue_button: Button = $Center/Content/ContinueButton
@onready var clip_player: WebcamClipPlayer = $ClipPlayer

## Change a chaque affichage / masquage : une attente d'extrait d'une annonce
## precedente ne fait plus rien.
var _replay_serial := 0

func _ready() -> void:
	visible = false
	continue_button.pressed.connect(func(): continue_pressed.emit())

## Affiche player_names (plusieurs noms = ex aequo) a la place rank (1 = le
## gagnant).
func show_rank(player_names: Array[String], rank: int) -> void:
	var names := " & ".join(player_names)
	winner_label.text = "%s wins!" % names if rank == 1 else names
	var has_cup := rank >= 1 and rank <= CUP_TEXTURES.size()
	cup.visible = has_cup
	rank_label.visible = not has_cup
	if has_cup:
		cup.texture = CUP_TEXTURES[rank - 1]
	else:
		rank_label.text = "Rank #%d" % rank
	_stop_replay()
	visible = true

func hide_screen() -> void:
	_stop_replay()
	visible = false

## Rejoue l'extrait de la webcam autour du jet `hit_msec`
## (Webcam.last_hit_msec ; 0 ou trop ancien : les dernieres secondes). A
## appeler apres show_rank(). Attend au plus CLIP_WAIT_MAX_MS que les images
## qui suivent le jet soient enregistrees.
func play_replay(hit_msec: int) -> void:
	_stop_replay()
	var now := Time.get_ticks_msec()
	var end_msec := now
	var max_age_msec := int((Webcam.RING_SECONDS - HIT_AGE_MARGIN_S) * 1000.0)
	if hit_msec > 0 and now - hit_msec <= max_age_msec:
		end_msec = hit_msec + CLIP_AFTER_MS
	_wait_for_clip(_replay_serial, end_msec, now)

func _stop_replay() -> void:
	_replay_serial += 1
	clip_player.stop()

func _wait_for_clip(serial: int, end_msec: int, started_msec: int) -> void:
	if serial != _replay_serial or not visible:
		return
	var newest := Webcam.newest_frame_msec()
	if newest <= 0:
		# Camera eteinte ou sans image.
		return
	if newest < end_msec and Time.get_ticks_msec() - started_msec < CLIP_WAIT_MAX_MS:
		# Connexion plutot qu'await : deconnectee si l'ecran est libere.
		get_tree().create_timer(CLIP_POLL_S).timeout.connect(
				_wait_for_clip.bind(serial, end_msec, started_msec))
		return
	var to_msec := mini(end_msec, newest)
	clip_player.play(Webcam.get_clip(to_msec - CLIP_BEFORE_MS - CLIP_AFTER_MS, to_msec))
