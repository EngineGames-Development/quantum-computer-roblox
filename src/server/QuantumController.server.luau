-- Connects the console, screens and cryostat to the simulated chip.
-- Runs entirely on the server: all players share one quantum computer.
local SSS = game:GetService("ServerScriptService")
local TweenService = game:GetService("TweenService")

local Sim = require(SSS.QuantumSim)
local Device = require(SSS.QuantumDevice)
local Rand = require(SSS.QuantumRandom)
local Programs = require(SSS.QuantumPrograms)
local Text = require(SSS.QuantumText)
local L = Text.new -- L(german, english)

local N = Device.QUBITS
local SHOTS = 1024
local SLOWMO = 5 -- 1 second in the game = this many microseconds on the chip
local TICK = 0.25
local COLD, ROOM = 0.015, 300 -- kelvin
local COOL_SPEED = 0.8
local MAX_COLUMNS = 16
local ARROW = 2.1
local STAGES = { 50, 4, 0.8, 0.1, 0.015 }
local ANGLES = { { "π/8", math.pi / 8 }, { "π/4", math.pi / 4 }, { "π/2", math.pi / 2 }, { "π", math.pi }, { "-π/2", -math.pi / 2 }, { "-π/4", -math.pi / 4 } }
local CYAN, AMBER = Color3.fromRGB(70, 220, 255), Color3.fromRGB(230, 150, 40)
local DIM, ON, OFF = Color3.fromRGB(50, 65, 105), Color3.fromRGB(25, 150, 90), Color3.fromRGB(120, 60, 60)
local TWEEN = TweenInfo.new(0.25, Enum.EasingStyle.Quad)
local CANCEL = {}

local machine = workspace:WaitForChild("QuantumComputer")
local left = machine.ZustandScreen.Gui.Root
local right = machine.SchaltungScreen.Gui.Root
local buttons = machine.Konsole
local qpu = machine.Kryostat.QPU

local state = Sim.new(N)
local ops, columns, bits = {}, {}, {}
local selection = { 1, 2, 3 } -- last entry = target, the ones before it = controls
local angle = 3
local noisy, cooling = true, true
local kelvin = COLD
local jumps = 0
local busy, cancelled = false, false
local showingLive = true

local function tween(object, goal)
	TweenService:Create(object, TWEEN, goal):Play()
end

local function noise()
	return if noisy then Device.noiseAt(kelvin) else nil
end

local function works()
	return not noisy or kelvin < Device.T_CRITICAL
end

local function say(message)
	Text.show(right.Info, message)
end

local function formatKelvin(t)
	return if t >= 10 then ("%.0f K"):format(t) elseif t >= 1 then ("%.1f K"):format(t) else ("%.0f mK"):format(t * 1000)
end

