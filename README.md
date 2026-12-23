# Need For Velocity

An arcade stunt driver set in neon Solara Bay, with an old biplane on the beach that takes you somewhere much worse. Made with Godot 4.7; every model, texture and sound is generated in code.

| Solara Bay | 1917 |
|---|---|
| ![Miami](docs/miami.jpg) | ![1917](docs/1917.jpg) |

## Play

Linux (x86_64): `./play.sh`. The first run downloads a portable Godot into the project folder.

Windows / macOS: install [Godot 4.7.2](https://godotengine.org/download/archive/) and open `project.godot`, then press F5. (Only tested on Linux so far.)

## Two players over wifi

1. Both players start the game on the same network and press **N**.
2. One picks **HOST A GAME**. The other clicks the game when it appears, or types the host's address.
3. Press **N** again to start a **Stunt Duel** (best score in 3 minutes) or a **1917 Dogfight** (first to 5).

On Linux with ufw, hosting asks for your password once, opens UDP port 24817 to your own network only, and closes it again when the game ends. With any other firewall, allow UDP 24817 on the host yourself (and 24818 on the joining computer if the game does not show up in the list). Guest wifi networks often block players from seeing each other. Pedestrians are not shared: each player has their own.

## Controls

| Car | |
|---|---|
| WASD / Space / Shift | drive / drift / boost |
| W S, A D, Q E in the air | flip, spin, roll |
| E / F / H / R | get out / hop / honk / reset |
| P / 1-6 | free play (maxed car, endless boost, no penalties) / jump to a spot |
| B | nuke |
| N / M | multiplayer (works anywhere) / infinite money |

| Plane | |
|---|---|
| Shift / Ctrl | throttle |
| S W, A D, Q E | pitch, roll, rudder |
| Space / R / V | guns / clear a jam / cockpit |
| T / G / B | aimbot / autopilot / nuke (one per flight, land for another) |

Press **F1** in the game for a drawn keyboard with every control. When your friend gets out of their car, walk up to it and press **E** to steal it.

## Tests

`./test.sh` drives scripted stunts, flights and a real two-process network match, all in parallel.
