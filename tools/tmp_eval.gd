var ps: PackedScene = load("res://scenes/Capitalist.tscn")
var inst = ps.instantiate()
var n = inst.get_child_count()
var names := []
for c in inst.get_children():
	names.append(c.name)
inst.free()
return {"child_count": n, "children": names, "resource_path": ps.resource_path}