local function drawStatus()
	local n = noise()
	local lines = {}
	if n then
		table.insert(lines, "Chip: " .. formatKelvin(kelvin) .. (if works() then "" else L("  KEINE SUPRALEITUNG", "  NO SUPERCONDUCTIVITY")))
		table.insert(lines, if works() then (L("T1 %.0f us, T2 %.0f us, thermisch angeregt %.1f %%", "T1 %.0f us, T2 %.0f us, thermally excited %.1f%%")):format(n.T1, Device.t2(n), n.excited * 100) else L("Qubits existieren gerade nicht.", "The qubits do not exist right now."))
		table.insert(lines, L("Zeitlupe: 1 s = %d us, Quantensprünge: %d", "Slow motion: 1 s = %d us, quantum jumps: %d"):format(SLOWMO, jumps))
	else
		table.insert(lines, L("Idealer Chip: kein Rauschen, keine Temperatur", "Ideal chip: no noise, no temperature"))
	end
	table.insert(lines, if Rand.isQuantum()
		then L("Zufall: Quantenquelle (%d Bytes im Vorrat)", "Randomness: quantum source (%d bytes in stock)"):format(#Rand.pool)
		else L("Zufall: ChaCha20 aus Timing-Rauschen", "Randomness: ChaCha20 from timing jitter"))
	local all = lines[1]
	for i = 2, #lines do
		all = all .. "\n" .. lines[i]
	end
	Text.show(right.Status, all)
	for _, sign in machine.Kryostat:GetChildren() do
		local stage = sign:GetAttribute("Stufe")
		if stage then
			sign.Gui.Text.Text = formatKelvin(math.max(STAGES[stage], kelvin))
			sign.Gui.Text.TextColor3 = CYAN:Lerp(Color3.fromRGB(255, 110, 60), math.clamp(math.log(kelvin / COLD) / math.log(ROOM / COLD), 0, 1))
		end
	end
end

local function setRow(i, label, p, color)
	local row = left[`Zeile{i}`]
	row.Visible = label ~= nil
	if label then
		row.Label.Text = label
		row.Prozent.Text = ("%.1f"):format(p * 100)
		tween(row.Spur.Balken, { Size = UDim2.fromScale(math.clamp(p, 0, 1), 1), BackgroundColor3 = color })
	end
end

local function drawBloch()
	for q = 1, N do
		local ball = machine.Bloch[`Q{q}`]
		local v = state:bloch(q)
		local length, center = v.Magnitude, ball.Kugel.Position
		local dir = if length > 0.01 then Vector3.new(v.X, v.Z, -v.Y).Unit else Vector3.yAxis
		local reach = math.max(length * ARROW, 0.05)
		tween(ball.Pfeil, {
			Size = Vector3.new(0.35, 0.35, reach),
			CFrame = CFrame.lookAlong(center + dir * reach / 2, dir, if math.abs(dir.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis),
		})
		tween(ball.Spitze, { Position = center + dir * reach })
		local entangled = length < 0.99
		Text.show(ball.Kugel.Label.Text, if entangled then L(`Q{q} verschränkt`, `Q{q} entangled`) else `Q{q}`)
		tween(ball.Kugel, { Color = if entangled then Color3.fromRGB(190, 90, 255) else Color3.fromRGB(150, 210, 255) })
	end
end

local function drawLive()
	showingLive = true
	Text.show(left.Titel, L("Live-Zustand", "Live state"))
	Text.show(left.Legende, L("Prozent = Wahrscheinlichkeit, Farbe = Phase", "Percent = probability, color = phase"))
	for i = 0, state.size - 1 do
		setRow(i, `|{state:label(i)}>`, state:probability(i), Color3.fromHSV((0.53 + state:phase(i) / (2 * math.pi)) % 1, 0.7, 1))
	end
	drawBloch()
end

local function drawRows(title, legend, rows)
	showingLive = false
	Text.show(left.Titel, title)
	Text.show(left.Legende, legend)
	for i = 0, 31 do
		local row = rows[i + 1]
		setRow(i, row and row[1], row and row[2], Color3.fromRGB(255, 190, 70))
	end
end

local function drawCounts(counts, width, shots, title)
	local rows = {}
	for i = 0, bit32.lshift(1, width) - 1 do
		local key = ""
		for b = width - 1, 0, -1 do
			key ..= bit32.extract(i, b)
		end
		table.insert(rows, { key, (counts[key] or 0) / shots })
	end
	drawRows(title or L("Messreihe: %d Durchläufe", "Series: %d shots"):format(shots), L("Prozent = so oft wurde dieses Ergebnis gemessen", "Percent = how often this result was measured"), rows)
end

local function drawCircuit()
	for q = 1, N do
		local line = `Q{q} `
		for c = math.max(1, #columns - MAX_COLUMNS + 1), #columns do
			line ..= `-{columns[c][q] or "-"}`
		end
		right[`Q{q}`].Text = line .. "-"
	end
end

local SYMBOLS = {
	CX = { "o", "+" }, CZ = { "o", "Z" }, SWAP = { "x", "x" }, CCX = { "o", "o", "+" }, CP = { "o", "P" },
	SX = { "V" }, RX = { "x" }, RY = { "y" }, RZ = { "z" }, DELAY = { "w" },
}

local function record(op)
	table.insert(ops, op)
	local column = {}
	for i, q in op.q do
		local s = SYMBOLS[op.g]
		column[q] = if s then s[i] else op.g
	end
	-- Gates on different qubits share a column, as in a real circuit diagram
	local last = columns[#columns]
	local free = last ~= nil and #op.q == 1 and op.g ~= "M" and not op.cond
	if free then
		local count, single = 0, true
		for q, s in last do
			count += 1
			single = single and q ~= op.q[1] and s ~= "o" and s ~= "+" and s ~= "M"
		end
		free = single and count > 0
	end
	if free then
		last[op.q[1]] = column[op.q[1]]
	else
		table.insert(columns, column)
	end
	drawCircuit()
end

local function flash(color)
	qpu.Color = color
	tween(qpu, { Color = CYAN })
end

local function apply(op)
	Device.exec(state, op, noise(), bits, Rand.next, Rand.measure)
	record(op)
	flash(if op.g == "M" then Color3.new(1, 1, 1) else Color3.fromRGB(200, 120, 255))
	drawLive()
end

local function check()
	if cancelled then
		error(CANCEL)
	end
end

local function pause(seconds)
	task.wait(seconds)
	check()
end

local function reset()
	Device.prepare(state, noise(), Rand.next)
	table.clear(ops)
	table.clear(columns)
	table.clear(bits)
	drawCircuit()
	drawLive()
end

local function readBits(list)
	local s = ""
	for _, q in list do
		s ..= tostring(bits[q] or 0)
	end
	return s
end

-- live = true lets the chart grow while the series is running
local function shoot(circuit, shots, live)
	local drawn = os.clock()
	return Device.run(circuit, shots, noise(), Rand.next, function(counts, done, width)
		pause()
		if live and os.clock() - drawn > 0.4 then
			drawn = os.clock()
			drawCounts(counts, width, done, L("Messreihe: %d von %d", "Series: %d of %d"):format(done, shots))
		end
	end)
end

local function drawSelection()
	local kind = {}
	kind[selection[3]] = CYAN
	kind[selection[2]] = AMBER
	kind[selection[1]] = Color3.fromRGB(130, 95, 45)
	for q = 1, N do
		buttons[`Taste_select_{q}`].Color = if q == selection[3] then Color3.fromRGB(20, 150, 190) else kind[q] or DIM
		right.Chip[`Q{q}`].BackgroundColor3 = kind[q] or DIM
		machine.Bloch[`Q{q}`].Halter.Material = if q == selection[3] then Enum.Material.Neon else Enum.Material.SmoothPlastic
	end
end

local function drawSwitches()
	buttons.Taste_noise.Color = if noisy then ON else OFF
	Text.show(buttons.Taste_noise.Gui.Text, if noisy then L("RAUSCHEN AN", "NOISE ON") else L("RAUSCHEN AUS", "NOISE OFF"))
	buttons.Taste_cooling.Color = if cooling then ON else OFF
	Text.show(buttons.Taste_cooling.Gui.Text, if cooling then L("KÜHLUNG AN", "COOLING ON") else L("KÜHLUNG AUS", "COOLING OFF"))
	Text.show(buttons.Taste_angle.Gui.Text, L("Winkel ", "Angle ") .. ANGLES[angle][1])
	drawStatus()
end

local actions = {}

function actions.select(q)
	local at = table.find(selection, q)
	table.remove(selection, at or 1)
	table.insert(selection, q)
	drawSelection()
	say(L("Ziel: Q%d (blau). Kontrolle: Q%d (orange). TOFFOLI nutzt zusätzlich Q%d.", "Target: Q%d (blue). Control: Q%d (orange). TOFFOLI also uses Q%d."):format(selection[3], selection[2], selection[1]))
end

local INFO = {
	H = L("H: bringt das Qubit in eine Überlagerung aus 0 und 1.", "H: puts the qubit into a superposition of 0 and 1."),
	X = L("X: tauscht 0 und 1, das Quanten-NICHT.", "X: swaps 0 and 1, the quantum NOT."),
	Y = L("Y: tauscht 0 und 1 und dreht dabei die Phase.", "Y: swaps 0 and 1 and also turns the phase."),
	Z = L("Z: dreht die Phase von 1 um 180 Grad.", "Z: turns the phase of 1 by 180 degrees."),
	S = L("S: dreht die Phase von 1 um 90 Grad.", "S: turns the phase of 1 by 90 degrees."),
	T = L("T: dreht die Phase von 1 um 45 Grad.", "T: turns the phase of 1 by 45 degrees."),
	SX = L("Wurzel-X: ein halbes NICHT. Zweimal angewendet ergibt es X.", "Root X: half a NOT. Applied twice, it equals X."),
	RX = L("RX: dreht den Pfeil um die x-Achse.", "RX: rotates the arrow around the x axis."),
	RY = L("RY: dreht den Pfeil um die y-Achse.", "RY: rotates the arrow around the y axis."),
	RZ = L("RZ: dreht den Pfeil um die senkrechte Achse.", "RZ: rotates the arrow around the vertical axis."),
	CX = L("CNOT: Ist die Kontrolle 1, wird das Ziel umgedreht.", "CNOT: if the control is 1, the target gets flipped."),
	CZ = L("CZ: dreht die Phase, wenn beide 1 sind.", "CZ: turns the phase if both are 1."),
	SWAP = L("SWAP: tauscht zwei Qubits. Braucht 3 CNOTs.", "SWAP: swaps two qubits. Needs 3 CNOTs."),
	CCX = L("Toffoli: kippt das Ziel nur, wenn beide Kontrollen 1 sind. Braucht auf dem Chip 6 CNOTs.", "Toffoli: flips the target only if both controls are 1. Needs 6 CNOTs on the chip."),
}
local COUNT = { CX = 2, CZ = 2, SWAP = 2, CCX = 3 }

function actions.gate(name)
	local count = COUNT[name] or 1
	local q = table.move(selection, 4 - count, 3, 1, {})
	local rotation = name == "RX" or name == "RY" or name == "RZ"
	apply({ g = name, q = q, a = if rotation then ANGLES[angle][2] else nil })
	local extra = ""
	if count == 2 and noisy and not Device.linked(q[1], q[2]) then
		extra = L("\nQ%d und Q%d haben keine Leitung, deshalb geht es mit zusätzlichen SWAPs über Q3.", "\nQ%d and Q%d are not connected, so it takes extra SWAPs through Q3."):format(q[1], q[2])
	end
	local turn = if rotation then L(", Winkel ", ", angle ") .. ANGLES[angle][1] else ""
	say(INFO[name] .. L("\nAngewendet auf Q", "\nApplied to Q") .. table.concat(q, ", Q") .. turn .. "." .. extra)
end

function actions.angle()
	angle = angle % #ANGLES + 1
	drawSwitches()
end

function actions.undo()
	if #Device.measured(ops) > 0 then
		say(L("Eine Messung kann man nicht rückgängig machen, das verbietet die Quantenmechanik. Nutze RESET.", "A measurement cannot be undone, quantum mechanics forbids it. Use RESET."))
		return
	end
	local kept = table.clone(ops)
	table.remove(kept)
	reset()
	for _, op in kept do
		Device.exec(state, op, noise(), bits, Rand.next)
		record(op)
	end
	drawLive()
	say(L("Letztes Gatter entfernt, der Schaltkreis lief neu durch.", "Last gate removed, the circuit ran again."))
end

function actions.reset()
	reset()
	say(L("Zurückgesetzt. Wähle Qubits und Gatter oder starte ein Programm.", "Reset. Pick qubits and gates or start a program."))
end

function actions.measure()
	local quantum = Rand.isQuantum()
	apply({ g = "M", q = { 1, 2, 3, 4, 5 } })
	say(L("Gemessen: ", "Measured: ") .. readBits({ 1, 2, 3, 4, 5 })
		.. L("\nDie Überlagerung ist kollabiert.", "\nThe superposition has collapsed.")
		.. (if noisy then L(" Selten liest das Messgerät falsch ab.", " On rare occasions the readout is wrong.") else "")
		.. (if quantum then L("\nZufall: echte Quantenquelle", "\nRandomness: real quantum source") else L("\nZufall: ChaCha20-Generator", "\nRandomness: ChaCha20 generator")))
end

function actions.shots()
	if #ops == 0 then
		say(L("Baue zuerst einen Schaltkreis aus Gattern.", "Build a circuit from gates first."))
		return
	end
	local circuit = table.clone(ops)
	if #Device.measured(circuit) == 0 then
		table.insert(circuit, { g = "M", q = { 1, 2, 3, 4, 5 } })
	end
	say(L("Dein Schaltkreis läuft %d-mal ...", "Your circuit is running %d times ..."):format(SHOTS))
	local counts, width = shoot(circuit, SHOTS, true)
	drawCounts(counts, width, SHOTS)
	say(L("Fertig: %d Durchläufe. So arbeiten echte Quantencomputer: Erst die Statistik verrät das Ergebnis.", "Done: %d shots. This is how real quantum computers work: only the statistics reveal the result."):format(SHOTS))
end

function actions.noise()
	noisy = not noisy
	drawSwitches()
	say(if noisy then L("Rauschen an: Gatterfehler, Messfehler, Zerfall und Wärme wie bei einem echten Chip.", "Noise on: gate errors, readout errors, decay and heat, like on a real chip.") else L("Rauschen aus: perfekter Quantencomputer, den es so noch nicht gibt.", "Noise off: a perfect quantum computer, which does not exist yet."))
end

function actions.cooling()
	cooling = not cooling
	drawSwitches()
	say(if cooling then L("Der Kryostat kühlt auf 15 mK. In echt dauert das Tage, hier etwa 12 Sekunden.", "The cryostat cools down to 15 mK. In reality that takes days, here about 12 seconds.") else L("Kühlung aus! Der Chip wird warm. Über 1,2 K bricht die Supraleitung zusammen.", "Cooling off! The chip warms up. Above 1.2 K superconductivity breaks down."))
end

function actions.qasm()
	if #ops == 0 then
		say(L("Baue zuerst einen Schaltkreis oder starte ein Programm.", "Build a circuit or start a program first."))
		return
	end
	print("[QuantumComputer] OpenQASM 3:\n" .. Programs.qasm(ops))
	say(L("Dein Schaltkreis steht als OpenQASM 3 im Output-Fenster. Das ist eine Standardsprache, die auch Software für echte Quantencomputer versteht.", "Your circuit is in the output window as OpenQASM 3, a standard language that software for real quantum computers understands too."))
end

function actions.program(name)
	local program = Programs.list[name](Rand.integer)
	reset()
	say(program.intro)
	pause(1)
	if program.series then
		local values, rows = {}, {}
		for i, item in program.series do
			table.clear(ops)
			table.clear(columns)
			for _, op in item.ops do
				record(op)
			end
			local counts = shoot(item.ops, program.shots)
			values[i] = program.value(counts, program.shots)
			rows[i] = { item.label, values[i] }
			drawRows(L("%d Messreihen zu je %d", "%d series of %d shots"):format(#program.series, program.shots), L("Prozent = ", "Percent = ") .. program.valueName, rows)
			pause(0.3)
		end
		say((program.report(values)))
		return
	end
	local delay = math.clamp(7 / #program.ops, 0.12, 0.6)
	for _, op in program.ops do
		apply(op)
		pause(delay)
	end
	local list = Device.measured(program.ops)
	local result = readBits(list)
	local live = L("Einzelner Durchlauf: ", "Single run: ") .. result .. ". " .. (if program.live then program.live(result) else "")
	say(live .. L("\nJetzt %d-mal für die Statistik ...", "\nNow %d times for the statistics ..."):format(SHOTS))
	pause(1.5)
	local counts, width = shoot(program.ops, SHOTS, true)
	drawCounts(counts, width, SHOTS)
	say(live .. "\n" .. program.report(counts, SHOTS))
end

local NEEDS_COLD = { gate = true, measure = true, shots = true, program = true, undo = true }

local function press(button)
	local action = button:GetAttribute("Action")
	local home = button:GetAttribute("Home")
	button.CFrame = home * CFrame.new(0, 0, -0.25)
	tween(button, { CFrame = home })
	if busy then
		cancelled = cancelled or action == "reset"
		return
	end
	if NEEDS_COLD[action] and not works() then
		say(L("Zu warm! Ohne Supraleitung gibt es keine Qubits. Schalte die KÜHLUNG an und warte kurz.", "Too warm! Without superconductivity there are no qubits. Turn COOLING on and wait a moment."))
		return
	end
	busy, cancelled = true, false
	local ok, err = pcall(actions[action], button:GetAttribute("Arg"))
	if not ok then
		if err == CANCEL then
			actions.reset()
		else
			warn("[QuantumComputer]", err)
			say(L("Fehler im Programm. Drücke RESET.", "Program error. Press RESET."))
		end
	end
	busy = false
end

for _, button in buttons:GetChildren() do
	local detector = button:FindFirstChildOfClass("ClickDetector")
	if detector then
		button:SetAttribute("Home", button.CFrame)
		detector.MouseClick:Connect(function()
			press(button)
		end)
	end
end

Rand.start(drawStatus)
actions.reset()
drawSelection()
drawSwitches()

-- Time also passes when nobody presses anything: cooling and decoherence
while true do
	local dt = task.wait(TICK)
	local target = if cooling then COLD else ROOM
	if kelvin ~= target then
		local before = works()
		local factor = math.exp(COOL_SPEED * dt)
		kelvin = if cooling then math.max(target, kelvin / factor) else math.min(target, kelvin * factor)
		if works() ~= before and not busy then
			if works() then
				actions.reset()
				say(L("Kalt genug: Der Chip ist wieder supraleitend.", "Cold enough: the chip is superconducting again."))
			else
				say(L("Die Supraleitung ist zusammengebrochen. Alle Qubits sind verloren.", "Superconductivity has broken down. All qubits are lost."))
			end
		end
	end
	if noisy and works() and not busy then
		local jumped = Device.idle(state, SLOWMO * dt, noise(), Rand.next)
		if jumped then
			jumps += 1
			flash(Color3.fromRGB(255, 80, 60))
			if showingLive then
				say(L("Quantensprung! Q%d hat Energie mit der Umgebung ausgetauscht.", "Quantum jump! Q%d exchanged energy with its environment."):format(jumped))
			end
		end
		if showingLive then
			drawLive()
		end
	end
	drawStatus()
end
