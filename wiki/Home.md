<a id="wiki-top"></a>

**Hoardmark** keeps raid loot fair across sessions on **World of Warcraft: Forever** (`1.60.1`, Interface `16001`). The Master Looter stages drops and opens a vote for each item; raiders declare **Need**, **Greed**, **Roll**, or **Pass** on the live vote card. Inside Need, the raider holding the lowest **Need counter** — how many Need items they have already won — wins, with ties broken by a replayable random pick; Greed and Roll use that same pick among their voters. Sealing happens automatically at the lock, every vote is public while the draw runs, and the sealed roll is recorded in the History tab on every client.

> [!TIP]
> New to Hoardmark? Start with [Getting Started](Getting-Started) to install the addon, tune scale and safe margins, and run your first draw in minutes.

## Documentation Map

Read the guides in order — each tier builds on the one before it.

| Tier | Page | What It Covers |
| :--- | :--- | :--- |
| **Beginner** | [Getting Started](Getting-Started) | Install the addon, set HUD scale and TV safe margin, and run a first draw |
| **Beginner** | [How Hoardmark Works](How-Hoardmark-Works) | Plain-English guide to the loot flow, voting tiers, the Need counter, and a worked boss example |
| **Practitioner** | [Playing a Draw](Playing-a-Draw) | Heavy Bronze shell, Minimap button, the live vote card with its voters table, controller steps, and commands |
| **Practitioner** | [Standings and Logs](Standings-and-Logs) | The Need counter, Standings Inspector, History, logs, reset, and backups |
| **Advanced** | [Internals](Internals) | FlareUI 6-module engine, wire protocol `HDM2`, profile binding, and draw lifecycle |
| **Master** | [HDM2 Schema](HDM2-Schema) | Wire framing and routing, every message kind and field layout, the voters and history codecs, and replication windows |
| **Master** | [Protocol Whitepaper](Protocol-Whitepaper) | Normative specification for the Need counter, public votes sealed at the lock, roll history, reset and restore, and post-seal handoff |
| **Master** | [Verification](Verification) | LuaJIT test suites, static UI craft checks, simulator scenarios, and in-game smoke list |
| **Master** | [Critique](Critique) | FlareUI design review, heuristic scores, multi-viewport checks, and hardening pass |
| **Design** | [Interface Brief](Hoardmark) | FlareUI surface specification for the tool shell, live vote card, History tab, recovery prompt, and beacon |

## Draw Flow at a Glance

```mermaid
flowchart LR
    Loot([Boss Loot]) --> Queue[Auto-Stage & Start Gate]
    Queue --> Vote[Public Votes on the Live Card: Need / Greed / Roll / Pass]
    Vote --> Seal[Lowest Need Counter Wins & Seals at Lock]
    Seal --> Handoff[(CLOSE Record, History & Handoff Assign / Slot)]
```

## Contributing & Feedback

Spotted a bug or outdated guide? Open an issue in the [Main Repository](../issues) or submit a pull request against the [Hoardmark repository](..).

Item data shown in Hoardmark comes from [ForeverDB.net](https://foreverdb.net).
