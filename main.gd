extends Node3D

const LAT0 = 15.4620
const LON0 = 45.3250

const PLACES = [
	["وسط مأرب (تقريبي)", 15.4620, 45.3250],
	["مدينة مأرب القديمة", 15.42688, 45.33523],
	["عرش بلقيس", 15.40321, 45.34312],
	["معبد أوام", 15.40442, 45.35584],
	["سد مأرب القديم", 15.40450, 45.26978],
	["سد الجفينة", 15.41999, 45.28369],
	["سد مأرب", 15.39639, 45.24361],
]

const CARS = [
	["شاص", 1800.0, 2800.0, 2.6],
	["كامري", 1500.0, 2400.0, 2.8],
	["رياضية", 1300.0, 3200.0, 2.2]
]

const COLORS = [
	Color.WHITE,
	Color(0.8, 0.1, 0.1),
	Color(0.05, 0.05, 0.05),
	Color(0.1, 0.3, 0.8),
	Color(0.75, 0.65, 0.45)
]

const CAMS = [
	Vector3(0, 3, -8),
	Vector3(0, 2.2, -5.5),
	Vector3(0, 7, -17),
	Vector3(0.4, 1.35, 0.1),
	Vector3(0, 1.0, 2.3)
]

const BUTTONS = {
	"cam": "كاميرا",
	"car": "السيارة",
	"color": "اللون",
	"lights": "الأنوار",
	"engine": "المحرك",
	"horn": "بوق",
	"night": "ليل/نهار",
	"reset": "إعادة",
	"exit": "نزول/ركوب"
}

var car: VehicleBody3D
var wheels = []
var smoke = []
var lamps = []
var paint = StandardMaterial3D.new()
var cam = Camera3D.new()
var sun = DirectionalLight3D.new()
var env = Environment.new()
var hud = Control.new()
var roads = []
var man: CharacterBody3D
var targets = []
var score = 0
var temp = Node3D.new()
var fingers = {}
var sounds = {}
var car_i = 0
var color_i = 0
var cam_i = 0
var day = 0.3
var engine_on = true
var big_map = false
var dest = -1
var status = "جاري تحميل طرق مأرب من OpenStreetMap..."


func mat(c):
	var m = StandardMaterial3D.new()
	m.albedo_color = c
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func geo(lat, lon):
	return Vector3(
		(lon - LON0) * 111320.0 * cos(deg_to_rad(LAT0)),
		0,
		-(lat - LAT0) * 110574.0
	)


func box(parent, size, pos, material):
	var m = MeshInstance3D.new()
	m.mesh = BoxMesh.new()
	m.mesh.size = size
	m.position = pos
	m.material_override = material
	parent.add_child(m)
	return m


func solid(size, pos, material, parent = self):
	var b = StaticBody3D.new()
	b.position = pos

	var s = CollisionShape3D.new()
	s.shape = BoxShape3D.new()
	s.shape.size = size
	b.add_child(s)

	box(b, size, Vector3.ZERO, material).visibility_range_end = 900
	parent.add_child(b)


func _ready():
	var we = WorldEnvironment.new()

	env.background_mode = Environment.BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.75, 0.7)

	we.environment = env
	add_child(we)

	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 80
	add_child(sun)

	var ground = StaticBody3D.new()
	var shape = CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(shape)

	var plane = MeshInstance3D.new()
	plane.mesh = PlaneMesh.new()
	plane.mesh.size = Vector2(40000, 40000)
	plane.material_override = mat(Color(0.76, 0.62, 0.42))
	plane.position.y = -0.02
	ground.add_child(plane)

	add_child(ground)

	for p in PLACES.slice(1):
		landmark(p)

	cam.far = 6000
	add_child(cam)

	sounds = {
		"engine": sound(55, 0.15),
		"skid": sound(900, 0.8),
		"horn": sound(420, 0.0),
		"shot": sound(90, 1.0)
	}

	sounds.shot.stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	sounds.shot.stream.data = sounds.shot.stream.data.slice(0, 5000)

	spawn_car(Vector3(0, 1, 0), 0.0)

	var layer = CanvasLayer.new()
	add_child(layer)

	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.draw.connect(draw_hud)
	layer.add_child(hud)

	add_child(temp)

	offline_streets()
	load_map()


