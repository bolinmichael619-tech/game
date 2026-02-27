# Path B — Unity-First Execution Plan

You selected **Path B** (Unity production tooling now).

## 0) One-time setup

Run from this repo:

```bash
./tools/path_b_setup.sh /absolute/path/to/your/unity/project
```

This copies the editor tool into your Unity project:

- `Assets/Editor/AIAssistantWindow.cs`

## 1) Open Unity and launch the tool

Menu:

- `Tools -> Ironbound -> AI Assistant`

Configure:

- API URL
- Model
- API key

## 2) Use phases in strict order

### Phase 1 (safe generation loop)

- Set target file path
- Prompt for one class/function only
- Generate draft
- Review diff preview
- Apply

Rule: keep each apply under ~200 lines to reduce regression risk.

### Phase 2 (error-fix loop)

- Refresh compiler errors
- Set fix target path
- Auto-fix target file
- Review in Phase 1 diff and apply

Rule: fix one file at a time.

### Phase 3 (quality gates)

- Run EditMode tests after each apply batch
- Build Player at milestone checkpoints

Rule: never stack >3 applies without tests/build.

### Phase 4 (domain scaffolding)

- Generate province seed JSON
- Generate event template JSON
- Commit generated data separately from code changes

## 3) Daily operating checklist

1. Pull latest branch
2. Use Phase 1/2 for one scoped change
3. Run Phase 3 tests/build hooks
4. Commit
5. Repeat

## 4) First sprint target (recommended)

Implement one vertical slice only:

- Province click -> select destination
- Travel action consumes campaign day
- Event/chronicle update emitted

Do not expand tool surface until this loop works end-to-end.
