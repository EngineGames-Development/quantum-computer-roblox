-- Circuits of the programs. Each one returns { intro, ops, report(counts, shots) }.
-- CHSH and T1 are series of several circuits: { intro, series, report(results) }.
local L = require(script.Parent.QuantumText).new -- L(german, english)

local P = {}
local pi = math.pi

local function op(g, q, a, cond)
	return { g = g, q = if type(q) == "table" then q else { q }, a = a, cond = cond }
end

local function each(list, g, qubits)
	for _, q in qubits do
		table.insert(list, op(g, q))
	end
end

local function percent(counts, shots, ...)
	local n = 0
	for _, k in { ... } do
		n += counts[k] or 0
	end
	return n / shots * 100
end

local function best(counts)
	local key, n = "", -1
	for k, c in counts do
		if c > n then
			key, n = k, c
		end
	end
	return key
end

local function bits(value, count)
	local s = ""
	for i = count - 1, 0, -1 do
		s ..= bit32.extract(value, i)
	end
	return s
end

-- Inverse quantum Fourier transform, q[1] is the most significant bit
function P.inverseQFT(ops, q)
	local n = #q
	for i = 1, n // 2 do
		table.insert(ops, op("SWAP", { q[i], q[n + 1 - i] }))
	end
	for j = n, 1, -1 do
		for k = n, j + 1, -1 do
			table.insert(ops, op("CP", { q[k], q[j] }, -2 * pi / 2 ^ (k - j + 1)))
		end
		table.insert(ops, op("H", q[j]))
	end
end

P.list = {}

function P.list.Bell()
	return {
		intro = L("Bell-Paar: Q1 und Q2 werden verschränkt.", "Bell pair: Q1 and Q2 become entangled."),
		ops = { op("H", 1), op("CX", { 1, 2 }), op("M", { 1, 2 }) },
		report = function(c, n)
			return (L("Gleiche Werte: %.1f %%. Ideal wären 100 %%, der Rest kommt vom Rauschen.", "Same values: %.1f%%. Ideal would be 100%%, the rest is noise.")):format(percent(c, n, "00", "11"))
		end,
	}
end

function P.list.GHZ()
	return {
		intro = L("GHZ: Alle 5 Qubits werden über Q3 verschränkt.", "GHZ: all 5 qubits become entangled through Q3."),
		ops = { op("H", 3), op("CX", { 3, 1 }), op("CX", { 3, 2 }), op("CX", { 3, 4 }), op("CX", { 3, 5 }), op("M", { 1, 2, 3, 4, 5 }) },
		report = function(c, n)
			return (L("00000 oder 11111: %.1f %%. Je mehr Qubits verschränkt sind, desto empfindlicher wird der Zustand.", "00000 or 11111: %.1f%%. The more qubits are entangled, the more fragile the state becomes.")):format(percent(c, n, "00000", "11111"))
		end,
	}
end

function P.list.Dice()
	return {
		intro = L("Quantenwürfel: Alle 32 Zahlen gleichzeitig.", "Quantum dice: all 32 numbers at once."),
		ops = { op("H", 1), op("H", 2), op("H", 3), op("H", 4), op("H", 5), op("M", { 1, 2, 3, 4, 5 }) },
		live = function(result)
			return L("Gewürfelt: %d (von 0 bis 31).", "You rolled: %d (from 0 to 31)."):format(tonumber(result, 2))
		end,
		report = function()
			return L("Alle 32 Zahlen kommen ungefähr gleich oft.", "All 32 numbers come up about equally often.")
		end,
	}
end