func offline_streets():
	for i in range(-4, 5):
		road(temp, [
			Vector3(i * 120, 0, -500),
			Vector3(i * 120, 0, 500)
		], 6.0)

		road(temp, [
			Vector3(-500, 0, i * 120),
			Vector3(500, 0, i * 120)
		], 6.0)

	for p in PLACES.slice(1):
		road(temp, [
			Vector3.ZERO,
			geo(p[1], p[2])
		], 7.0)

	var wall = mat(Color(0.72, 0.55, 0.4))

	for i in range(-3, 3):
		for j in range(-3, 3):
			var h = 5.0 + posmod(i + j, 3) * 3.0
			var at = Vector3(i * 120 + 35, h / 2, j * 120 + 35)

			if roads.slice(18).all(
				func(r):
					return Geometry2D.get_closest_point_to_segment(
						Vector2(at.x, at.z),
						r[0],
						r[1]
					).distance_to(Vector2(at.x, at.z)) > 30
			):
				solid(Vector3(30, h, 30), at, wall, temp)


func road(parent, pts, half, material = null):
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var flat = PackedVector2Array()

	for i in pts.size():
		flat.append(Vector2(pts[i].x, pts[i].z))

		if i == 0:
			continue

		var a = pts[i - 1] - pts[0]
		var b = pts[i] - pts[0]
		var dir = (b - a).normalized()
		var s = Vector3(-dir.z, 0, dir.x) * half

		for v in [
			a + s - dir,
			a - s - dir,
			b + s + dir,
			b + s + dir,
			a - s - dir,
			b - s + dir
		]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)

	var m = MeshInstance3D.new()
	m.mesh = st.commit()
	m.position = pts[0] + Vector3(0, 0.02 + half * 0.003, 0)
	m.material_override = material if material else mat(Color(0.18, 0.18, 0.2))
	m.visibility_range_end = 20000
	parent.add_child(m)

	roads.append(flat)


func landmark(p):
	var pos = geo(p[1], p[2])
	var stone = mat(Color(0.65, 0.5, 0.35))

	if "سد" in p[0]:
		solid(Vector3(8, 14, 120), pos + Vector3(30, 7, 0), stone)
	else:
		for i in 6:
			solid(
				Vector3(1.5, 12, 1.5),
				pos + Vector3(20 + i * 4, 6, 20),
				stone
			)

	var l = Label3D.new()
	l.text = p[0]
	l.font_size = 200
	l.pixel_size = 0.03
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = pos + Vector3(20, 22, 20)
	add_child(l)


func sound(freq, noise):
	var rate = 22050
	var data = PackedByteArray()
	data.resize(rate * 2)

	for i in rate:
		var t = fmod(i * freq / float(rate), 1.0)
		var v = lerp(t * 2.0 - 1.0, randf_range(-1, 1), noise)
		data.encode_s16(i * 2, int(v * 6000))

	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = rate

	var a = AudioStreamPlayer.new()
	a.stream = w
	add_child(a)

	return a


