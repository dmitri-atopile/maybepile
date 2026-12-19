const std = @import("std");

// objects have a user-defined type name
pub const ObjectType = []const u8;

// type of a value
pub const Type = union(enum) { number: void, boolean: void, string: void, object: ObjectType };

pub fn typesEqual(t0: Type, t1: Type) bool {
    switch (t0) {
        .number => switch (t1) {
            .number => return true,
            else => return false,
        },
        .boolean => switch (t1) {
            .boolean => return true,
            else => return false,
        },
        .string => switch (t1) {
            .string => return true,
            else => return false,
        },
        .object => |o0| switch (t1) {
            .object => |o1| {
                return std.mem.eql(u8, o0, o1);
            },
            else => return false,
        },
    }
}

// variable is user-defined name
pub const Variable = []const u8;

// variable path allows indexing into contained objects
pub const VariablePath = []const Variable;

pub fn variablePathsEqual(vp0: VariablePath, vp1: VariablePath) bool {
    if (vp0.len != vp1.len) {
        return false;
    }

    for (vp0, vp1) |v0, v1| {
        if (!std.mem.eql(u8, v0, v1)) return false;
    }

    return true;
}

pub fn dupeVariablePath(allocator: std.mem.Allocator, vp: VariablePath) error{OutOfMemory}!VariablePath {
    var new_vp = try allocator.alloc(Variable, vp.len);
    for (vp, 0..) |v, n| {
        new_vp[n] = try allocator.dupe(u8, v);
    }

    // for (new_vp) |s| {
    //     std.debug.print("{s}.", .{s});
    // }
    // std.debug.print("\n", .{});

    return new_vp;
}

pub fn variablePathToString(vp: VariablePath, allocator: std.mem.Allocator) error{OutOfMemory}![]const u8 {
    var full = try allocator.alloc(u8, 0);
    for (vp) |s| {
        const next = try std.fmt.allocPrint(allocator, "{s}.{s}", .{ full, s });
        allocator.free(full);
        full = next;
    }
    return full;
}

// value is either a raw number, or variable path
// can have a variable path point to a number
pub const Value = union(enum) {
    number: f64,
    boolean: bool,
    string: []const u8,
    path: VariablePath,
};

pub fn valuesEqual(v0: Value, v1: Value) bool {
    switch (v0) {
        .number => |n0| {
            switch (v1) {
                .number => |n1| return n0 == n1,
                else => return false,
            }
        },
        .boolean => |b0| {
            switch (v1) {
                .boolean => |b1| return b0 == b1,
                else => return false,
            }
        },
        .string => |s0| {
            switch (v1) {
                .string => |s1| return std.mem.eql(u8, s0, s1),
                else => return false,
            }
        },
        .path => |p0| {
            switch (v1) {
                .path => |p1| return variablePathsEqual(p0, p1),
                else => return false,
            }
        },
    }
}

pub fn valueToString(v: Value, allocator: std.mem.Allocator) error{OutOfMemory}![]const u8 {
    switch (v) {
        .number => |n| {
            return try std.fmt.allocPrint(allocator, "{}", .{n});
        },
        .boolean => |b| {
            if (b) {
                return allocator.dupe(u8, "true");
            } else {
                return allocator.dupe(u8, "false");
            }
        },
        .string => |s| {
            return allocator.dupe(u8, s);
        },
        .path => |p| {
            return try variablePathToString(p, allocator);
        },
    }
}

// parmaeters
pub const Parameters = std.StringHashMapUnmanaged(Type);

// constraints
pub const Constraint = union(enum) { equals: struct { Value, Value } };

// object definitions
pub const Object = struct {
    name: ObjectType,
    public_parameters: Parameters,
    private_parameters: Parameters,
    constraints: []const Constraint,
    traits: []const ObjectType
};

pub fn deinitObject(obj: *Object, allocator: std.mem.Allocator) void {
    obj.public_parameters.deinit(allocator);
    obj.private_parameters.deinit(allocator);
}

// programs
pub const Program = std.StringHashMapUnmanaged(Object);

pub fn deinitProgram(prgm: *Program, allocator: std.mem.Allocator) void {
    var it = prgm.valueIterator();
    while (it.next()) |obj| {
        deinitObject(obj, allocator);
    }
    prgm.deinit(allocator);
}

pub fn programPut(allocator: std.mem.Allocator, p: *Program, o: Object) error{OutOfMemory}!void{
    try p.put(allocator, o.name, o);
}

// helper functions

const LookupError = error{ VariablePathNotFound, BaseTypeIsNotObject, ObjectNotFound };

pub fn findObject(object_type: ObjectType, env: Program) LookupError!Object {
    if (env.get(object_type)) |obj| {
        return obj;
    } else {
        return LookupError.ObjectNotFound;
    }
}

