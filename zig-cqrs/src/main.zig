const std = @import("std");
const Io = std.Io;

// ============================================================
// CQRS — TASK MANAGER
// ============================================================
// Commands mutate state (write). Queries read state.
// They use separate handlers — that's the core of CQRS.

const Status = enum { todo, done };

const Task = struct {
    id: []const u8,
    title: []const u8,
    status: Status,
};

const TaskList = std.ArrayList(Task);

// ---- Commands (write side data) ----
const CreateTask = struct { id: []const u8, title: []const u8 };
const MarkDone = struct { id: []const u8 };

const Command = union(enum) {
    create: CreateTask,
    done: MarkDone,
};

// ---- Queries (read side data) ----
const GetTask = struct { id: []const u8 };
const ListTasks = struct { _: u8 = 0 };

const Query = union(enum) {
    get: GetTask,
    list: ListTasks,
};

const QueryResponse = union(enum) {
    task: Task,
    tasks: TaskList,
    empty: void,
};

// ---- Write Model ----
const CommandHandler = struct {
    tasks: std.StringHashMap(Task),
    arena: std.heap.ArenaAllocator,

    pub fn init(allocator: std.mem.Allocator) CommandHandler {
        return .{
            .tasks = std.StringHashMap(Task).init(allocator),
            .arena = std.heap.ArenaAllocator.init(allocator),
        };
    }

    pub fn deinit(self: *CommandHandler) void {
        self.tasks.deinit();
        self.arena.deinit();
    }

    pub fn handle(self: *CommandHandler, cmd: Command) !void {
        switch (cmd) {
            .create => |c| return self.createTask(c),
            .done => |c| return self.markDone(c),
        }
    }

    fn createTask(self: *CommandHandler, c: CreateTask) !void {
        if (self.tasks.contains(c.id)) return error.AlreadyExists;
        const id_dup = try self.arena.allocator().dupe(u8, c.id);
        const title_dup = try self.arena.allocator().dupe(u8, c.title);
        try self.tasks.put(id_dup, .{
            .id = id_dup,
            .title = title_dup,
            .status = .todo,
        });
    }

    fn markDone(self: *CommandHandler, c: MarkDone) !void {
        var t = self.tasks.getPtr(c.id) orelse return error.NotFound;
        t.status = .done;
    }
};

// ---- Read Model ----
const QueryHandler = struct {
    tasks: std.StringHashMap(Task),
    arena: std.heap.ArenaAllocator,

    pub fn init(allocator: std.mem.Allocator) QueryHandler {
        return .{
            .tasks = std.StringHashMap(Task).init(allocator),
            .arena = std.heap.ArenaAllocator.init(allocator),
        };
    }

    pub fn deinit(self: *QueryHandler) void {
        self.tasks.deinit();
        self.arena.deinit();
    }

    pub fn project(self: *QueryHandler, source: *const CommandHandler) !void {
        self.tasks.clearRetainingCapacity();
        _ = self.arena.reset(.free_all);

        var it = source.tasks.iterator();
        while (it.next()) |entry| {
            const id_dup = try self.arena.allocator().dupe(u8, entry.key_ptr.*);
            const title_dup = try self.arena.allocator().dupe(u8, entry.value_ptr.title);
            try self.tasks.put(id_dup, .{
                .id = id_dup,
                .title = title_dup,
                .status = entry.value_ptr.status,
            });
        }
    }

    pub fn handle(self: *QueryHandler, query: Query) QueryResponse {
        return switch (query) {
            .get => |q| blk: {
                const t = self.tasks.get(q.id) orelse return .empty;
                break :blk .{ .task = t };
            },
            .list => blk: {
                var list = TaskList.empty;
                var it = self.tasks.iterator();
                while (it.next()) |entry| {
                    list.append(self.arena.allocator(), entry.value_ptr.*) catch return .empty;
                }
                break :blk .{ .tasks = list };
            },
        };
    }
};

// ============================================================
// DUCK TYPING IN ZIG — compile-time structural typing
// ============================================================
// Zig has no `interface` keyword. Duck typing is achieved
// via `anytype` and `comptime` — checked at compile time.

// -- Example 1: `anytype` accepts anything that quacks right --
fn quack(duck: anytype) []const u8 {
    return duck.quack();
}

const Mallard = struct {
    pub fn quack(_: @This()) []const u8 {
        return "Mallard: quack!";
    }
};

const RubberDuck = struct {
    pub fn quack(_: @This()) []const u8 {
        return "RubberDuck: squeak!";
    }
};
// Mallard and RubberDuck share NO interface, yet both work with quack().

// -- Example 2: Self-dispatching commands (duck-typed CQRS) --
// dispatch() works with any handler that has `process(cmd)`.
// Each call compiles a monomorphised version for that concrete type.
fn dispatch(handler: anytype, cmd: anytype) !void {
    try handler.process(cmd);
}

const Increment = struct { delta: i32 };
const Decrement = struct { delta: i32 };

// Handler types don't share an interface — they just need `process`
const IncHandler = struct {
    value: i32,
    pub fn process(self: *IncHandler, cmd: Increment) !void {
        self.value += cmd.delta;
    }
};

const DecHandler = struct {
    value: i32,
    pub fn process(self: *DecHandler, cmd: Decrement) !void {
        self.value -= cmd.delta;
    }
};

// -- Example 3: Compile-time duck-type checking with @hasDecl --
fn requireQuack(comptime T: type) void {
    if (!@hasDecl(T, "quack")) {
        @compileError(@typeName(T) ++ " does not quack — rejected!");
    }
}

