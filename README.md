# Quantum Computer for Roblox

![Quantum Computer](images/thumbnail.png)

A playable 5-qubit quantum computer in Roblox. It is a simulation for learning and fun: the quantum math is real, the hardware is not.

**[Play it on Roblox](https://www.roblox.com/games/77932070887484)**

## Features

- Exact state vector simulation of 5 qubits with 14 quantum gates
- 12 programs: Bell pair, GHZ, quantum dice, Grover, teleportation, superdense coding, Bernstein-Vazirani, quantum Fourier transform, Shor (15 = 3 x 5), error correction, CHSH Bell test and T1 measurement
- A chip model with gate errors, readout errors, decay, dephasing, limited connectivity and a cryostat you can switch off
- Randomness from a public quantum random number generator, with a ChaCha20 generator as fallback
- Bloch spheres, a live state view, a circuit diagram and OpenQASM 3 export
- German and English, chosen automatically for each player

## Install

### With Rojo

With [Rojo](https://rojo.space) installed, build a place file and open it in Roblox Studio:

```
rojo build -o QuantumComputer.rbxl
```

### By hand

1. In Studio, right-click `Workspace`, choose *Insert from File* and pick `assets/QuantumComputer.rbxm`.
2. Copy the files from `src/server` into `ServerScriptService`. `QuantumController` is a `Script`, all others are `ModuleScript`s.
3. Copy `src/client/QuantumLanguage.client.luau` into `StarterPlayer.StarterPlayerScripts` as a `LocalScript`.
4. Name the scripts like the files, without the endings.
5. Optional: turn on *Allow HTTP Requests* in the experience settings to use the quantum random source.

## Code

| File | Purpose |
| --- | --- |
| `QuantumSim` | State vector, gates and projective measurement |
| `QuantumDevice` | Chip model: noise, temperature, routing and gate decomposition |
| `QuantumRandom` | Quantum random bytes and ChaCha20 |
| `QuantumPrograms` | The 12 programs and the OpenQASM 3 export |
| `QuantumText` | Bilingual texts |
| `QuantumController` | Connects the console, screens and cryostat to the chip |
| `QuantumLanguage` | Shows each player their language |

Some instance names in the model are German, for example `Konsole` (console) and `Kryostat` (cryostat). The scripts rely on these names.

## External service

If HTTP requests are allowed, the server fetches random bytes from `https://lfdr.de/qrng_api/qrng`. No player data is sent. This service is not part of this project and has its own terms.

## License

[MIT](LICENSE)
