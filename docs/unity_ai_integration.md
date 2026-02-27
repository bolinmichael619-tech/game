# Unity AI Integration (Phased)

This repo now includes a ready-to-drop Unity editor tool:

- `unity/Assets/Editor/AIAssistantWindow.cs`

Open in Unity from:

- `Tools -> Ironbound -> AI Assistant`

## Phase 1 — Prompt -> Script -> Diff -> Apply

- Enter a target file path (e.g. `Assets/Scripts/Combat/MySystem.cs`)
- Enter prompt
- Click **Generate Draft**
- Review line-level diff preview
- Click **Apply To File**

## Phase 2 — Console Error Auto-Fix

- Click **Refresh Compiler Errors**
- Set **Fix Target Path**
- Click **Auto-Fix Target File**
- Review generated output in Phase 1 and apply

Error sources:
- Compilation callback (`CompilationPipeline.assemblyCompilationFinished`)
- Unity Editor log scan fallback (`error CS` lines)

## Phase 3 — Tests + Build Hooks

- **Run EditMode Tests** button triggers TestRunner API
- **Build Player** builds enabled Build Settings scenes to configured output

## Phase 4 — Domain Tools

- Generate province seed JSON (`id`, `population`, `danger`, `faith`, etc.)
- Generate event template JSON (`war_declared`, `necromancer_rises`, etc.)

## Setup

1. Put your API endpoint/model/key in the top section of the window.
2. Recommended endpoint compatibility: OpenAI chat completions shape.
3. Store real key through environment + editor script in production (not plaintext prefs) if required by your security policy.

## Safety

- Always review generated diffs before apply.
- Keep deterministic logic expectations explicit in prompts.
- Commit in small chunks and run tests/build after each apply.