function P.list.Grover(int)
	local secret = int(0, 7)
	local ops = {}
	local function flip(value)
		local zeros = {}
		for q = 1, 3 do
			if bit32.extract(value, 3 - q) == 0 then
				table.insert(zeros, q)
			end
		end
		each(ops, "X", zeros)
		table.insert(ops, op("H", 3))
		table.insert(ops, op("CCX", { 1, 2, 3 }))
		table.insert(ops, op("H", 3))
		each(ops, "X", zeros)
	end
	each(ops, "H", { 1, 2, 3 })
	for _ = 1, 2 do
		flip(secret)
		each(ops, "H", { 1, 2, 3 })
		flip(0)
		each(ops, "H", { 1, 2, 3 })
	end
	table.insert(ops, op("M", { 1, 2, 3 }))
	return {
		intro = L("Grover: Das Orakel versteckt eine von 8 Zahlen, gesucht wird mit nur 2 Abfragen.", "Grover: the oracle hides one of 8 numbers. We search with only 2 queries."),
		ops = ops,
		secret = bits(secret, 3),
		report = function(c, n)
			return (L("Versteckt war %s, am häufigsten gemessen: %s. Treffer: %.1f %% (ideal 94,5 %%, klassisch höchstens 37,5 %%).", "Hidden: %s, measured most often: %s. Hits: %.1f%% (ideal 94.5%%, classical at most 37.5%%).")):format(bits(secret, 3), best(c), percent(c, n, bits(secret, 3)))
		end,
	}
end

function P.list.Teleport(int)
	local angle = int(20, 160)
	local a = math.rad(angle)
	return {
		intro = L("Teleportation: Ein Zustand (Drehung um %d Grad) wandert von Q1 nach Q3.", "Teleportation: a state (rotated by %d degrees) travels from Q1 to Q3."):format(angle),
		ops = {
			op("RY", 1, a),
			op("H", 2), op("CX", { 2, 3 }),
			op("CX", { 1, 2 }), op("H", 1), op("M", { 1, 2 }),
			op("X", 3, nil, { [2] = 1 }), op("Z", 3, nil, { [1] = 1 }),
			op("RY", 3, -a), op("M", 3),
		},
		report = function(c, n)
			return (L("Zurückgedreht ist Q3 in %.1f %% der Fälle 0, der Zustand kam also an. Ohne die 2 klassischen Bits ginge es nicht, deshalb ist nichts schneller als Licht.", "Rotated back, Q3 is 0 in %.1f%% of runs, so the state arrived. It needs 2 classical bits, so nothing travels faster than light.")):format(percent(c, n, "000", "010", "100", "110"))
		end,
	}
end

function P.list.Superdense(int)
	local m = int(0, 3)
	local ops = { op("H", 1), op("CX", { 1, 2 }) }
	if m % 2 == 1 then table.insert(ops, op("X", 1)) end
	if m >= 2 then table.insert(ops, op("Z", 1)) end
	table.insert(ops, op("CX", { 1, 2 }))
	table.insert(ops, op("H", 1))
	table.insert(ops, op("M", { 1, 2 }))
	return {
		intro = L("Superdichte Kodierung: Die 2 Bits %s reisen mit nur einem Qubit.", "Superdense coding: the 2 bits %s travel in just one qubit."):format(bits(m, 2)),
		ops = ops,
		secret = bits(m, 2),
		report = function(c, n)
			return (L("Gesendet: %s. Richtig empfangen: %.1f %%.", "Sent: %s. Received correctly: %.1f%%.")):format(bits(m, 2), percent(c, n, bits(m, 2)))
		end,
	}
end

function P.list.Secret(int)
	local s = int(1, 15)
	local data = { 1, 2, 4, 5 }
	local ops = { op("X", 3) }
	each(ops, "H", { 1, 2, 3, 4, 5 })
	for i, q in data do
		if bit32.extract(s, 4 - i) == 1 then
			table.insert(ops, op("CX", { q, 3 }))
		end
	end
	each(ops, "H", data)
	table.insert(ops, op("M", data))
	return {
		intro = L("Bernstein-Vazirani: Ein geheimer 4-Bit-Code wird mit einer einzigen Abfrage geknackt.", "Bernstein-Vazirani: a secret 4-bit code is cracked with a single query."),
		ops = ops,
		secret = bits(s, 4),
		report = function(c, n)
			return (L("Code: %s. Richtig: %.1f %%. Klassisch bräuchte man 4 Abfragen.", "Code: %s. Correct: %.1f%%. A classical computer would need 4 queries.")):format(bits(s, 4), percent(c, n, bits(s, 4)))
		end,
	}
