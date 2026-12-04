# ArenaWarrior

A fast, lightweight **3D First-Person 360° Target Shooter** built with **Godot Engine 4.7** (Forward+ renderer & Jolt Physics).

![ArenaWarrior Gameplay](ArenaWarrior.png)

## Features

- **360° Arena Spawner** — Keeps 6 non-overlapping targets active around the arena at varying distances and heights, automatically respawning replacements as you clear them.
- **Stationary & Moving Targets** — Combines static targets with smoothly strafing and bobbing targets for flicking and tracking practice.
- **Bullseye Precision Scoring** — Frame-accurate hitscan raycasting with radial hit detection:
  - **Bullseye (Gold Center)**: `250 pts`
  - **Outer Ring**: `100 pts`
- **Responsive Shooting & Live HUD** — Procedural gun recoil, 3D impact sparks, dynamic hit-marker crosshair, and a live stats panel tracking **Score**, **Hits / Shots**, **Accuracy %**, and **Bullseyes**.

## Controls

| Input | Action |
| :--- | :--- |
| `W` `A` `S` `D` | Move |
| `Mouse` | Aim / Look around |
| `Space` | Jump |
| `Left Mouse Button` | Shoot (or re-lock mouse when unlocked) |
| `R` | Reset score & accuracy stats |
| `Esc` | Unlock mouse cursor |

## Project Structure

- `project.godot` — Engine settings, Jolt Physics configuration, and input bindings.
- `world.tscn` / `world.gd` — Walled 360° arena, sky lighting, 10m/16m floor distance rings, target spawner, and HUD.
- `player.gd` — First-person character movement, mouse capture handling, hitscan firing, and procedural recoil.
- `target.tscn` / `target.gd` — Reusable 3-ring target with pop-in/out animations, movement logic, and bullseye detection.

## Getting Started

1. Install **[Godot Engine 4.7+](https://godotengine.org/)**.
2. Clone this repository:
   ```bash
   git clone https://github.com/Nddip2002/ArenaWarrior.git
   ```
3. Open Godot, click **Import**, select `project.godot`, and press **F5** to play.