func spawn_car(pos, yaw):
	if man:
		man.queue_free()
		man = null

	if car:
		car.queue_free()

	wheels = []
	smoke = []
	lamps = []

	var d = CARS[car_i]

	car = VehicleBody3D.new()
	car.mass = d[1]
	car.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	car.center_of_mass = Vector3(0, -0.1, 0)
	car.position = pos
	car.rotation.y = yaw

	var col = CollisionShape3D.new()
	col.shape = BoxShape3D.new()
	col.shape.size = Vector3(1.8, 0.6, 4.2)
	col.position.y = 0.45
	car.add_child(col)

	paint.albedo_color = COLORS[color_i]
	paint.metallic = 0.5
	paint.roughness = 0.3

	if car_i == 0:
		shas()
	else:
		var sport = car_i == 2

		box(
			car,
			Vector3(1.9, 0.5 if sport else 0.65, 4.3),
			Vector3(0, 0.4, 0),
			paint
		)

		box(car, Vector3(1.75, 0.55, 2.0), Vector3(0, 0.95, -0.2), mat(Color(0.1, 0.15, 0.2)))
		box(car, Vector3(1.78, 0.08, 1.3), Vector3(0, 1.25, -0.2), paint)

	for sx in [-0.65, 0.65]:
		box(car, Vector3(0.35, 0.18, 0.05), Vector3(sx, 0.5, 2.17), mat(Color(1, 1, 0.8)))
		box(car, Vector3(0.35, 0.18, 0.05), Vector3(sx, 0.5, -2.17), mat(Color(0.9, 0, 0)))

		var s = SpotLight3D.new()
		s.position = Vector3(sx, 0.6, 2.2)
		s.rotation = Vector3(-0.08, PI, 0)
		s.spot_range = 45
		s.light_energy = 4
		s.visible = false

		car.add_child(s)
		lamps.append(s)

	for z in [1.45, -1.45]:
		for x in [-0.95, 0.95]:
			var w = VehicleWheel3D.new()
			w.position = Vector3(x, 0.25, z)
			w.use_as_steering = z > 0
			w.use_as_traction = z < 0
			w.wheel_radius = 0.42
			w.wheel_rest_length = 0.2
			w.suspension_travel = 0.25
			w.suspension_stiffness = 35
			w.suspension_max_force = 25000
			w.damping_compression = 4
			w.damping_relaxation = 5
			w.wheel_friction_slip = 3.2 if z > 0 else d[3]
			w.wheel_roll_influence = 0.2

			for part in [
				[0.42, 0.32, Color(0.05, 0.05, 0.05)],
				[0.24, 0.34, Color(0.7, 0.7, 0.75)]
			]:
				var m = MeshInstance3D.new()
				var c = CylinderMesh.new()
				c.top_radius = part[0]
				c.bottom_radius = part[0]
				c.height = part[1]
				c.radial_segments = 12
				m.mesh = c
				m.rotation.z = PI / 2
				m.material_override = mat(part[2])
				w.add_child(m)

			box(w, Vector3(0.36, 0.4, 0.07), Vector3.ZERO, mat(Color(0.3, 0.3, 0.3)))

			car.add_child(w)
			wheels.append(w)

			if z < 0:
				var p = CPUParticles3D.new()
				p.position = Vector3(x, -0.1, z)
				p.mesh = SphereMesh.new()
				p.mesh.radius = 0.25
				p.mesh.height = 0.5
				p.mesh.material = mat(Color(0.85, 0.82, 0.78, 0.35))
				p.mesh.material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				p.local_coords = false
				p.gravity = Vector3(0, 1.5, 0)
				p.amount = 25
				p.scale_amount_max = 2.5
				p.emitting = false

				car.add_child(p)
				smoke.append(p)

	add_child(car)


func shas():
	var black = mat(Color(0.06, 0.06, 0.06))
	var glass = mat(Color(0.1, 0.18, 0.25))

	for part in [
		[Vector3(1.7, 0.25, 4.6), Vector3(0, 0.3, -0.1), black],
		[Vector3(1.8, 0.55, 1.5), Vector3(0, 0.7, 1.45), paint],
		[Vector3(1.9, 0.6, 1.35), Vector3(0, 0.72, 0.05), paint],
		[Vector3(1.82, 0.55, 1.2), Vector3(0, 1.29, 0.0), glass],
		[Vector3(1.9, 0.12, 1.4), Vector3(0, 1.62, 0.0), paint],
		[Vector3(1.9, 0.12, 1.7), Vector3(0, 0.55, -1.55), paint],
		[Vector3(0.1, 0.45, 1.7), Vector3(0.9, 0.82, -1.55), paint],
		[Vector3(0.1, 0.45, 1.7), Vector3(-0.9, 0.82, -1.55), paint],
		[Vector3(1.9, 0.45, 0.1), Vector3(0, 0.82, -2.4), paint],
		[Vector3(1.1, 0.3, 0.06), Vector3(0, 0.73, 2.21), black],
		[Vector3(1.95, 0.22, 0.2), Vector3(0, 0.42, 2.28), black],
		[Vector3(0.08, 0.5, 0.08), Vector3(0.45, 0.7, 2.38), black],
		[Vector3(0.08, 0.5, 0.08), Vector3(-0.45, 0.7, 2.38), black],
		[Vector3(1.1, 0.08, 0.08), Vector3(0, 0.92, 2.38), black],
		[Vector3(0.12, 0.9, 0.12), Vector3(-0.98, 1.3, 0.68), black],
		[Vector3(0.12, 0.3, 0.2), Vector3(1.08, 1.15, 0.6), black],
		[Vector3(0.12, 0.3, 0.2), Vector3(-1.08, 1.15, 0.6), black],
		[Vector3(0.18, 0.12, 1.5), Vector3(0.98, 0.95, 1.45), black],
		[Vector3(0.18, 0.12, 1.5), Vector3(-0.98, 0.95, 1.45), black]
	]:
		box(car, part[0], part[1], part[2])


