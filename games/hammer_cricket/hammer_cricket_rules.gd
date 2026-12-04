class_name HammerCricketRules
extends RefCounted

## Regles de Hammer Cricket (issue #8), sans affichage. Chaque joueur part de
## 0 ; la partie compte 8 rounds, et a chaque round tous les joueurs visent la
## meme cible : 20, 19, 18, 17, 16, 15, puis Bull et Bull. L'option Wild
## remplace le dernier round, ou les deux derniers, par une cible tiree au
## sort parmi 12 a 20 et le Bull, la meme pour tous (tiree au debut de la
## partie, devoilee au debut de son round).
##
## Une fleche valide rapporte la valeur du segment touche (le double 20 vaut
## 40, le bull 25 ou 50), multipliee par sa position dans la volee : x1, x2,
## x3 aux rounds 1 a 7, x1, x3, x5 au dernier. Une fleche ratee garde sa
## place dans la volee. Si aucune des 3 fleches n'est valide, une seule
## penalite "Hammer" de 3 fois la valeur de base de la cible (-60 au 20, -75
## au Bull) ; le score peut descendre sous zero.
##
## Variantes : Open, simples, doubles et triples comptent (les deux zones du
## Bull au Bull) ; Masters, seuls les triples comptent sur les numeros, et le
## seul centre (50) au Bull ; la penalite reste la meme.
##
## Le meilleur score gagne. Egalite en tete : un round de departage au Bull
## entre les joueurs a egalite (multiplicateurs du dernier round, meme
## validite, meme penalite), ou le meilleur score de ce round gagne ; s'ils
## sont encore a egalite, le meilleur MPR (marques par round, sur tous les
## rounds joues, departage compris) ; puis ils partagent la place. Une marque :
## simple = 1, double = 2, triple = 3, 25 = 1, bull = 2, sur les seules
## fleches valides. Les egalites hors de la tete partagent la place.

const VARIANTS := ["Open", "Masters"]
const WILD_OPTIONS := ["Off", "Last Round", "Last 2 Rounds"]
const ROUNDS := 8
## Cibles sans l'option Wild (DartHit.BULL pour le Bull).
const STANDARD_TARGETS: Array[int] = [20, 19, 18, 17, 16, 15, DartHit.BULL, DartHit.BULL]
## Cibles possibles d'un round Wild.
const WILD_POOL: Array[int] = [12, 13, 14, 15, 16, 17, 18, 19, 20, DartHit.BULL]
const MULTIPLIERS: Array[int] = [1, 2, 3]
const LAST_ROUND_MULTIPLIERS: Array[int] = [1, 3, 5]
const TIEBREAK_TARGET := DartHit.BULL
## Penalite Hammer, en multiples de la valeur de base de la cible.
const HAMMER_FACTOR := 3

## Etat d'une nouvelle partie : `names` dans l'ordre de passage, `variant`
## dans VARIANTS, `wild` dans WILD_OPTIONS ; `rng` tire les cibles Wild.
static func new_state(names: Array[String], variant: String, wild: String,
		rng: RandomNumberGenerator) -> Dictionary:
	var targets: Array[int] = STANDARD_TARGETS.duplicate()
	var wild_rounds: Array[bool] = []
	wild_rounds.resize(ROUNDS)
	wild_rounds.fill(false)
	for r in range(ROUNDS - maxi(WILD_OPTIONS.find(wild), 0), ROUNDS):
		targets[r] = WILD_POOL[rng.randi_range(0, WILD_POOL.size() - 1)]
		wild_rounds[r] = true
	var zeros: Array[int] = []
	zeros.resize(names.size())
	zeros.fill(0)
	var order: Array[int] = []
	for i in names.size():
		order.append(i)
	return {
		"names": names.duplicate(),
		"masters": variant == "Masters",
		"targets": targets,
		"wild": wild_rounds,
		"scores": zeros.duplicate(),
		# Marques des fleches valides de tous les rounds joues (MPR).
		"marks": zeros.duplicate(),
		"rounds_played": zeros.duplicate(),
		"hammers": zeros.duplicate(),
		# Round en cours, 1 a ROUNDS ; ROUNDS + 1 pendant le departage.
		"round": 1,
		# Joueurs du round en cours (tous, ou ceux a egalite au departage) et
		# rang de celui qui joue dans cette liste.
		"order": order,
		"turn": 0,
		"tiebreak": false,
		# Points du round de departage, par joueur : {joueur: points}.
		"tiebreak_scores": {},
		"over": false,
		"last_result": "",
	}

static func current_player(state: Dictionary) -> int:
	return state.order[state.turn]

static func is_last_round(state: Dictionary) -> bool:
	return state.round == ROUNDS

static func target(state: Dictionary) -> int:
	if state.tiebreak:
		return TIEBREAK_TARGET
	return state.targets[state.round - 1]

static func is_wild(state: Dictionary) -> bool:
	return not state.tiebreak and state.wild[state.round - 1]

## Multiplicateurs de position de la volee en cours.
static func multipliers(state: Dictionary) -> Array[int]:
	if state.tiebreak or is_last_round(state):
		return LAST_ROUND_MULTIPLIERS
	return MULTIPLIERS

