--!native
--!optimize 2
-- Exact state vector of an n-qubit system. Qubit 1 is the leftmost digit in the label.
local Sim = {}
Sim.__index = Sim

local R = math.sqrt(0.5)
-- 2x2 matrix as {aRe,aIm, bRe,bIm, cRe,cIm, dRe,dIm}
Sim.Gates = {
	H = { R, 0, R, 0, R, 0, -R, 0 },
	X = { 0, 0, 1, 0, 1, 0, 0, 0 },
	Y = { 0, 0, 0, -1, 0, 1, 0, 0 },
	Z = { 1, 0, 0, 0, 0, 0, -1, 0 },
	S = { 1, 0, 0, 0, 0, 0, 0, 1 },
	T = { 1, 0, 0, 0, 0, 0, R, R },
	SX = { 0.5, 0.5, 0.5, -0.5, 0.5, -0.5, 0.5, 0.5 },
}

function Sim.rx(a) local c, s = math.cos(a / 2), math.sin(a / 2) return { c, 0, 0, -s, 0, -s, c, 0 } end
function Sim.ry(a) local c, s = math.cos(a / 2), math.sin(a / 2) return { c, 0, -s, 0, s, 0, c, 0 } end
function Sim.rz(a) local c, s = math.cos(a / 2), math.sin(a / 2) return { c, -s, 0, 0, 0, 0, c, s } end
function Sim.phaseGate(a) return { 1, 0, 0, 0, 0, 0, math.cos(a), math.sin(a) } end

function Sim.new(n)
	local self = setmetatable({ n = n, size = bit32.lshift(1, n), re = table.create(2 ^ n, 0), im = table.create(2 ^ n, 0) }, Sim)
	self:reset()
	return self
end

function Sim:reset()
	for i = 1, self.size do
		self.re[i] = 0
		self.im[i] = 0
	end
	self.re[1] = 1
end

function Sim:mask(q)
	return bit32.lshift(1, self.n - q)
end

function Sim:apply(g, target, controls)
	local bit, cmask = self:mask(target), 0
	if controls then
		for _, c in controls do
			cmask = bit32.bor(cmask, self:mask(c))
		end
	end
	local re, im = self.re, self.im
	local g1, g2, g3, g4, g5, g6, g7, g8 = g[1], g[2], g[3], g[4], g[5], g[6], g[7], g[8]
	for i = 0, self.size - 1 do
		if bit32.band(i, bit) == 0 and bit32.band(i, cmask) == cmask then
			local a, b = i + 1, i + bit + 1
			local ar, ai, br, bi = re[a], im[a], re[b], im[b]
			re[a] = g1 * ar - g2 * ai + g3 * br - g4 * bi
			im[a] = g1 * ai + g2 * ar + g3 * bi + g4 * br
			re[b] = g5 * ar - g6 * ai + g7 * br - g8 * bi
			im[b] = g5 * ai + g6 * ar + g7 * bi + g8 * br
		end
	end
end

-- Probability that qubit q is 1
function Sim:p1(q)
	local bit, re, im, sum = self:mask(q), self.re, self.im, 0
	for i = 0, self.size - 1 do
		if bit32.band(i, bit) ~= 0 then
			sum += re[i + 1] * re[i + 1] + im[i + 1] * im[i + 1]
		end
	end
	return sum
end

-- Scales the 0 part and the 1 part of a qubit separately
function Sim:scale(q, s0, s1)
	local bit, re, im = self:mask(q), self.re, self.im
	for i = 0, self.size - 1 do
		local s = if bit32.band(i, bit) == 0 then s0 else s1
		re[i + 1] *= s
		im[i + 1] *= s
	end
end

-- Projective measurement of a qubit with a random number r from [0,1)
function Sim:measure(q, r)
	local p = self:p1(q)
	local result = if r < p then 1 else 0
	if result == 1 then
		self:scale(q, 0, 1 / math.sqrt(p))
	else
		self:scale(q, 1 / math.sqrt(1 - p), 0)
	end
	return result
end

function Sim:probability(i)
	return self.re[i + 1] ^ 2 + self.im[i + 1] ^ 2
end

function Sim:phase(i)
	return math.atan2(self.im[i + 1], self.re[i + 1])
end

function Sim:label(i)
	local s = ""
	for q = 1, self.n do
		s ..= if bit32.band(i, self:mask(q)) ~= 0 then "1" else "0"
	end
	return s
end

-- Length 1 = pure state of its own, shorter = entangled
function Sim:bloch(q)
	local bit, re, im = self:mask(q), self.re, self.im
	local x, y, z = 0, 0, 0
	for i = 0, self.size - 1 do
		if bit32.band(i, bit) == 0 then
			local a, b = i + 1, i + bit + 1
			x += 2 * (re[a] * re[b] + im[a] * im[b])
			y += 2 * (re[a] * im[b] - im[a] * re[b])
			z += re[a] ^ 2 + im[a] ^ 2 - re[b] ^ 2 - im[b] ^ 2
		end
	end
	return Vector3.new(x, y, z)
end

return Sim