func actor():
	return man if man else car


func exit_or_enter():
	if man:
		if man.position.distance_to(car.position) < 5:
			man.queue_free()
			man = null
		return

	if car.linear_velocity.length() > 2:
		return

	man = CharacterBody3D.new()

	var col = CollisionShape3D.new()
	col.shape = CapsuleShape3D.new()
	col.shape.radius = 0.35
	col.shape.height = 1.8
	col.position.y = 0.9
	man.add_child(col)

	var white = mat(Color(0.92, 0.92, 0.88))
	var dark = mat(Color(0.12, 0.1, 0.1))
	var skin = mat(Color(0.7, 0.5, 0.35))

	box(man, Vector3(0.6, 0.9, 0.35), Vector3(0, 1.05, 0), white)
	box(man, Vector3(0.22, 0.6, 0.25), Vector3(0.16, 0.3, 0), dark)
	box(man, Vector3(0.22, 0.6, 0.25), Vector3(-0.16, 0.3, 0), dark)
	box(man, Vector3(0.32, 0.32, 0.32), Vector3(0, 1.68, 0), skin)
	box(man, Vector3(0.38, 0.14, 0.38), Vector3(0, 1.9, 0), mat(Color(0.6, 0.1, 0.1)))
	box(man, Vector3(0.14, 0.14, 0.6), Vector3(-0.4, 1.25, 0.35), skin)
	box(man, Vector3(0.09, 0.14, 0.35), Vector3(-0.4, 1.32, 0.75), dark)

	var side = car.global_basis.x * 2.2
	man.position = Vector3(car.position.x + side.x, 0.1, car.position.z + side.z)
	man.rotation.y = car.rotation.y

	add_child(man)

	targets = targets.filter(func(t): return is_instance_valid(t))

	if targets.is_empty():
		spawn_targets()


func spawn_targets():
	for i in 5:
		var t = StaticBody3D.new()

		var col = CollisionShape3D.new()
		col.shape = BoxShape3D.new()
		col.shape.size = Vector3(0.8, 1.8, 0.8)
		t.add_child(col)

		box(t, col.shape.size, Vector3.ZERO, mat(Color(0.9, 0.3, 0.05)))

		t.position = man.position + man.basis.z * (12 + i % 2 * 4) + man.basis.x * (i - 2) * 2.0 + Vector3(0, 0.9, 0)

		add_child(t)
		targets.append(t)


func shoot():
	sounds.shot.play()

	var from = man.position + Vector3(0, 1.3, 0)
	var dir = man.basis.z

	var q = PhysicsRayQueryParameters3D.create(
		from,
		from + dir * 80,
		0xFFFFFFFF,
		[man.get_rid()]
	)

	var hit = get_world_3d().direct_space_state.intersect_ray(q)
	var end = hit.position if hit else from + dir * 80

	var tracer = box(
		self,
		Vector3(0.03, 0.03, from.distance_to(end)),
		(from + end) / 2,
		mat(Color(1, 0.9, 0.3))
	)

	tracer.rotation.y = man.rotation.y
	get_tree().create_timer(0.08).timeout.connect(tracer.queue_free)

	if hit and hit.collider in targets:
		targets.erase(hit.collider)
		hit.collider.queue_free()
		score += 1


