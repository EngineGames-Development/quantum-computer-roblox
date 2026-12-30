--!native
--!optimize 2
-- Model of a superconducting 5-qubit chip. The noise runs as a quantum trajectory
-- (Monte Carlo wave function): averaged over many shots, it matches the model's Lindblad dynamics exactly.
-- The figures are in the range of today's transmon chips, they are not taken from any specific device.
local Sim = require(script.Parent.QuantumSim)
local G = Sim.Gates

local Device = {
	QUBITS = 5,
	T1 = 200, -- microseconds until an excited qubit decays
	TPHI = 240, -- pure dephasing; together with T1 this gives T2 = 150
	E1 = 3e-4, -- error per 1-qubit pulse
	E2 = 4e-3, -- error per 2-qubit gate
	READ01 = 0.007, -- 0 is read as 1
	READ10 = 0.015, -- 1 is read as 0
	TIME1 = 0.035,
	TIME2 = 0.07,
	TIMEM = 1,
	HF_K = 0.24, -- energy of a 5 GHz qubit as a temperature in kelvin
	T_FLOOR = 0.045, -- real qubits never get quite as cold as the cryostat
	T_CRITICAL = 1.2, -- above this, aluminium stops being superconducting
	EDGES = { { 1, 2 }, { 1, 3 }, { 2, 3 }, { 3, 4 }, { 3, 5 }, { 4, 5 } },
}

local HUB = 3
local linked = {}
for _, e in Device.EDGES do
	linked[e[1] * 10 + e[2]] = true
	linked[e[2] * 10 + e[1]] = true
end

function Device.linked(a, b)
	return linked[a * 10 + b] == true
end

-- Noise parameters at a chip temperature in kelvin
function Device.noiseAt(kelvin)
	local t = math.max(kelvin, Device.T_FLOOR)
	local factor = math.tanh(Device.HF_K / (2 * t)) / (1 + (kelvin / 0.2) ^ 6)
	return {
		T1 = Device.T1 * factor,
		TPHI = Device.TPHI * factor,
		excited = 1 / (1 + math.exp(Device.HF_K / t)),
	}
end

function Device.t2(noise)
	return 1 / (1 / noise.TPHI + 1 / (2 * noise.T1))
end

-- Lets dt microseconds pass. Returns the qubit that made a quantum jump, or nil
function Device.idle(state, dt, noise, rand)
	local jumped = nil
	local g = 1 - math.exp(-dt / noise.T1)
	local down, up = g * (1 - noise.excited), g * noise.excited
	local flip = (1 - math.exp(-dt / noise.TPHI)) / 2
	for q = 1, state.n do
		local p = math.clamp(state:p1(q), 0, 1)
		local pd, pu = p * down, (1 - p) * up
		local r = rand()
		if r < pd then
			state:scale(q, 0, 1 / math.sqrt(p))
			state:apply(G.X, q)
			jumped = q
		elseif r < pd + pu then
			state:scale(q, 1 / math.sqrt(1 - p), 0)
			state:apply(G.X, q)
			jumped = q
		elseif p > 1e-12 then
			local norm = 1 / math.sqrt(1 - pd - pu)
			state:scale(q, math.sqrt(1 - up) * norm, math.sqrt(1 - down) * norm)
			if rand() < flip then
				state:apply(G.Z, q)
			end
		end
	end
	return jumped
end

local PAULI = { G.X, G.Y, G.Z }

local function pulse(state, g, q, noise, rand)
	state:apply(g, q)
	if noise then
		if rand() < Device.E1 * 1.5 then
			state:apply(PAULI[math.min(3, 1 + math.floor(rand() * 3))], q)
		end
		Device.idle(state, Device.TIME1, noise, rand)
	end
end

local function coupled(state, g, c, t, noise, rand)
	state:apply(g, t, { c })
	if rand() < Device.E2 * 1.25 then
		local k = math.min(15, 1 + math.floor(rand() * 15))
		local a, b = k // 4, k % 4
		if a > 0 then state:apply(PAULI[a], c) end
		if b > 0 then state:apply(PAULI[b], t) end
	end
	Device.idle(state, Device.TIME2, noise, rand)
end

local function swapNoisy(state, a, b, noise, rand)
	coupled(state, G.X, a, b, noise, rand)
	coupled(state, G.X, b, a, noise, rand)
	coupled(state, G.X, a, b, noise, rand)
end