end

function P.list.QFT(int)
	local f = int(0, 7)
	local ops = {}
	each(ops, "H", { 1, 2, 3 })
	for q, w in { 4, 2, 1 } do
		table.insert(ops, op("P", q, 2 * pi * f * w / 8))
	end
	P.inverseQFT(ops, { 1, 2, 3 })
	table.insert(ops, op("M", { 1, 2, 3 }))
	return {
		intro = L("Quanten-Fourier: Eine Frequenz steckt nur in den Phasen und ist zunächst unsichtbar.", "Quantum Fourier: a frequency hides in the phases only, invisible at first."),
		ops = ops,
		secret = bits(f, 3),
		report = function(c, n)
			return (L("Versteckte Frequenz: %d = %s. Gefunden: %.1f %%.", "Hidden frequency: %d = %s. Found: %.1f%%.")):format(f, bits(f, 3), percent(c, n, bits(f, 3)))
		end,
	}
end

function P.list.Shor()
	local ops = {}
	each(ops, "H", { 1, 2, 3 })
	table.insert(ops, op("CX", { 3, 4 }))
	table.insert(ops, op("CX", { 3, 5 }))
	P.inverseQFT(ops, { 1, 2, 3 })
	table.insert(ops, op("M", { 1, 2, 3 }))
	return {
		intro = L("Shor: 15 wird zerlegt. Gesucht ist die Periode von 11^x mod 15.", "Shor: factoring 15. We look for the period of 11^x mod 15."),
		ops = ops,
		report = function(c, n)
			return (L("100 (4/8 = 1/2) kam in %.1f %%, also Periode 2. ggT(11-1, 15) = 5 und ggT(11+1, 15) = 3: 15 = 3 x 5. 000 heißt nochmal versuchen. Der Schaltkreis ist für 15 vereinfacht, wie bei frühen Laborversuchen.", "100 (4/8 = 1/2) came up in %.1f%%, so the period is 2. gcd(11-1, 15) = 5 and gcd(11+1, 15) = 3: 15 = 3 x 5. 000 means try again. The circuit is simplified for 15, as in early lab experiments.")):format(percent(c, n, "100"))
		end,
	}
end

function P.list.Correct(int)
	local broken = int(1, 3)
	local a = math.rad(60)
	local ops = {
		op("RY", 1, a), op("CX", { 1, 2 }), op("CX", { 1, 3 }),
		op("X", broken),
		op("CX", { 1, 4 }), op("CX", { 2, 4 }), op("CX", { 2, 5 }), op("CX", { 3, 5 }),
		op("M", { 4, 5 }),
		op("X", 1, nil, { [4] = 1, [5] = 0 }),
		op("X", 2, nil, { [4] = 1, [5] = 1 }),
		op("X", 3, nil, { [4] = 0, [5] = 1 }),
		op("CX", { 1, 3 }), op("CX", { 1, 2 }), op("RY", 1, -a), op("M", 1),
	}
	return {
		intro = L("Fehlerkorrektur: 3 Qubits schützen eines. Q%d wird absichtlich gekippt.", "Error correction: 3 qubits protect one. Q%d gets flipped on purpose."):format(broken),
		ops = ops,
		report = function(c, n)
			local good = 0
			for k, v in c do
				if k:sub(1, 1) == "0" then good += v end
			end
			return (L("Q4 und Q5 fanden den Fehler, ohne den Zustand zu verraten. Gerettet: %.1f %%. Die Korrektur braucht selbst viele Gatter und macht dabei neue Fehler.", "Q4 and Q5 found the error without revealing the state. Rescued: %.1f%%. The correction itself needs many gates, and those cause new errors.")):format(good / n * 100)
		end,
	}
end