# دالة تحميل خريطة مأرب - تم تصحيحها
func load_map():
	if FileAccess.file_exists("user://osm.json"):
		build(FileAccess.get_file_as_string("user://osm.json"))
		return

	var http = HTTPRequest.new()
	add_child(http)
	http.timeout = 90

	http.request_completed.connect(func(result, code, _h, body):
		if result == HTTPRequest.RESULT_SUCCESS and code == 200:
			var map_text = body.get_string_from_utf8()

			if build(map_text):
				FileAccess.open(
					"user://osm.json",
					FileAccess.WRITE
				).store_string(map_text)
		else:
			status = "شوارع تقريبية: تعذر تحميل الخريطة الحقيقية"
	)

	var at = "%f,%f" % [LAT0, LON0]

	var q = '[out:json][timeout:60];(way["highway"~"motorway|trunk|primary|secondary|tertiary|track"](15.37,45.22,15.50,45.38);way["highway"](around:2500,%s);way["building"](around:800,%s););out geom;' % [at, at]

	http.request(
		"https://overpass-api.de/api/interpreter",
		[
			"Content-Type: application/x-www-form-urlencoded",
			"User-Agent: MarebDrift/0.1"
		],
		HTTPClient.METHOD_POST,
		"data=" + q.uri_encode()
	)


func build(text):
	var json = JSON.parse_string(text)

	if json == null or not json.has("elements") or json.elements.is_empty():
		status = "لم تصل بيانات خريطة"
		return false

	temp.queue_free()
	roads.clear()

	var asphalt = mat(Color(0.18, 0.18, 0.2))
	var dirt = mat(Color(0.55, 0.42, 0.28))
	var house = mat(Color(0.72, 0.55, 0.4))

	var best = INF
	var spawn = Vector3.ZERO
	var yaw = 0.0

	for e in json.elements:
		if not e.has("geometry"):
			continue

		var pts = []

		for g in e.geometry:
			pts.append(geo(g.lat, g.lon))

		var tags = e.get("tags", {})

		if tags.has("building"):
			var bb = AABB(pts[0], Vector3.ZERO)

			for p in pts:
				bb = bb.expand(p)

			var h = 4.0 + (int(e.id) % 3) * 3.0

			solid(
				Vector3(bb.size.x * 0.8, h, bb.size.z * 0.8),
				bb.get_center() + Vector3(0, h / 2, 0),
				house
			)

			continue

		var kind = tags.get("highway", "")

		if kind in ["footway", "path", "steps"] or pts.size() < 2:
			continue

		var half = 6.0 if kind in ["trunk", "primary", "motorway"] else 3.5

		for i in pts.size():
			if pts[i].length() < best:
				best = pts[i].length()
				spawn = pts[i]

				var n = pts[i + 1] - pts[i] if i + 1 < pts.size() else pts[i] - pts[i - 1]
				yaw = atan2(n.x, n.z)

		road(self, pts, half, dirt if kind == "track" else asphalt)

	spawn_car(spawn + Vector3(0, 1, 0), yaw)
	status = ""

	return true


func rects():
	var s = hud.size

	var r = {
		"left": Rect2(30, s.y - 190, 150, 150),
		"right": Rect2(200, s.y - 190, 150, 150),
		"gas": Rect2(s.x - 180, s.y - 230, 150, 190),
		"brake": Rect2(s.x - 345, s.y - 170, 145, 130),
		"hand": Rect2(s.x - 180, s.y - 370, 150, 120),
		"back": Rect2(s.x - 345, s.y - 300, 145, 110),
		"map": Rect2(s.x - 260, 10, 250, 200)
	}

	var i = 0

	for k in BUTTONS:
		r[k] = Rect2(10 + i * 112, 10, 104, 70)
		i += 1

	if big_map:
		r = {
			"map": Rect2(60, 40, s.x - 120, s.y - 80)
		}

	return r