## Vrai si `hit` compte sur la cible `target_value`.
static func is_valid(hit: DartHit, target_value: int, masters: bool) -> bool:
	if hit.is_miss() or hit.segment != target_value:
		return false
	if not masters:
		return true
	return hit.multiplier == 2 if target_value == DartHit.BULL else hit.is_triple()

## Points de la fleche `hit` lancee en position `index` (0 a 2) de la volee
## en cours, 0 si elle n'est pas valide.
static func dart_points(state: Dictionary, hit: DartHit, index: int) -> int:
	if not is_valid(hit, target(state), state.masters):
		return 0
	return hit.get_score() * multipliers(state)[index]

static func dart_marks(state: Dictionary, hit: DartHit) -> int:
	return hit.multiplier if is_valid(hit, target(state), state.masters) else 0

static func hammer_penalty(target_value: int) -> int:
	return HAMMER_FACTOR * target_value

static func valid_count(state: Dictionary, hits: Array[DartHit]) -> int:
	var count := 0
	for hit in hits:
		if is_valid(hit, target(state), state.masters):
			count += 1
	return count

## Points deja acquis par les fleches `hits` de la volee en cours, sans la
## penalite (decidee en fin de volee seulement).
static func volley_gain(state: Dictionary, hits: Array[DartHit]) -> int:
	var total := 0
	for i in hits.size():
		total += dart_points(state, hits[i], i)
	return total

## Resultat de la volee terminee `hits` (les fleches non lancees sont
## ratees) : ses points, ou la penalite Hammer (negative).
static func volley_result(state: Dictionary, hits: Array[DartHit]) -> int:
	if valid_count(state, hits) == 0:
		return -hammer_penalty(target(state))
	return volley_gain(state, hits)

## Applique la volee terminee `hits` du joueur en cours.
static func apply_volley(state: Dictionary, hits: Array[DartHit]) -> void:
	var player := current_player(state)
	var result := volley_result(state, hits)
	var marks := 0
	for hit in hits:
		marks += dart_marks(state, hit)
	state.marks[player] += marks
	state.rounds_played[player] += 1
	if result < 0:
		state.hammers[player] += 1
	if state.tiebreak:
		state.tiebreak_scores[player] = result
	else:
		state.scores[player] += result
	var who: String = state.names[player]
	if result < 0:
		state.last_result = "%s: HAMMER %d" % [who, result]
	else:
		state.last_result = "%s: +%d" % [who, result]
	if state.tiebreak:
		state.last_result = "Tiebreak · " + state.last_result

## Passe au joueur suivant, au round suivant, au departage ou a la fin de la
## partie (state.over).
static func advance(state: Dictionary) -> void:
	if state.over:
		return
	if state.turn < state.order.size() - 1:
		state.turn += 1
		return
	if state.tiebreak:
		state.over = true
		return
	if state.round < ROUNDS:
		state.round += 1
		state.turn = 0
		return
	# Fin du dernier round : la partie s'arrete la (le joueur et le round
	# restent valides pour l'affichage), sauf egalite en tete.
	var leaders := _leaders(state)
	if leaders.size() < 2:
		state.over = true
		return
	state.round += 1
	state.turn = 0
	state.tiebreak = true
	state.order = leaders
	state.tiebreak_scores = {}

## Joueurs au meilleur score, dans l'ordre de passage.
static func _leaders(state: Dictionary) -> Array[int]:
	var best: int = state.scores.max()
	var leaders: Array[int] = []
	for i in state.scores.size():
		if state.scores[i] == best:
			leaders.append(i)
	return leaders

## MPR (marques par round) du joueur `player` sur les rounds qu'il a joues.
static func mpr(state: Dictionary, player: int) -> float:
	var rounds: int = state.rounds_played[player]
	return float(state.marks[player]) / rounds if rounds > 0 else 0.0

## Classement final : entrees pour GameScreen.rank_standings(), a trier avec
## better().
static func standings_entries(state: Dictionary) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for i in state.names.size():
		var stats := "MPR %.2f" % mpr(state, i)
		var hammers: int = state.hammers[i]
		if hammers > 0:
			stats += " · %d hammer%s" % [hammers, "" if hammers == 1 else "s"]
		var in_tiebreak: bool = state.tiebreak_scores.has(i)
		var tiebreak: int = state.tiebreak_scores.get(i, 0)
		if in_tiebreak:
			stats = "Tiebreak %d · %s" % [tiebreak, stats]
		entries.append({"name": state.names[i], "score": state.scores[i], "stats": stats,
			"in_tiebreak": in_tiebreak, "tiebreak": tiebreak,
			"mpr": snappedf(mpr(state, i), 0.0001)})
	return entries

## Vrai si l'entree `a` est mieux classee que `b` : meilleur score ; entre
## joueurs du departage, meilleur score du departage, puis meilleur MPR.
static func better(a: Dictionary, b: Dictionary) -> bool:
	if a.score != b.score:
		return a.score > b.score
	if not a.in_tiebreak or not b.in_tiebreak:
		return false
	if a.tiebreak != b.tiebreak:
		return a.tiebreak > b.tiebreak
	return a.mpr > b.mpr

## Libelle d'une cible : "20", "Bull".
static func target_label(target_value: int) -> String:
	return "Bull" if target_value == DartHit.BULL else str(target_value)

static func copy(state: Dictionary) -> Dictionary:
	return state.duplicate(true)
