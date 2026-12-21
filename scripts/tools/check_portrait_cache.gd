extends SceneTree
const Portrait = preload("res://scripts/ui/unit_portrait.gd")
func _initialize(): call_deferred("check")
func check():
	Portrait.texture_cache.clear()
	var entry = preload("res://scripts/summon_catalog.gd").units()[0]
	var hidden := Portrait.new()
	hidden.setup(entry)
	root.add_child(hidden)
	hidden.hide()
	var before := Portrait.generated_count
	for i in 5: await process_frame
	assert(Portrait.generated_count == before)
	var visible := Portrait.new()
	visible.setup(entry)
	root.add_child(visible)
	visible.position = Vector2(100, 100)
	await process_frame
	await process_frame
	assert(Portrait.generated_count == before + 1)
	var second := Portrait.new()
	second.setup(entry)
	root.add_child(second)
	second.position = Vector2(200, 100)
	second._process(0.0)
	assert(Portrait.generated_count == before + 1)
	visible.free()
	# A real rendered texture is injected here because headless rendering has no pixels.
	var pixels := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	pixels.fill(Color.WHITE)
	var cached := ImageTexture.create_from_image(pixels)
	Portrait.texture_cache[entry.id] = cached
	second._process(0.0)
	assert(second.texture == cached)
	assert(second.get_child_count() == 0)
	assert(not second.is_processing())
	assert(Portrait.generated_count == before + 1)
	hidden.show()
	hidden._process(0.0)
	assert(hidden.texture == cached)
	print("PASS: hidden cards allocate no models, one render slot, cached reuse and no preview viewport on cache hit")
	hidden.queue_free()
	second.queue_free()
	quit()