func map_point(p, r):
	if big_map:
		var k = r.size.y / 18000.0
		return r.get_center() + (p - Vector2(1500, 3800)) * k

	return r.get_center() + (p - Vector2(car.position.x, car.position.z)) * 0.25


func draw_hud():
	var font = ThemeDB.fallback_font
	var r = rects()
	var m = r.map

	hud.draw_rect(m, Color(0, 0, 0, 0.6))

	for line in roads:
		for i in range(1, line.size()):
			var a = map_point(line[i - 1], m)
			var b = map_point(line[i], m)

			if m.has_point(a) and m.has_point(b):
				hud.draw_line(a, b, Color.GRAY, 1.5)

	for i in PLACES.size():
		var w = geo(PLACES[i][1], PLACES[i][2])
		var p = map_point(Vector2(w.x, w.z), m)

		if m.has_point(p):
			hud.draw_circle(
				p,
				6,
				Color.RED if i == dest else Color.GOLD
			)

			if big_map:
				hud.draw_string(
					font,
					p + Vector2(8, 4),
					PLACES[i][0],
					HORIZONTAL_ALIGNMENT_LEFT,
					-1,
					18
				)

	var me = map_point(
		Vector2(car.position.x, car.position.z),
		m
	)

	var f = Vector2(
		car.global_basis.z.x,
		car.global_basis.z.z
	).normalized()

	hud.draw_line(me, me + f * 16, Color.CYAN, 5)
	hud.draw_circle(me, 5, Color.CYAN)

	if big_map:
		hud.draw_string(
			font,
			m.position + Vector2(10, 24),
			"اضغط على معلم لتحديد الوجهة، أو خارجه للإغلاق",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			20
		)
		return

	var labels = {
		"left": "◀",
		"right": "▶",
		"gas": "بنزين",
		"brake": "فرامل",
		"hand": "فرامل يد",
		"back": "رجوع"
	}

	labels.merge(BUTTONS)

	if man:
		labels.merge({
			"gas": "للأمام",
			"back": "للخلف",
			"hand": "إطلاق",
			"brake": "-"
		}, true)

	for k in labels:
		hud.draw_rect(
			r[k],
			Color(1, 1, 1, 0.45 if k in fingers.values() else 0.18)
		)

		hud.draw_string(
			font,
			Vector2(r[k].position.x, r[k].get_center().y + 8),
			labels[k],
			HORIZONTAL_ALIGNMENT_CENTER,
			r[k].size.x,
			22
		)

	var info = "%s  |  %d كم/س" % [
		CARS[car_i][0],
		car.linear_velocity.length() * 3.6
	]

	if man:
		info = "مسدس  |  الأهداف المصابة: %d" % score

	if dest >= 0:
		var w = geo(PLACES[dest][1], PLACES[dest][2])
		info += "  |  %s: %.1f كم" % [
			PLACES[dest][0],
			car.position.distance_to(w) / 1000.0
		]

	hud.draw_string(
		font,
		Vector2(20, 120),
		info,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		28
	)

	hud.draw_string(
		font,
		Vector2(20, 155),
		status,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		22
	)

	hud.draw_string(
		font,
		Vector2(hud.size.x / 2 - 110, hud.size.y - 12),
		"© OpenStreetMap contributors",
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		14
	)


func _input(event):
	if event is InputEventScreenTouch:
		if not event.pressed:
			fingers.erase(event.index)
			return

		var r = rects()

		for k in r:
			if r[k].has_point(event.position):
				fingers[event.index] = k
				press(k, event.position)

	elif event is InputEventScreenDrag and fingers.get(event.index) in ["left", "right"]:
		for k in ["left", "right"]:
			if rects().get(k, Rect2()).has_point(event.position):
				fingers[event.index] = k


