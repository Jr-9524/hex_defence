extends Label
## Floating text (+5g, -10, slowed...). Visual in scenes/fx_text.tscn.
var t := 0.9

func setup(text_value: String, color: Color) -> void:
	text = text_value
	add_theme_color_override("font_color", color)
	
func _process(delta: float) -> void:
	t -= delta
	position.y -= 28.0 * delta
	modulate.a = clampf(t / 0.9, 0.0, 1.0)
	if t <= 0.0:
		queue_free()