pub fn findParameterType(name: Variable, obj: Object) LookupError!Type {
    // std.debug.print("{s} in {s}\n", .{name, obj.name});
    if (obj.public_parameters.get(name)) |typ| {
        return typ;
    } else if (obj.private_parameters.get(name)) |typ| {
        return typ;
    } else {
        return LookupError.VariablePathNotFound;
    }
}

pub fn lookupVariablePathType(vp: VariablePath, obj: Object, env: Program) LookupError!Type {
    if (vp.len == 0) {
        return .{ .object = obj.name };
    } else {
        const param_type = try findParameterType(vp[0], obj);
        switch (param_type) {
            .object => |object_type| {
                return try lookupVariablePathType(vp[1..], try findObject(object_type, env), env);
            },
            else => {
                if (vp.len == 1) {
                    // if do not need to descend any further into path
                    return param_type;
                } else {
                    // otherwise cannot descend further into path
                    return LookupError.BaseTypeIsNotObject;
                }
            },
        }
        // return LookupError.VariablePathNotFound;
    }
}

pub fn lookupValueType(v: Value, obj: Object, env: Program) LookupError!Type {
    switch (v) {
        .number => {
            return .{ .number = {} };
        },
        .boolean => {
            return .{ .boolean = {} };
        },
        .string => {
            return .{ .string = {} };
        },
        .path => |variable_path| {
            return try lookupVariablePathType(variable_path, obj, env);
        },
    }
}

// tests

const expect = std.testing.expect;

const examples = @import("examples.zig");

test {
    std.testing.refAllDecls(@This());
}

test "typesEqual" {
    try expect(typesEqual(.{ .number = {} }, .{ .number = {} }));
    try expect(typesEqual(.{ .boolean = {} }, .{ .boolean = {} }));
    try expect(typesEqual(.{ .string = {} }, .{ .string = {} }));
    try expect(typesEqual(.{ .object = "Resistor" }, .{ .object = "Resistor" }));

    try expect(!typesEqual(.{ .number = {} }, .{ .object = "Resistor" }));
    try expect(!typesEqual(.{ .boolean = {} }, .{ .string = {} }));
    try expect(!typesEqual(.{ .object = "Resistor" }, .{ .number = {} }));
    try expect(!typesEqual(.{ .object = "Resistor" }, .{ .object = "Transistor" }));
    try expect(!typesEqual(.{ .object = "Resistor" }, .{ .string = {} }));
}


test "variablePathsEqual" {
    try expect(variablePathsEqual(&.{ "a", "b", "c" }, &.{ "a", "b", "c" }));
    try expect(!variablePathsEqual(&.{ "a", "b", "c" }, &.{ "x", "y", "z" }));
}

test "valuesEqual" {
    try expect(valuesEqual(.{ .number = 5.0 }, .{ .number = 5.0 }));
    try expect(valuesEqual(.{ .boolean = false }, .{ .boolean = false }));
    try expect(valuesEqual(.{ .string = "abcdefg" }, .{ .string = "abcdefg" }));
    try expect(valuesEqual(.{ .path = &.{ "a", "b", "c" } }, .{ .path = &.{ "a", "b", "c" } }));

    try expect(!valuesEqual(.{ .number = 5.0 }, .{ .number = 5.1 }));
    try expect(!valuesEqual(.{ .boolean = true }, .{ .boolean = false }));
    try expect(!valuesEqual(.{ .string = "abc" }, .{ .string = "abd" }));
    try expect(!valuesEqual(.{ .path = &.{ "a", "b", "c" } }, .{ .path = &.{ "a", "b", "d" } }));
    try expect(!valuesEqual(.{ .number = 5.0 }, .{ .path = &.{ "a", "b", "c" } }));
    try expect(!valuesEqual(.{ .path = &.{ "a", "b", "c" } }, .{ .number = 5.0 }));
    try expect(!valuesEqual(.{ .path = &.{ "a", "b", "c" } }, .{ .string = "abc" }));
}

test "lookup resistor junction" {
    
    var resistor = try examples.resistor(std.testing.allocator);
    defer deinitObject(&resistor, std.testing.allocator);

    var resistor_square_program = try examples.resistorSquareProgram(std.testing.allocator);
    defer deinitProgram(&resistor_square_program, std.testing.allocator);

    try expect(typesEqual(try lookupVariablePathType(&.{"0"}, resistor, resistor_square_program), .{ .object = "Junction" }));
}

test "valueToString" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    try expect(std.mem.eql(u8, try valueToString(.{ .number = 5.6 }, arena.allocator()), "5.6"));
    try expect(std.mem.eql(u8, try valueToString(.{ .boolean = true }, arena.allocator()), "true"));
    try expect(std.mem.eql(u8, try valueToString(.{ .boolean = false }, arena.allocator()), "false"));
    try expect(std.mem.eql(u8, try valueToString(.{ .string = "abcdefg" }, arena.allocator()), "abcdefg"));
    try expect(std.mem.eql(u8, try valueToString(.{ .path = &.{ "abc", "def", "ghi" } }, arena.allocator()), ".abc.def.ghi"));
}