func press(k, pos):
	if man and k in ["car", "reset", "engine", "lights", "cam"]:
		return

	if k == "exit":
		exit_or_enter()

	elif man and k == "hand":
		shoot()

	elif k == "map":
		if big_map:
			var m = rects().map

			for i in PLACES.size():
				var w = geo(PLACES[i][1], PLACES[i][2])

				if map_point(Vector2(w.x, w.z), m).distance_to(pos) < 30:
					dest = i

		big_map = not big_map
		fingers.clear()

	elif k == "cam":
		cam_i = (cam_i + 1) % CAMS.size()

	elif k == "car":
		car_i = (car_i + 1) % CARS.size()
		spawn_car(car.position + Vector3(0, 0.5, 0), car.rotation.y)

	elif k == "color":
		color_i = (color_i + 1) % COLORS.size()
		paint.albedo_color = COLORS[color_i]

	elif k == "lights":
		for l in lamps:
			l.visible = not l.visible

	elif k == "engine":
		engine_on = not engine_on

	elif k == "night":
		day = fmod(day + 0.25, 1.0)

	elif k == "reset":
		spawn_car(car.position + Vector3(0, 1.5, 0), car.rotation.y)


func _physics_process(delta):
	var held = fingers.values()
	var speed = car.linear_velocity.length()

	var steer = float("left" in held) - float("right" in held)

	if man:
		man.rotation.y += steer * delta * 2.2

		var walk = float("gas" in held) - float("back" in held) * 0.6

		man.velocity = (
			man.basis.z * walk * 5.0
			+ Vector3(0, man.velocity.y - 9.8 * delta, 0)
		)

		man.move_and_slide()
		car.engine_force = 0
		car.brake = 60

		for p in smoke:
			p.emitting = false

		for n in ["engine", "skid", "horn"]:
			toggle(n, false)

		return

	car.brake = 0

	car.steering = move_toward(
		car.steering,
		steer * lerp(0.6, 0.25, clamp(speed / 40.0, 0, 1)),
		delta * 2.0
	)

	var force = 0.0

	if engine_on:
		if "gas" in held and speed < 55:
			force = CARS[car_i][2]

		if "back" in held and speed < 15:
			force = -CARS[car_i][2] * 0.6

	car.engine_force = force

	var hand = "hand" in held
	var slide = abs(car.linear_velocity.dot(car.global_basis.x))

	for i in wheels.size():
		var rear = i >= 2

		wheels[i].brake = (
			45.0 if "brake" in held
			else (18.0 if hand and rear else 0.0)
		)

		if rear:
			wheels[i].wheel_friction_slip = (
				1.0 if hand else CARS[car_i][3]
			)

	var drifting = slide > 3.5 and wheels[2].is_in_contact()

	for p in smoke:
		p.emitting = drifting

	toggle("engine", engine_on)
	toggle("skid", drifting)
	toggle("horn", "horn" in held)

	sounds.engine.pitch_scale = (
		0.8
		+ fmod(speed, 14.0) / 12.0
		+ speed / 60.0
	)


func toggle(n, on):
	if on != sounds[n].playing:
		sounds[n].playing = on


func _process(delta):
	day = fmod(day + delta / 600.0, 1.0)

	var h = sin(day * TAU)
	var light = clamp(h + 0.2, 0.0, 1.0)

	sun.rotation = Vector3(-max(h, 0.15) * 1.3, day * TAU, 0)
	sun.light_energy = light

	env.background_color = Color(0.02, 0.03, 0.08).lerp(
		Color(0.55, 0.72, 0.92),
		light
	)

	env.ambient_light_energy = 0.2 + light * 0.5

	var t = car.global_transform
	var target = t * CAMS[cam_i]

	if man:
		cam.position = cam.position.lerp(
			man.transform * Vector3(-0.8, 2.4, -4.0),
			min(delta * 8.0, 1.0)
		)

		cam.look_at(man.transform * Vector3(-0.4, 1.3, 6))

	elif cam_i < 3:
		cam.position = cam.position.lerp(
			target,
			min(delta * 6.0, 1.0)
		)

		cam.look_at(t.origin + Vector3(0, 1, 0))

	else:
		cam.position = target
		cam.look_at(target + t.basis.z * 10.0)

	hud.queue_redraw()
