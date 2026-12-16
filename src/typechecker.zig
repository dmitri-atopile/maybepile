const std = @import("std");

const ast = @import("ast.zig");

const TypeError = error{ BaseTypeIsNotObject, VariablePathNotFound, ObjectNotFound, NonUnifyableTypes, UnmatchingTraitType, NonNumberType };

pub fn isSubtype(t0: ast.Type, t1: ast.Type, env: ast.Program) TypeError!bool {
    if (ast.typesEqual(t0, t1)) {
        return true;
    } else if (t0 == .object and t1 != .object) {
        return false;
    } else if (t0 != .object and t1 == .object) {
        return false;
    } else {
        switch (t0) {
            .number => unreachable,
            .boolean => unreachable,
            .string => unreachable,
            .object => |object_type| {
                const obj = try ast.findObject(object_type, env);
                for (obj.traits) |trait| {
                    if (try isSubtype(.{ .object = trait }, t1, env)) {
                        return true;
                    }
                }
                return false;
            },
        }
    }
}

fn unifyableTypes(t0: ast.Type, t1: ast.Type, env: ast.Program) TypeError!bool {
    return (try isSubtype(t0, t1, env)) or (try isSubtype(t1, t0, env));
}

fn typecheckParameters(parameters: ast.Parameters, env: ast.Program) TypeError!void {
    var it = parameters.valueIterator();
    while (it.next()) |param_type| {
        switch (param_type.*) {
            .number => {},
            .boolean => {},
            .string => {},
            .object => |object_type| {
                _ = try ast.findObject(object_type, env);
            },
        }
    }
}

fn typecheckConstraints(obj: ast.Object, env: ast.Program) TypeError!void {
    for (obj.constraints) |c| {
        switch (c) {
            .equals => |args| {
                const t0 = try ast.lookupValueType(args[0], obj, env);
                const t1 = try ast.lookupValueType(args[1], obj, env);
                if (!try unifyableTypes(t0, t1, env)) {
                    return TypeError.NonUnifyableTypes;
                }
            },
        }
    }
}

fn typecheckTraits(obj: ast.Object, env: ast.Program) TypeError!void {
    for (obj.traits) |trait| {
        const trait_obj = try ast.findObject(trait, env);

        var it = trait_obj.public_parameters.iterator();
        while (it.next()) |public_param| {
            const obj_param_type = try ast.lookupVariablePathType(&.{public_param.key_ptr.*}, obj, env);
            if (!ast.typesEqual(public_param.value_ptr.*, obj_param_type)) {
                return TypeError.UnmatchingTraitType;
            }
        }
    }
}

fn typecheckObject(obj: ast.Object, env: ast.Program) TypeError!void {
    try typecheckParameters(obj.public_parameters, env);
    try typecheckParameters(obj.private_parameters, env);
    try typecheckConstraints(obj, env);
    try typecheckTraits(obj, env);
}

pub fn typecheckProgram(program: ast.Program) TypeError!void {
    var it = program.valueIterator();
    while (it.next()) |obj| {
        try typecheckObject(obj.*, program);
    }
}

// tests

const examples = @import("examples.zig");
const expect = std.testing.expect;

test {
    std.testing.refAllDecls(@This());
}

test "resistor square example program typechecks" {
    var resistor_square_program = try examples.resistorSquareProgram(std.testing.allocator);
    defer ast.deinitProgram(&resistor_square_program, std.testing.allocator);

    try typecheckProgram(resistor_square_program);
}

test "small resistor lines typecheck" {
    // nResistorLine allocates strings, hard to tell which are allocated vs static for deinitialization
    // so just cut the gordian knot by using an arena allocator
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const resistor = try examples.resistor(allocator);
    // defer ast.deinitObject(&resistor, allocator);

    const one_resistor_line = try examples.nResistorLine(allocator, 1);
    // defer ast.deinitObject(&one_resistor_line, allocator);

    var one_resistor_line_program: ast.Program = .empty;
    // defer one_resistor_line_program.deinit(allocator);
    try ast.programPut(allocator, &one_resistor_line_program, examples.junction);
    try ast.programPut(allocator, &one_resistor_line_program, resistor);
    try ast.programPut(allocator, &one_resistor_line_program, one_resistor_line);

    try typecheckProgram(one_resistor_line_program);

    const five_resistor_line = try examples.nResistorLine(allocator, 5);
    // defer ast.deinitObject(&five_resistor_line, allocator);

    var five_resistor_line_program: ast.Program = .empty;
    // defer five_resistor_line_program.deinit(allocator);
    try ast.programPut(allocator, &five_resistor_line_program, examples.junction);
    try ast.programPut(allocator, &five_resistor_line_program, resistor);
    try ast.programPut(allocator, &five_resistor_line_program, five_resistor_line);
    try typecheckProgram(five_resistor_line_program);
}

test "big resistor line typechecks" {

    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const resistor = try examples.resistor(allocator);
    // defer deinitObject(&resistor, allocator);

    const big_resistor_line = try examples.nResistorLine(allocator, 250000);
    // defer deinitObject(big_resistor_line, allocator);

    var big_resistor_line_program: ast.Program = .empty;
    try ast.programPut(allocator, &big_resistor_line_program, examples.junction);
    try ast.programPut(allocator, &big_resistor_line_program, resistor);
    try ast.programPut(allocator, &big_resistor_line_program, big_resistor_line);

    try typecheckProgram(big_resistor_line_program);
}
