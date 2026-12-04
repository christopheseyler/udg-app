class_name WebcamBackend
extends Node

## Base des facons de lire la camera (voir l'autoload Webcam) : un backend
## ouvre la camera dans start_capture(), pousse chaque image JPEG dans le
## tampon commun (Webcam.push_frame), signale son etat
## (Webcam.report_status / report_device) et fournit l'apercu et la derniere
## image. Tous ses appels a Webcam portent `session` : ceux d'une capture
## arretee sont ignores.

## Numero de la capture, donne par Webcam avant start_capture().
var session := 0

## Ouvre la camera (ou commence a la chercher).
func start_capture() -> void:
	pass

## Ferme la camera et attend la fin de ses threads et taches.
func stop_capture() -> void:
	pass

## Un utilisateur affiche l'apercu (decodage a faire) ou plus aucun.
func set_preview(_on: bool) -> void:
	pass

func get_preview_texture() -> Texture2D:
	return null

## Derniere image recue, telle que la camera l'envoie (a l'envers), ou null.
func latest_image() -> Image:
	return null

## PID du processus d'aide (v4l2-ctl), pour les mesures ; -1 sans processus.
func get_helper_pid() -> int:
	return -1
