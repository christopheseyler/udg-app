class_name WebcamAimOverlay
extends Control

## Repere de visee dessine par-dessus un apercu de la webcam (page Camera des
## reglages) : lignes des tiers et croix au centre de l'image affichee, pour
## regler l'orientation et l'inclinaison de la camera.

const LINE_COLOR := Color(1, 1, 1, 0.45)
const CROSS_COLOR := Color(1, 0.78, 0.25, 0.95)

## Apercu dont l'image (KEEP_ASPECT_CENTERED) sert de cadre au repere.
@export var image: TextureRect

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

## Rectangle ou l'image est affichee (tout le controle sans image).
func image_rect() -> Rect2:
	var rect := Rect2(Vector2.ZERO, size)
	if image and image.texture:
		var texture_size := image.texture.get_size()
		if texture_size.x > 0.0 and texture_size.y > 0.0:
			var drawn := texture_size * minf(size.x / texture_size.x, size.y / texture_size.y)
			rect = Rect2((size - drawn) / 2.0, drawn)
	return rect

func _draw() -> void:
	var rect := image_rect()
	for i: int in [1, 2]:
		var x := rect.position.x + rect.size.x * i / 3.0
		var y := rect.position.y + rect.size.y * i / 3.0
		draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), LINE_COLOR, 2.0)
		draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), LINE_COLOR, 2.0)
	var center := rect.get_center()
	var arm := minf(rect.size.x, rect.size.y) * 0.06
	draw_line(center - Vector2(arm, 0), center + Vector2(arm, 0), CROSS_COLOR, 3.0)
	draw_line(center - Vector2(0, arm), center + Vector2(0, arm), CROSS_COLOR, 3.0)
