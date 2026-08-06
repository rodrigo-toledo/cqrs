# CQRS vs Hexagonal/Clean Architecture — Minimal Examples

Two minimal examples showing CQRS (Command Query Responsibility Segregation)
in **Go** and **Zig**.

## go-cqrs

```
cd go-cqrs && go run . && go test -v ./...
```

Shows **CQRS + Hexagonal (Ports & Adapters)** together:

| Concept | Where |
|---|---|
| **Domain** (aggregate) | `Task` struct — owns invariants like `MarkDone()` |
| **Port** (interface) | `TaskStore` — the contract the domain needs |
| **Adapter** (impl) | `InMemoryStore` — swappable for postgres, etc. |
| **Command side** (write) | `CommandHandler` — mutates via domain logic |
| **Query side** (read) | `QueryHandler` — reads only, no mutations |

**Key insight:** CQRS splits the API by intent (command vs query).  
Hexagonal splits by concern (domain vs infrastructure).  
They complement each other — you can use both.

## zig-cqrs

```
cd zig-cqrs && zig build run && zig build test
```

Same CQRS task manager, plus a **duck typing demo**:

### Duck typing in Zig

Zig has no `interface` keyword. Duck typing is **compile-time structural
typing** via `anytype` and `comptime`:

```zig
fn quack(duck: anytype) []const u8 {
    return duck.quack();  // any type with .quack() works
}
```

- `Mallard` and `RubberDuck` share **no interface** — yet both work.
- Each call site compiles a monomorphised version. If a type doesn't quack,
  you get a **compile error**, not a runtime crash.
- `@hasDecl(T, "method")` can assert duck-type contracts at compile time.
- `@hasField(T, "field")` checks struct shape.

This is how Zig achieves polymorphism without vtables or interfaces — the
compiler checks everything up front for each concrete type.

### Files

| File | Content |
|---|---|
| `src/main.zig` | CQRS task manager + duck typing examples + tests |
| `build.zig` / `build.zig.zon` | Build config (Zig 0.16.0 module system) |
