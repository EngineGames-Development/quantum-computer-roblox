--!optimize 2
-- Randomness in two layers:
-- 1. Bytes from a public quantum random number generator (needs "Allow HTTP Requests")
-- 2. ChaCha20 generator, fed with timing jitter and, if available, the quantum bytes
-- Live measurements consume real quantum bytes. Both layers are combined with XOR.
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local URL = "https://lfdr.de/qrng_api/qrng?length=1024&format=HEX"
local REFILL_BELOW, FETCH_EVERY, RETRY_EVERY = 512, 10, 30

local Q = { pool = {}, used = 0, received = 0 }
local key = table.create(8, 0)
local counter = 0
local block, position = {}, 17

local bxor, lrotate, bor = bit32.bxor, bit32.lrotate, bit32.bor

local function add(a, b)
	return bor(a + b, 0)
end

local function quarter(s, a, b, c, d)
	s[a] = add(s[a], s[b]) s[d] = lrotate(bxor(s[d], s[a]), 16)
	s[c] = add(s[c], s[d]) s[b] = lrotate(bxor(s[b], s[c]), 12)
	s[a] = add(s[a], s[b]) s[d] = lrotate(bxor(s[d], s[a]), 8)
	s[c] = add(s[c], s[d]) s[b] = lrotate(bxor(s[b], s[c]), 7)
end

function Q.chacha(k, count, n1, n2, n3)
	local init = { 0x61707865, 0x3320646e, 0x79622d32, 0x6b206574, k[1], k[2], k[3], k[4], k[5], k[6], k[7], k[8], count, n1, n2, n3 }
	local s = table.clone(init)
	for _ = 1, 10 do
		quarter(s, 1, 5, 9, 13) quarter(s, 2, 6, 10, 14) quarter(s, 3, 7, 11, 15) quarter(s, 4, 8, 12, 16)
		quarter(s, 1, 6, 11, 16) quarter(s, 2, 7, 12, 13) quarter(s, 3, 8, 9, 14) quarter(s, 4, 5, 10, 15)
	end
	for i = 1, 16 do
		s[i] = add(s[i], init[i])
	end
	return s
end

-- Mixes data into the key; the old key cannot be recovered afterwards
local function absorb(words)
	for i = 1, #words, 8 do
		for j = 1, 8 do
			key[j] = bxor(key[j], words[i + j - 1] or 0)
		end
		local out = Q.chacha(key, 0, 1, 0, 0)
		for j = 1, 8 do
			key[j] = out[j]
		end
	end
	position = 17
end

local function u32()
	if position > 16 then
		counter = (counter + 1) % 2 ^ 32
		block = Q.chacha(key, counter, 0, 0, 0)
		position = 1
	end
	position += 1
	return block[position - 1]
end

-- Fast random number from [0,1) with 53 bits
function Q.next()
	return (u32() * 2097152 + bit32.rshift(u32(), 11)) / 9007199254740992
end

function Q.integer(low, high)
	return low + math.floor(Q.next() * (high - low + 1))
end

-- Randomness for a live measurement: 4 quantum bytes, if available
function Q.measure()
	local pool = Q.pool
	if #pool < 4 then
		return Q.next()
	end
	local word = 0
	for _ = 1, 4 do
		word = word * 256 + table.remove(pool)
	end
	Q.used += 4
	return bxor(word, u32()) / 4294967296
end

function Q.isQuantum()
	return #Q.pool >= 4
end

function Q.feed(hex)
	assert(type(hex) == "string" and #hex >= 64 and #hex % 2 == 0 and not hex:find("%X"), "ungueltige Antwort")
	local words, half = {}, #hex // 16 * 8
	for i = 1, half, 8 do -- first half: reseed ChaCha20
		table.insert(words, tonumber(hex:sub(i, i + 7), 16))
	end
	absorb(words)
	for i = half + 1, #hex, 2 do -- second half: used directly for measurements
		table.insert(Q.pool, tonumber(hex:sub(i, i + 1), 16))
	end
	Q.received += #hex // 2
end

local function jitter()
	local t = os.clock()
	local guid = HttpService:GenerateGUID(false):gsub("-", "")
	local words = { bor(math.floor(t * 1e7) % 2 ^ 32, 0), bor(DateTime.now().UnixTimestampMillis % 2 ^ 32, 0) }
	for i = 1, 32, 8 do
		table.insert(words, tonumber(guid:sub(i, i + 7), 16))
	end
	absorb(words)
end

function Q.start(onChange)
	task.spawn(function()
		while true do
			local wait = FETCH_EVERY
			if #Q.pool < REFILL_BELOW then
				local ok, err = pcall(function()
					Q.feed(HttpService:JSONDecode(HttpService:GetAsync(URL, true)).qrn)
				end)
				Q.lastError = if ok then nil else tostring(err)
				wait = if ok then FETCH_EVERY else RETRY_EVERY
				onChange()
			end
			task.wait(wait)
		end
	end)
	task.spawn(function()
		while true do
			RunService.Heartbeat:Wait()
			jitter()
			task.wait(1)
		end
	end)
end

for _ = 1, 8 do
	jitter()
end

return Q
