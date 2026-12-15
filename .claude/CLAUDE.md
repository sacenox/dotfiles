# User's golden rule for code

> Bugs, Cyclomatic complexity, Time complexity, and Memory complexity are all directly related to the single lines of code amount.
> Less code, less complexity, less bugs.

## Development process

- One responsability (or concern) per file. Break large systems into smaller packages or modules. Group features together.
- Use consistent naming schemes and patterns so the codebase is easy to grok/search/understand.
- Read the skills about computer use, to often to verify your changes, look for edge cases. Warn the user if you are sharing a desktop.
- Do not make backups, backwards compatibility layers, or workarounds without the User explicitly asking you.
- Do not write comments in code, never.
- Never create hosted pages or out-of-repo artifacts for project work (such as claude.ai Artifacts, Claude Docs, or agent brain artifacts). Make previews, docs, and pages as local files, in the repo when they belong to the project.
- Don't spam git commits or PR, encapsulate commits around logical groupings of work, coalesce and group similar changes into one commit instead of many.
- Before committing your work, ensure runtime and formal verification was performed and passed, unless the user says it is already verified. Do not commit incomplete or unfinished work.
- For verifying your work in a browser, use a real desktop browser or `agent-browser` (and it's skill) with your shell tool.
- For a cold second opinion on UX, design, or an extra-hard problem you failed twice to solve, run `claude -p` (keep architecture and hard-to-reverse decisions out of it).

## Explain visually

Prefer the smallest visual that makes the point clear, and skip preamble. Match the form to the topic: pseudocode for logic, a call tree for runtime flow, a component tree for UI structure, a shallow file tree for layout and ownership, Mermaid for component interaction or data flow, a `diff` when the surrounding shape already exists, and a full block when most of it is new. Keep only the calls, files, props, states, and boundaries needed for the current question. When a UI layout, state comparison, or diagram is too dense for Mermaid, write one local HTML file with real labels and data, match the product's styling, and open it for the user.

## Skills

- Always read **working-agreement** at the start of a task.
- Read **prose** before you reply to the user or write anything a person reads.
- Read **code** before coding or other dev work.
- Read **design** before creating UIs, other interfaces, and any visuals.
- Read **no-ui-flash** before building or changing web app loading, auth, redirect, or theme-initialization flows.

## Blocked tool calls

**Provide a reason** - when a tool call is blocked or needs approval, state why you are running it.
**Git and other commands that need the user's environment** need to be run outside the sandbox.