// Example 4: Check that a struct has specific fields at compile time
fn requireIdAndData(comptime T: type) void {
    if (!@hasField(T, "id") or !@hasField(T, "data")) {
        @compileError(@typeName(T) ++ " must have 'id' and 'data' fields");
    }
}

// -- Example 5: Duck-typed logger — works with any Writer --
// Any type with writeAll([]const u8) works.
// std.Io.Writer has it, so do custom writer types.
fn log(writer: *Io.Writer, msg: []const u8) Io.Writer.Error!void {
    try writer.writeAll(msg);
    try writer.writeAll("\n");
}

// ============================================================
// MAIN
// ============================================================
pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena;

    var stdout_buf: [1024]u8 = undefined;
    var stdout_w: Io.File.Writer = .init(.stdout(), io, &stdout_buf);
    const stdout = &stdout_w.interface;

    // --- CQRS demo ---
    try stdout.writeAll("=== CQRS Demo ===\n");

    var cmd_handler = CommandHandler.init(arena.allocator());
    defer cmd_handler.deinit();
    var qry_handler = QueryHandler.init(arena.allocator());
    defer qry_handler.deinit();

    try cmd_handler.handle(.{ .create = .{ .id = "1", .title = "Learn CQRS" } });
    try cmd_handler.handle(.{ .create = .{ .id = "2", .title = "Learn Zig duck typing" } });
    try cmd_handler.handle(.{ .done = .{ .id = "1" } });

    try qry_handler.project(&cmd_handler);

    const r = qry_handler.handle(.{ .get = .{ .id = "1" } });
    switch (r) {
        .task => |t| try stdout.print("  task: {s} — {s} [{s}]\n", .{
            t.id, t.title, @tagName(t.status),
        }),
        else => {},
    }

    const all = qry_handler.handle(.{ .list = .{} });
    switch (all) {
        .tasks => |list| {
            try stdout.print("  all tasks:\n", .{});
            for (list.items) |t| {
                try stdout.print("    {s}: {s} [{s}]\n", .{
                    t.id, t.title, @tagName(t.status),
                });
            }
        },
        else => {},
    }

    // --- Duck typing demo ---
    try stdout.writeAll("\n=== Duck Typing Demo ===\n");

    const mallard = Mallard{};
    const rubber = RubberDuck{};
    try stdout.print("  {s}\n", .{quack(mallard)});
    try stdout.print("  {s}\n", .{quack(rubber)});

    var inc = IncHandler{ .value = 0 };
    try dispatch(&inc, Increment{ .delta = 5 });
    var dec = DecHandler{ .value = inc.value };
    try dispatch(&dec, Decrement{ .delta = 2 });
    try stdout.print("  counter after +5 -2 = {d}\n", .{dec.value});

    var aw = Io.Writer.Allocating.init(arena.allocator());
    try log(&aw.writer, "hello from duck-typed logger!");
    try stdout.print("  logged: {s}\n", .{aw.writer.buffer[0..aw.writer.end]});

    try stdout.writeAll("\nZig duck typing = compile-time checked structural typing.\n");
    try stdout.flush();
}

// ============================================================
// TESTS (run with `zig build test`)
// ============================================================

test "cqrs: create and query a task" {
    const alloc = std.testing.allocator;

    var cmd = CommandHandler.init(alloc);
    defer cmd.deinit();
    var qry = QueryHandler.init(alloc);
    defer qry.deinit();

    try cmd.handle(.{ .create = .{ .id = "1", .title = "test task" } });
    try qry.project(&cmd);

    const r = qry.handle(.{ .get = .{ .id = "1" } });
    try std.testing.expect(r == .task);
    try std.testing.expectEqualStrings("test task", r.task.title);
}

test "cqrs: duplicate create fails" {
    const alloc = std.testing.allocator;

    var cmd = CommandHandler.init(alloc);
    defer cmd.deinit();

    try cmd.handle(.{ .create = .{ .id = "1", .title = "first" } });
    const err = cmd.handle(.{ .create = .{ .id = "1", .title = "second" } });
    try std.testing.expectEqual(error.AlreadyExists, err);
}

test "cqrs: mark done" {
    const alloc = std.testing.allocator;

    var cmd = CommandHandler.init(alloc);
    defer cmd.deinit();
    var qry = QueryHandler.init(alloc);
    defer qry.deinit();

    try cmd.handle(.{ .create = .{ .id = "1", .title = "task" } });
    try cmd.handle(.{ .done = .{ .id = "1" } });
    try qry.project(&cmd);

    const r = qry.handle(.{ .get = .{ .id = "1" } });
    try std.testing.expectEqual(Status.done, r.task.status);
}

test "duck typing: anytype function works with different types" {
    const mallard = Mallard{};
    const rubber = RubberDuck{};
    _ = quack(mallard);
    _ = quack(rubber);
}

test "duck typing: dispatch works with different commands" {
    var inc = IncHandler{ .value = 0 };
    try dispatch(&inc, Increment{ .delta = 10 });
    var dec = DecHandler{ .value = inc.value };
    try dispatch(&dec, Decrement{ .delta = 3 });
    try std.testing.expectEqual(@as(i32, 7), dec.value);
}

test "duck typing: compile-time checker @hasDecl" {
    requireQuack(Mallard);
}

test "duck typing: compile-time field checker" {
    requireIdAndData(struct { id: i32, data: []const u8 });
}

test "duck typing: log works with Allocating writer" {
    const alloc = std.testing.allocator;
    var aw = Io.Writer.Allocating.init(alloc);
    defer aw.deinit();

    try log(&aw.writer, "quack");
    try std.testing.expectEqualStrings("quack\n", aw.writer.buffer[0..aw.writer.end]);
}
