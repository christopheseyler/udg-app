class_name PlayerEditPanel
extends VBoxContainer

## Vue d'edition du nom d'un joueur. open() la prepare avec le nom courant ;
## name_confirmed est emis avec le nouveau nom (OK ou Entree), cancelled
## si l'utilisateur annule. Un nom vide ne peut pas etre valide.
## Le bouton base de donnees (database_requested) ouvre la base des joueurs
## inscrits.
##
## Avec la webcam (Webcam.enabled, issue #10), une photo (PlayerPhotoBox) a
## gauche : le cadre montre la photo du joueur inscrit sous ce nom, sinon
## l'apercu en direct, et Camera prend une photo apres un compte a rebours.
## A la validation, la photo va au joueur inscrit sous ce nom, inscrit dans
## la base au besoin ; un nom par defaut ("Player #n") doit d'abord etre
## remplace. Sans camera, la vue n'a pas de photo.

signal name_confirmed(new_name: String)
signal cancelled
signal database_requested

## Debut des noms donnes par defaut aux places (voir GamePlayers).
const DEFAULT_NAME_PREFIX := "Player #"

@onready var photo_box: PlayerPhotoBox = $Content/PhotoBox
@onready var name_edit: LineEdit = $Content/Form/NameRow/NameEdit
@onready var database_button: Button = $Content/Form/NameRow/DatabaseButton
@onready var hint_label: Label = $Content/Form/HintLabel
@onready var ok_button: Button = $Content/Form/Buttons/OkButton
@onready var cancel_button: Button = $Content/Form/Buttons/CancelButton

func _ready() -> void:
	name_edit.text_changed.connect(func(_text: String): _update_ok_button())
	name_edit.text_submitted.connect(func(_text: String): _confirm())
	ok_button.pressed.connect(_confirm)
	cancel_button.pressed.connect(func():
		photo_box.stop_camera()
		cancelled.emit())
	database_button.pressed.connect(func(): database_requested.emit())
	photo_box.photo_changed.connect(_update_ok_button)
	Webcam.settings_changed.connect(_refresh_photo_box)
	PressScale.attach(database_button)
	PressScale.attach(ok_button)
	PressScale.attach(cancel_button)
	_refresh_photo_box()

func open(current_name: String) -> void:
	name_edit.text = current_name
	# Photo du joueur inscrit sous ce nom, sinon apercu pour en prendre une.
	var id := PlayerDatabase.find_id(current_name.strip_edges())
	var photo: Texture2D = PlayerDatabase.get_photo(id) if not id.is_empty() else null
	_refresh_photo_box()
	photo_box.show_photo(photo, photo == null and PlayerPhotoBox.camera_available())
	_update_ok_button()
	name_edit.grab_focus()
	name_edit.select_all()

## Nom en cours de saisie (sans espaces en debut / fin).
func get_current_name() -> String:
	return name_edit.text.strip_edges()

## Reprend la saisie apres un passage par la base des joueurs.
func resume() -> void:
	name_edit.grab_focus()

## Photo seulement avec la webcam.
func _refresh_photo_box() -> void:
	var on := PlayerPhotoBox.camera_available()
	photo_box.visible = on
	hint_label.visible = on

func _confirm() -> void:
	var new_name := name_edit.text.strip_edges()
	if new_name.is_empty() or _needs_real_name(new_name):
		return
	photo_box.stop_camera()
	if photo_box.has_pending():
		var id := PlayerDatabase.find_id(new_name)
		if id.is_empty():
			id = PlayerDatabase.add_player(new_name)
		photo_box.save_pending(id)
	name_confirmed.emit(new_name)

## Une photo prise ne s'enregistre que sous un vrai nom.
func _needs_real_name(player_name: String) -> bool:
	return photo_box.has_pending() and player_name.begins_with(DEFAULT_NAME_PREFIX)

func _update_ok_button() -> void:
	var new_name := name_edit.text.strip_edges()
	var needs_name := _needs_real_name(new_name)
	ok_button.disabled = new_name.is_empty() or needs_name
	hint_label.text = "Enter your name to keep the photo." if needs_name else ""
