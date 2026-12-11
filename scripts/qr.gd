extends RefCounted
## Minimal QR code encoder (byte mode, error correction level M, versions 1–6: up to 106 bytes).
## Written for LAST VECTOR to show the Scientist's terminal address as a QR code, with no plugins.
## Follows the QR specification (ISO/IEC 18004): data bits → Reed–Solomon blocks → interleave →
## function patterns → zigzag placement → the mask with the lowest penalty → format bits.
## Returns a square Array of rows (Array of bool, true = dark), without the quiet zone.

const ECC_PER_BLOCK := [0, 10, 16, 26, 18, 24, 16]   # level M, by version
const NUM_BLOCKS := [0, 1, 1, 1, 2, 2, 4]
const ALIGN := [[], [], [6, 18], [6, 22], [6, 26], [6, 30], [6, 34]]
const FORMAT_M := 0  # format bits of level M


static func encode(text: String) -> Array:
	var data := text.to_utf8_buffer()
	var ver := 0
	for v in range(1, 7):
		if data.size() <= _data_capacity(v) - 2:  # 4 bit mode + 8 bit length, rounded up
			ver = v
			break
	if ver == 0:
		push_error("QR: text too long")
		return []
	# --- data bits
	var bits: Array = []
	_append_bits(bits, 0b0100, 4)
	_append_bits(bits, data.size(), 8)
	for b in data:
		_append_bits(bits, b, 8)
	var cap_bits := _data_capacity(ver) * 8
	_append_bits(bits, 0, mini(4, cap_bits - bits.size()))
	while bits.size() % 8 != 0:
		bits.append(0)
	var codewords := PackedByteArray()
	for i in range(0, bits.size(), 8):
		var v := 0
		for j in 8:
			v = (v << 1) | int(bits[i + j])
		codewords.append(v)
	var pad := [0xEC, 0x11]
	var k := 0
	while codewords.size() < _data_capacity(ver):
		codewords.append(pad[k % 2])
		k += 1
	var all := _add_ecc_and_interleave(codewords, ver)
	# --- modules
	var size := ver * 4 + 17
	var mods: Array = []
	var func_mask: Array = []
	for y in size:
		var r1: Array = []
		var r2: Array = []
		r1.resize(size)
		r2.resize(size)
		r1.fill(false)
		r2.fill(false)
		mods.append(r1)
		func_mask.append(r2)
	_draw_function_patterns(mods, func_mask, ver)
	_draw_codewords(mods, func_mask, all)
	# --- choose the mask with the lowest penalty
	var best := -1
	var best_pen := 1 << 30
	for m in 8:
		_apply_mask(mods, func_mask, m)
		_draw_format(mods, func_mask, m)
		var pen := _penalty(mods)
		if pen < best_pen:
			best_pen = pen
			best = m
		_apply_mask(mods, func_mask, m)  # undo (xor)
	_apply_mask(mods, func_mask, best)
	_draw_format(mods, func_mask, best)
	return mods


static func _raw_modules(ver: int) -> int:
	var r := (16 * ver + 128) * ver + 64
	if ver >= 2:
		var na := ver / 7 + 2
		r -= (25 * na - 10) * na - 55
	return r


static func _data_capacity(ver: int) -> int:
	return _raw_modules(ver) / 8 - ECC_PER_BLOCK[ver] * NUM_BLOCKS[ver]


static func _append_bits(bits: Array, val: int, n: int) -> void:
	for i in range(n - 1, -1, -1):
		bits.append((val >> i) & 1)


# ---------------------------------------------------------------- Reed–Solomon over GF(256), poly 0x11D

static func _gf_mul(x: int, y: int) -> int:
	var z := 0
	for i in range(7, -1, -1):
		z = (z << 1) ^ ((z >> 7) * 0x11D)
		z ^= ((y >> i) & 1) * x
	return z & 0xFF


static func _rs_divisor(degree: int) -> Array:
	var res: Array = []
	res.resize(degree)
	res.fill(0)
	res[degree - 1] = 1
	var root := 1
	for i in degree:
		for j in degree:
			res[j] = _gf_mul(res[j], root)
			if j + 1 < degree:
				res[j] ^= res[j + 1]
		root = _gf_mul(root, 0x02)
	return res


static func _rs_remainder(data: PackedByteArray, div: Array) -> Array:
	var res: Array = []
	res.resize(div.size())
	res.fill(0)
	for b in data:
		var factor: int = b ^ int(res[0])
		res.pop_front()
		res.append(0)
		for i in div.size():
			res[i] ^= _gf_mul(div[i], factor)
	return res


static func _add_ecc_and_interleave(data: PackedByteArray, ver: int) -> PackedByteArray:
	var nb: int = NUM_BLOCKS[ver]
	var ecc_len: int = ECC_PER_BLOCK[ver]
	var raw := _raw_modules(ver) / 8
	var n_short := nb - raw % nb
	var short_len := raw / nb
	var div := _rs_divisor(ecc_len)
	var blocks: Array = []
	var pos := 0
	for i in nb:
		var dlen := short_len - ecc_len + (0 if i < n_short else 1)
		var dat := data.slice(pos, pos + dlen)
		pos += dlen
		var ecc := _rs_remainder(dat, div)
		var blk: Array = []
		for b in dat:
			blk.append(b)
		if i < n_short:
			blk.append(-1)  # placeholder so all blocks have the same length
		blk.append_array(ecc)
		blocks.append(blk)
	var out := PackedByteArray()
	var blen: int = (blocks[0] as Array).size()
	for i in blen:
		for j in nb:
			var v: int = blocks[j][i]
			if v >= 0:
				out.append(v)
	return out


