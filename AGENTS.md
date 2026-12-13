# Reflex project instructions

## Project record

Read [the project spec and communication log](docs/project-spec.md) before making project changes. It records user requirements, feedback, decisions, and verification status. Use [the original PRD](VibeKey-PRD.md) as the functional and acceptance baseline.

Keep the project spec current as the user provides feedback, changes a requirement, or makes a decision. Record the request, update the applicable requirement, and record verified outcomes and pending work. Link to the dedicated audit, architecture, or acceptance document for technical details.

## Interface design

Use [Apple Design Skill](https://github.com/dickwu/apple-design-skill/blob/244c4464ceac61de5aedbf5e406fe4734bade999/SKILL.md) for every Reflex UI change. Read its macOS references for the components being changed.

- Treat the main window as a compact native macOS button-to-shortcut mapper. Use the original VibeKey screenshots under docs as the project reference for density, shortcut keycaps, the add-button card, and the footer.
- Use standard macOS windows, menus, controls, system type, and semantic colors. Put general options, device monitoring, and diagnostics in the Settings window. Open detailed rule editing from the rule that owns it.
- Make controls work with keyboard focus, provide meaningful accessibility names, and check light and dark appearance. Limit motion and respect Reduce Motion. Use color and effects sparingly around the button-to-shortcut flow.
- Keep new user-facing text in both Simplified Chinese and English. Simplified Chinese is the default.