function P.list.CHSH()
	local series = {}
	for _, s in { { "a b", 0, pi / 4 }, { "a b'", 0, -pi / 4 }, { "a' b", pi / 2, pi / 4 }, { "a' b'", pi / 2, -pi / 4 } } do
		table.insert(series, {
			label = s[1],
			ops = { op("H", 1), op("CX", { 1, 2 }), op("RY", 1, -s[2]), op("RY", 2, -s[3]), op("M", { 1, 2 }) },
		})
	end
	return {
		intro = L("Bell-Test (CHSH): Könnten die Qubits ihr Ergebnis heimlich vorher abgesprochen haben?", "Bell test (CHSH): could the qubits have secretly agreed on their results beforehand?"),
		series = series,
		shots = 1024,
		value = function(c, n)
			return percent(c, n, "00", "11") / 100
		end,
		valueName = L("gleiches Ergebnis", "same result"),
		report = function(v)
			local S = 0
			for i, p in v do
				S += (if i == 4 then -1 else 1) * (2 * p - 1)
			end
			return (L("S = %.2f. Mit geheimer Absprache geht höchstens 2, die Quantentheorie erlaubt bis 2,83. %s", "S = %.2f. A secret agreement allows at most 2, quantum theory allows up to 2.83. %s")):format(S, if S > 2 then L("Die Grenze ist geknackt!", "The limit is broken!") else L("Diesmal nicht geknackt, zu viel Rauschen.", "Not broken this time, too much noise.")), S
		end,
	}
end

function P.list.T1()
	local series = {}
	for t = 0, 350, 50 do
		table.insert(series, { label = `{t} us`, x = t, ops = { op("X", 1), op("DELAY", 1, t), op("M", 1) } })
	end
	return {
		intro = L("T1-Messung: Wie lange hält ein Qubit die 1? Wartezeit wird schrittweise länger.", "T1 measurement: how long can a qubit hold a 1? The wait gets longer step by step."),
		series = series,
		shots = 512,
		value = function(c, n)
			return percent(c, n, "1") / 100
		end,
		valueName = L("noch 1", "still 1"),
		report = function(v)
			if v[#v] > 0.98 then
				return L("Ohne Rauschen zerfällt nichts. Schalte RAUSCHEN an und miss nochmal.", "Without noise nothing decays. Turn NOISE on and measure again.")
			end
			local sx, sy, sxx, sxy, sw = 0, 0, 0, 0, 0
			for i, p in v do
				local x, y, w = series[i].x, math.log(math.max(p, 1e-3)), p
				sw += w sx += w * x sy += w * y sxx += w * x * x sxy += w * x * y
			end
			local slope = (sw * sxy - sx * sy) / (sw * sxx - sx * sx)
			return (L("Der Zerfall ist exponentiell. Gemessen: T1 = etwa %.0f Mikrosekunden.", "The decay is exponential. Measured: T1 = about %.0f microseconds.")):format(-1 / slope), -1 / slope
		end,
	}
end

-- OpenQASM 3, the standard language for real quantum computers
local NAMES = { H = "h", X = "x", Y = "y", Z = "z", S = "s", T = "t", SX = "sx", RX = "rx", RY = "ry", RZ = "rz", P = "p", CX = "cx", CZ = "cz", SWAP = "swap", CCX = "ccx", CP = "cp" }

function P.qasm(ops)
	local out = { "OPENQASM 3.0;", 'include "stdgates.inc";', "qubit[5] q;", "bit[5] c;" }
	for _, o in ops do
		if o.g == "M" then
			for _, q in o.q do
				table.insert(out, `c[{q - 1}] = measure q[{q - 1}];`)
			end
		elseif o.g == "DELAY" then
			table.insert(out, `delay[{o.a}us] q[{o.q[1] - 1}];`)
		else
			local args = {}
			for _, q in o.q do
				table.insert(args, `q[{q - 1}]`)
			end
			local line = NAMES[o.g] .. (if o.a then ("(%.10f)"):format(o.a) else "") .. " " .. table.concat(args, ", ") .. ";"
			if o.cond then
				local tests = {}
				for q = 1, 5 do
					if o.cond[q] then
						table.insert(tests, `c[{q - 1}] == {o.cond[q]}`)
					end
				end
				line = `if ({table.concat(tests, " && ")}) \{ {line} }`
			end
			table.insert(out, line)
		end
	end
	return table.concat(out, "\n")
end

return P