# ---------------------------------------------------------------- drawing

static func _set_f(mods: Array, fm: Array, x: int, y: int, dark: bool) -> void:
	mods[y][x] = dark
	fm[y][x] = true


static func _draw_function_patterns(mods: Array, fm: Array, ver: int) -> void:
	var size: int = mods.size()
	for i in size:
		_set_f(mods, fm, 6, i, i % 2 == 0)
		_set_f(mods, fm, i, 6, i % 2 == 0)
	for c in [Vector2i(3, 3), Vector2i(size - 4, 3), Vector2i(3, size - 4)]:
		for dy in range(-4, 5):
			for dx in range(-4, 5):
				var x: int = c.x + dx
				var y: int = c.y + dy
				if x >= 0 and x < size and y >= 0 and y < size:
					var d := maxi(absi(dx), absi(dy))
					_set_f(mods, fm, x, y, d != 2 and d != 4)
	var al: Array = ALIGN[ver]
	for i in al.size():
		for j in al.size():
			if (i == 0 and j == 0) or (i == 0 and j == al.size() - 1) or (i == al.size() - 1 and j == 0):
				continue
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					_set_f(mods, fm, int(al[i]) + dx, int(al[j]) + dy, maxi(absi(dx), absi(dy)) != 1)
	_draw_format(mods, fm, 0)  # reserve the format areas


static func _draw_format(mods: Array, fm: Array, mask: int) -> void:
	var size: int = mods.size()
	var data := (FORMAT_M << 3) | mask
	var rem := data
	for i in 10:
		rem = (rem << 1) ^ ((rem >> 9) * 0x537)
	var bits := ((data << 10) | rem) ^ 0x5412
	for i in 6:
		_set_f(mods, fm, 8, i, (bits >> i) & 1 == 1)
	_set_f(mods, fm, 8, 7, (bits >> 6) & 1 == 1)
	_set_f(mods, fm, 8, 8, (bits >> 7) & 1 == 1)
	_set_f(mods, fm, 7, 8, (bits >> 8) & 1 == 1)
	for i in range(9, 15):
		_set_f(mods, fm, 14 - i, 8, (bits >> i) & 1 == 1)
	for i in 8:
		_set_f(mods, fm, size - 1 - i, 8, (bits >> i) & 1 == 1)
	for i in range(8, 15):
		_set_f(mods, fm, 8, size - 15 + i, (bits >> i) & 1 == 1)
	_set_f(mods, fm, 8, size - 8, true)


static func _draw_codewords(mods: Array, fm: Array, data: PackedByteArray) -> void:
	var size: int = mods.size()
	var i := 0
	var right := size - 1
	while right >= 1:
		if right == 6:
			right = 5
		for vert in size:
			for j in 2:
				var x := right - j
				var upward := ((right + 1) & 2) == 0
				var y: int = (size - 1 - vert) if upward else vert
				if not fm[y][x] and i < data.size() * 8:
					mods[y][x] = ((data[i >> 3] >> (7 - (i & 7))) & 1) == 1
					i += 1
		right -= 2


static func _apply_mask(mods: Array, fm: Array, m: int) -> void:
	var size: int = mods.size()
	for y in size:
		for x in size:
			if fm[y][x]:
				continue
			var inv := false
			match m:
				0: inv = (x + y) % 2 == 0
				1: inv = y % 2 == 0
				2: inv = x % 3 == 0
				3: inv = (x + y) % 3 == 0
				4: inv = (x / 3 + y / 2) % 2 == 0
				5: inv = x * y % 2 + x * y % 3 == 0
				6: inv = (x * y % 2 + x * y % 3) % 2 == 0
				7: inv = ((x + y) % 2 + x * y % 3) % 2 == 0
			if inv:
				mods[y][x] = not mods[y][x]


## Penalty rules 1 (runs), 2 (2×2 blocks) and 4 (dark balance) of the spec; enough to avoid bad masks.
static func _penalty(mods: Array) -> int:
	var size: int = mods.size()
	var pen := 0
	for pass_i in 2:
		for a in size:
			var run := 1
			for b in range(1, size):
				var cur: bool = mods[a][b] if pass_i == 0 else mods[b][a]
				var prev: bool = mods[a][b - 1] if pass_i == 0 else mods[b - 1][a]
				if cur == prev:
					run += 1
				else:
					if run >= 5:
						pen += run - 2
					run = 1
			if run >= 5:
				pen += run - 2
	var dark := 0
	for y in size:
		for x in size:
			if mods[y][x]:
				dark += 1
			if x < size - 1 and y < size - 1:
				var c: bool = mods[y][x]
				if c == mods[y][x + 1] and c == mods[y + 1][x] and c == mods[y + 1][x + 1]:
					pen += 3
	var total := size * size
	var kk := int(ceil(absf(dark * 20.0 - total * 10.0) / total)) - 1
	pen += maxi(kk, 0) * 10
	return pen
