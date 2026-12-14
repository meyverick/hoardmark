<a id="wiki-top"></a>

**Hoardmark** keeps raid loot fair across sessions on **World of Warcraft: Forever** (`1.60.1`, Interface `16001`). The Master Looter stages drops and opens a private vote for each item; raiders declare **Need**, **Greed**, **Roll**, or **Pass**; Hoardmark runs a weighted Need ticket draw from session Item Points (`IP`), prices contested Need wins at seal from competition and owned gear, and logs a verifiable audit record.

> [!TIP]
> New to Hoardmark? Start with [Getting Started](Getting-Started) to install the addon, tune scale and safe margins, and run your first draw in minutes.

## Documentation Map

Read the guides in order — each tier builds on the one before it.

| Tier | Page | What It Covers |
| :--- | :--- | :--- |
| **Beginner** | [Getting Started](Getting-Started) | Install the addon, set HUD scale and TV safe margin, and run a first draw |
| **Beginner** | [How Hoardmark Works](How-Hoardmark-Works) | Plain-English guide to the loot flow, voting tiers, Need tickets, seal-time cost, and a worked boss example |
| **Practitioner** | [Playing a Draw](Playing-a-Draw) | Heavy Bronze shell, Minimap button, dark bronze vote overlay, private voting, and commands |
| **Practitioner** | [Standings and Logs](Standings-and-Logs) | Session `IP`, Need tickets, seal-time pricing, Standings Inspector, logs, and export |
| **Advanced** | [Internals](Internals) | FlareUI 6-module engine, wire protocol `HDM1`, profile binding, and draw lifecycle |
| **Master** | [HDM1 Schema](HDM1-Schema) | `LVR1:` import/export envelopes, golden vectors, and wire field layouts |
| **Master** | [Protocol Whitepaper](Protocol-Whitepaper) | Normative specification for session `IP`, weighted tickets, seal-time pricing, peer audit, and post-seal handoff |
| **Master** | [Verification](Verification) | LuaJIT test suites, static UI craft checks, simulator scenarios, and in-game smoke list |
| **Master** | [Critique](Critique) | FlareUI design review, heuristic scores, multi-viewport checks, and hardening pass |
| **Design** | [Interface Brief](Hoardmark) | FlareUI surface specification for the tool shell, vote overlay, recovery prompt, and beacon |

## Draw Flow at a Glance

```mermaid
flowchart LR
    Loot([Boss Loot]) --> Queue[Auto-Stage & ML Verify]
    Queue --> Vote[Private Whisper Votes: Need / Greed / Roll / Pass]
    Vote --> Seal[Weighted Ticket Draw & Seal-Time Pricing]
    Seal --> Handoff[(CLOSE Audit & 1-Click Assign / Trade)]
```

## Contributing & Feedback

Spotted a bug or outdated guide? Open an issue in the [Main Repository](../issues) or submit a pull request against the [Hoardmark repository](..).

Item data shown in Hoardmark comes from [ForeverDB.net](https://foreverdb.net).
