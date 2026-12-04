class_name HammerCricketScorePanel
extends HeaderScorePanel

## Panneau de score de Hammer Cricket : le panneau a en-tete partage
## (HeaderScorePanel : cible du round, rappel de la penalite, resultat de la
## derniere volee, une ligne par joueur), avec sous l'en-tete une bande de
## trois cases, une par flechette de la volee en cours : son multiplicateur
## de position (x1, x2, x3, ou x1, x3, x5 au dernier round) et, une fois
## lancee, ce qu'elle a rapporte. La case de la prochaine flechette est
## eclairee (plaque active du kit UI), celles a venir sont estompees.
## set_volley() met la bande a jour ; set_volley_visible(false) la masque (fin
## de partie).

const MULTIPLIER_FONT_SIZE := 56
const DART_FONT_SIZE := 30
const CELL_MIN_WIDTH := 220.0
const CELL_PADDING_Y := 6.0
## Opacite des cases des flechettes pas encore lancees (hors la prochaine).
const PENDING_ALPHA := 0.45
const GOLD := Color(1, 0.78, 0.25)
const COUNTED_COLOR := Color(1, 0.86, 0.45)
const MISSED_COLOR := Color(1, 1, 1, 0.55)

@onready var volley: HBoxContainer = $Margin/Content/Volley

var _cells: Array[PanelContainer] = []
var _multiplier_labels: Array[Label] = []
var _dart_labels: Array[Label] = []
var _normal_style := _plate_style(ScoreRowPlates.NORMAL_TEXTURE)
var _active_style := _plate_style(ScoreRowPlates.ACTIVE_TEXTURE)

func _ready() -> void:
	for i in HammerCricketRules.MULTIPLIERS.size():
		var cell := PanelContainer.new()
		cell.custom_minimum_size.x = CELL_MIN_WIDTH
		volley.add_child(cell)
		var content := VBoxContainer.new()
		content.add_theme_constant_override("separation", 0)
		cell.add_child(content)
		var multiplier := _label(MULTIPLIER_FONT_SIZE)
		content.add_child(multiplier)
		var dart := _label(DART_FONT_SIZE)
		content.add_child(dart)
		_cells.append(cell)
		_multiplier_labels.append(multiplier)
		_dart_labels.append(dart)

## Volee en cours : `multipliers` de position, `darts` le texte de chaque
## flechette deja lancee (ex. "D20 +80", "Miss"), `counted` si elle compte, et
## `next` l'index de la prochaine flechette (-1 : volee terminee).
func set_volley(multipliers: Array[int], darts: Array[String], counted: Array[bool], next: int) -> void:
	for i in _cells.size():
		var thrown := i < darts.size()
		_multiplier_labels[i].text = "x%d" % multipliers[i]
		_dart_labels[i].text = darts[i] if thrown else " "
		var is_next := i == next
		_cells[i].add_theme_stylebox_override("panel", _active_style if is_next else _normal_style)
		_cells[i].modulate.a = 1.0 if thrown or is_next else PENDING_ALPHA
		_multiplier_labels[i].add_theme_color_override("font_color", GOLD if is_next else Color.WHITE)
		var dart_color := Color.WHITE
		if thrown:
			dart_color = COUNTED_COLOR if counted[i] else MISSED_COLOR
		_dart_labels[i].add_theme_color_override("font_color", dart_color)

func set_volley_visible(value: bool) -> void:
	volley.visible = value

func _label(font_size: int) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label

## Plaque du kit UI etiree en 9-slice (voir ScoreRowPlates), avec une marge
## interieure pour le texte.
static func _plate_style(texture: Texture2D) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = texture
	style.texture_margin_left = UiKit.PAD + 30
	style.texture_margin_right = UiKit.PAD + 30
	style.texture_margin_top = UiKit.PAD + 22
	style.texture_margin_bottom = UiKit.PAD + 22
	style.expand_margin_left = UiKit.PAD
	style.expand_margin_right = UiKit.PAD
	style.expand_margin_top = UiKit.PAD
	style.expand_margin_bottom = UiKit.PAD
	style.content_margin_left = 0.0
	style.content_margin_right = 0.0
	style.content_margin_top = CELL_PADDING_Y
	style.content_margin_bottom = CELL_PADDING_Y
	return style
