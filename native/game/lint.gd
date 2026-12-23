class_name SceneLint
## Shipped-scene lint: no primitive or placeholder mesh, no default material, no untextured surface.
## Particle sprites are effects, not surfaces; they are counted and reported, not failed.

static func check(root: Node) -> Dictionary:
	var bad: Array[String] = []
	var meshes := 0; var surfaces := 0; var vfx := 0
	for n in root.find_children("*", "", true, false):
		if n is CSGShape3D:
			bad.append("CSG placeholder: %s" % n.get_path())
		elif n is GPUParticles3D or n is CPUParticles3D:
			vfx += 1
		elif n is MeshInstance3D:
			meshes += 1
			var mesh: Mesh = n.mesh
			if mesh == null:
				bad.append("empty mesh: %s" % n.get_path()); continue
			if mesh is PrimitiveMesh:
				bad.append("primitive mesh %s: %s" % [mesh.get_class(), n.get_path()]); continue
			for i in mesh.get_surface_count():
				surfaces += 1
				var m: Material = n.get_active_material(i)
				if m == null:
					bad.append("default material: %s surface %d" % [n.get_path(), i])
				elif m is ShaderMaterial:
					if m.shader == null: bad.append("shader missing: %s surface %d" % [n.get_path(), i])
				elif m is BaseMaterial3D:
					if m.albedo_texture == null and m.emission_texture == null: bad.append("untextured surface: %s surface %d" % [n.get_path(), i])
				else:
					bad.append("unknown material type: %s surface %d" % [n.get_path(), i])
	return {"bad": bad, "meshes": meshes, "surfaces": surfaces, "vfx": vfx}
