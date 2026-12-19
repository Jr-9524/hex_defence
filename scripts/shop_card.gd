extends Button
## One shop card. Style/position this in scenes/shop_card.tscn;
## main.gd spawns copies and calls setup().

func setup(card_text: String, is_disabled: bool, is_selected: bool) -> void:
	text = card_text
	disabled = is_disabled
	modulate = Color(1.2, 1.1, 0.7) if is_selected else Color.WHITE