-- 2-qubit gate; unconnected qubits are swapped through Q3, as a real transpiler does
local function two(state, g, c, t, noise, rand)
	if not noise then
		state:apply(g, t, { c })
	elseif Device.linked(c, t) then
		coupled(state, g, c, t, noise, rand)
	else
		swapNoisy(state, c, HUB, noise, rand)
		coupled(state, g, HUB, t, noise, rand)
		swapNoisy(state, c, HUB, noise, rand)
	end
end

local VIRTUAL = { Z = true, S = true, T = true } -- Z rotations are pure software on real hardware
local ROTATION = { RX = Sim.rx, RY = Sim.ry }

-- Runs one operation. bits = classical register, measureRand = randomness for measurements
function Device.exec(state, op, noise, bits, rand, measureRand)
	if op.cond then
		for q, want in op.cond do
			if bits[q] ~= want then
				return
			end
		end
	end
	local g, q = op.g, op.q
	if g == "M" then
		if noise then
			Device.idle(state, Device.TIMEM, noise, rand)
		end
		for _, k in q do
			local result = state:measure(k, (measureRand or rand)())
			if noise and rand() < (if result == 1 then Device.READ10 else Device.READ01) then
				result = 1 - result
			end
			bits[k] = result
		end
	elseif g == "DELAY" then
		if noise and op.a > 0 then
			Device.idle(state, op.a, noise, rand)
		end
	elseif VIRTUAL[g] then
		state:apply(G[g], q[1])
	elseif g == "RZ" then
		state:apply(Sim.rz(op.a), q[1])
	elseif g == "P" then
		state:apply(Sim.phaseGate(op.a), q[1])
	elseif ROTATION[g] then
		pulse(state, ROTATION[g](op.a), q[1], noise, rand)
	elseif g == "CX" then
		two(state, G.X, q[1], q[2], noise, rand)
	elseif g == "CZ" then
		two(state, G.Z, q[1], q[2], noise, rand)
	elseif g == "SWAP" then
		two(state, G.X, q[1], q[2], noise, rand)
		two(state, G.X, q[2], q[1], noise, rand)
		two(state, G.X, q[1], q[2], noise, rand)
	elseif g == "CP" then
		local a, b = q[1], q[2]
		state:apply(Sim.phaseGate(op.a / 2), a)
		state:apply(Sim.phaseGate(op.a / 2), b)
		two(state, G.X, a, b, noise, rand)
		state:apply(Sim.phaseGate(-op.a / 2), b)
		two(state, G.X, a, b, noise, rand)
	elseif g == "CCX" then
		local a, b, t = q[1], q[2], q[3]
		if not noise then
			state:apply(G.X, t, { a, b })
			return
		end
		local T, Td = G.T, Sim.phaseGate(-math.pi / 4)
		pulse(state, G.H, t, noise, rand)
		two(state, G.X, b, t, noise, rand) state:apply(Td, t)
		two(state, G.X, a, t, noise, rand) state:apply(T, t)
		two(state, G.X, b, t, noise, rand) state:apply(Td, t)
		two(state, G.X, a, t, noise, rand) state:apply(T, b) state:apply(T, t)
		pulse(state, G.H, t, noise, rand)
		two(state, G.X, a, b, noise, rand) state:apply(T, a) state:apply(Td, b)
		two(state, G.X, a, b, noise, rand)
	else
		pulse(state, G[g], q[1], noise, rand)
	end
end

-- Initial state. Residual heat makes some qubits start excited.
function Device.prepare(state, noise, rand)
	state:reset()
	if noise then
		for q = 1, state.n do
			if rand() < noise.excited then
				state:apply(G.X, q)
			end
		end
	end
end

function Device.measured(ops)
	local seen, list = {}, {}
	for _, op in ops do
		if op.g == "M" then
			for _, q in op.q do
				if not seen[q] then
					seen[q] = true
					table.insert(list, q)
				end
			end
		end
	end
	table.sort(list)
	return list
end

-- Runs the circuit shots times. pause() is called regularly so that the server does not freeze.
function Device.run(ops, shots, noise, rand, pause)
	local state, counts = Sim.new(Device.QUBITS), {}
	local list = Device.measured(ops)
	local clock = os.clock()
	for shot = 1, shots do
		Device.prepare(state, noise, rand)
		local bits = {}
		for _, op in ops do
			Device.exec(state, op, noise, bits, rand)
		end
		local key = ""
		for _, q in list do
			key ..= tostring(bits[q] or 0)
		end
		counts[key] = (counts[key] or 0) + 1
		if pause and os.clock() - clock > 0.011 then
			pause(counts, shot, #list)
			clock = os.clock()
		end
	end
	return counts, #list
end

return Device
