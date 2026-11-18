---
okf_version: "0.2"
type: WikiPage
title: "Hoardmark: Documentation"
tier: beginner
generated: { by: "agent:coding-agent", at: "2026-11-14T00:00:00Z" }
status: stable
---

# Hoardmark Documentation

Hoardmark keeps raid loot fair across raid nights on World of Warcraft: Forever (patch 1.60.1). The Master Looter stages drops and starts a vote for each one, the group declares Need, Specs, Profession or Roll, the addon elects a winner by earned Effort and spent Item Points, and the Master Looter validates the award. Standings persist from night to night.

Read the pages in order: each one assumes the one before it.

| Level | Page | What it gives you |
| --- | --- | --- |
| Beginner | [Getting Started](Getting-Started.md) | Install the addon, set HUD scale/palette, and run a first draw |
| Practitioner | [Playing a Draw](Playing-a-Draw.md) | The Projected HUD shell, Beacon, native loot-roll vote strip, combat muting, and commands |
| Practitioner | [Standings and Logs](Standings-and-Logs.md) | EP and IP, focused-raider action strip, inline sub-pages, logs, and export |
| Advanced | [Internals](Internals.md) | The 8-template HUD engine, modules, wire format, and model/view split |
| Master | [HDM1 Schema](HDM1-Schema.md) | The import and export envelopes and their vectors for the external tool |
| Master | [Verification](Verification.md) | LuaJIT suites, ui-craft checks, simulator scenarios/gaps, and in-game smoke list |
| Master | [Critique](Critique.md) | The design review: scores, findings, and projected HUD hardening |

## Interface brief

| Surface | Mode | Brief |
| --- | --- | --- |
| Tool window (five tabs, two inline sub-pages) and peripheral vote strip | Projected HUD | [Hoardmark](Hoardmark.md) |

Item data shown in Hoardmark comes from [ForeverDB.net](https://foreverdb.net) (attribution field in the Settings tab).
