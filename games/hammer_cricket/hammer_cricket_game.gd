extends GameDefinition

## Hammer Cricket (voir l'issue #8). Regles dans HammerCricketRules.

## Regles affichees par le panneau Rules (syntaxe : voir MarkdownView).
const RULES := """
# Hammer Cricket
Everyone starts at **0** and aims at the **same target** in each round. Your 2nd and 3rd darts are worth more, and if all 3 miss, the **Hammer** falls.

## Targets
**8 rounds**: 20, 19, 18, 17, 16, 15, then **Bull** and **Bull**.

With *Wild*, the last round (or the last two) gets a target **drawn at random** among 12 to 20 and the Bull. It is revealed when the round starts, and it is the same for everyone.

## Scoring
1. Throw **3 darts** at the round's target.
2. Every dart that counts scores its value (double 20 = 40, triple 20 = 60, outer bull = 25, bull = 50) **times its place in the volley**:
  - rounds 1 to 7: **x1, x2, x3**;
  - last round: **x1, x3, x5**.
3. A missed dart keeps its place: miss, double 20, triple 20 scores 40 x 2 + 60 x 3 = **260**.
4. **Hammer**: if **none** of your 3 darts counts, you lose **3 times the target**, once: **-60** at the 20, **-75** at the Bull. Scores can go below zero.

## Variants
- **Open**: singles, doubles and triples count. At the Bull, both bull rings count.
- **Masters**: only **triples** count on the numbers, and only the **bull (50)** at the Bull. The Hammer is the same (-75 at the Bull).

## End of game
The **highest score** wins, even below zero: -10 beats -25.

**Tie at the top**: the tied players play one **tiebreak round at the Bull** (x1, x3, x5, same variant, Hammer included). The best score of this round wins; the game scores do not change.

Still tied: the best **MPR** wins. If the MPR is the same too, the players share the win.

## MPR
Marks per round, counted on **all the rounds played, the tiebreak included**, with the darts that count only: single = 1, double = 2, triple = 3; outer bull = 1, bull = 2.
"""

func _init() -> void:
	id = "hammer_cricket"
	name = "Hammer Cricket"
	rules = RULES
	logo_decoration = preload("res://games/hammer_cricket/hammer_cricket_logo.tscn")
	screen_scene = preload("res://games/hammer_cricket/hammer_cricket_screen.tscn")
	max_players = 8
	options = [
		{
			"id": "variant", "type": "enum", "name": "Variant",
			"items": HammerCricketRules.VARIANTS, "default": "Open",
			"info": "- **Open**: singles, doubles and triples of the target count. At the Bull, the outer bull (25) and the bull (50) count.\n- **Masters**: only the **triples** count on the numbers, and only the **bull (50)** at the Bull.\n\nIn both variants, missing with all 3 darts costs 3 times the target (-60 at the 20, -75 at the Bull).",
		},
		{
			"id": "wild", "type": "enum", "name": "Wild",
			"items": HammerCricketRules.WILD_OPTIONS, "default": "Off",
			"info": "**Off**: the last two rounds are played at the **Bull**.\n\n**Last Round** / **Last 2 Rounds**: the target of the last round, or of each of the last two rounds, is **drawn at random** among 12 to 20 and the Bull. It is revealed when the round starts, and it is the same for everyone.",
		},
	]
