const std = @import("std");

const ast = @import("ast.zig");

pub const empty_parameters: ast.Parameters = .empty;

// comptime var comp_alloc_buffer: [1024]u8 = undefined;
// var comp_alloc: std.heap.FixedBufferAllocator = .init(comp_alloc_buffer);

// all basic datatypes

pub fn basicDatatypes(allocator: std.mem.Allocator) !ast.Object {
    var basic_datatypes_public_parameters: ast.Parameters = .empty;
    try basic_datatypes_public_parameters.put(allocator, "number", .{.number = {}});
    try basic_datatypes_public_parameters.put(allocator, "boolean", .{.boolean = {}});
    try basic_datatypes_public_parameters.put(allocator, "string", .{.boolean = {}});

    const basic_datatypes: ast.Object = .{ .name = "BasicDatatypes", .public_parameters = basic_datatypes_public_parameters, .private_parameters = empty_parameters, .constraints = &.{ .{ .equals = .{ .{ .path = &.{"number"} }, .{ .number = 5.1 } } }, .{ .equals = .{ .{ .path = &.{"boolean"} }, .{ .boolean = false } } }, .{ .equals = .{ .{ .path = &.{"string"} }, .{ .string = "abcdefg" } } } }, .traits = &.{} };

    return basic_datatypes;

}

pub fn basicDatatypesProgram(allocator: std.mem.Allocator) !ast.Program {
    var basic_datatypes_program: ast.Program = .empty;
    try ast.programPut(allocator, &basic_datatypes_program, try basicDatatypes(allocator));

    return basic_datatypes_program;
}

// resistor line and square examples

pub const junction: ast.Object = .{ .name = "Junction", .public_parameters = empty_parameters, .private_parameters = empty_parameters, .constraints = &.{}, .traits = &.{} };

pub fn junctionProgram(allocator: std.mem.Allocator) !ast.Program {
    var junction_program: ast.Program = .empty;
    try ast.programPut(allocator, &junction_program, junction);
    return junction_program;
}

pub fn resistor(allocator: std.mem.Allocator) !ast.Object {
    var resistor_public_parameters: ast.Parameters = .empty;
    try resistor_public_parameters.put(allocator, "0", .{.object = "Junction"});
    try resistor_public_parameters.put(allocator, "1", .{.object = "Junction"});
    try resistor_public_parameters.put(allocator, "resistance", .{.number = {}});

    return .{ .name = "Resistor", .public_parameters = resistor_public_parameters, .private_parameters = empty_parameters, .constraints = &.{}, .traits = &.{} };
}

pub fn resistorSquare(allocator: std.mem.Allocator) !ast.Object {

    var resistor_square_public_parameters: ast.Parameters = .empty;
    try resistor_square_public_parameters.put(allocator, "0", .{.object = "Junction"});
    try resistor_square_public_parameters.put(allocator, "1", .{.object = "Junction"});
    try resistor_square_public_parameters.put(allocator, "2", .{.object = "Junction"});
    try resistor_square_public_parameters.put(allocator, "3", .{.object = "Junction"});
    try resistor_square_public_parameters.put(allocator, "resistance", .{.number = {}});

    var resistor_square_private_parameters: ast.Parameters = .empty;
    try resistor_square_private_parameters.put(allocator, "top", .{.object = "Resistor"});
    try resistor_square_private_parameters.put(allocator, "left", .{.object = "Resistor"});
    try resistor_square_private_parameters.put(allocator, "right", .{.object = "Resistor"});
    try resistor_square_private_parameters.put(allocator, "bottom", .{.object = "Resistor"});

    const resistor_square: ast.Object = .{ .name = "ResistorSquare", .public_parameters = resistor_square_public_parameters, .private_parameters = resistor_square_private_parameters, .constraints = &.{
        .{ .equals = .{ .{ .path = &.{"resistance"} }, .{ .path = &.{ "top", "resistance" } } } },
        .{ .equals = .{ .{ .path = &.{"resistance"} }, .{ .path = &.{ "left", "resistance" } } } },
        .{ .equals = .{ .{ .path = &.{"resistance"} }, .{ .path = &.{ "bottom", "resistance" } } } },
        .{ .equals = .{ .{ .path = &.{"resistance"} }, .{ .path = &.{ "right", "resistance" } } } },
        .{ .equals = .{ .{ .path = &.{"0"} }, .{ .path = &.{ "top", "0" } } } },
        .{ .equals = .{ .{ .path = &.{"0"} }, .{ .path = &.{ "left", "0" } } } },
        .{ .equals = .{ .{ .path = &.{"1"} }, .{ .path = &.{ "top", "1" } } } },
        .{ .equals = .{ .{ .path = &.{"1"} }, .{ .path = &.{ "right", "0" } } } },
        .{ .equals = .{ .{ .path = &.{"2"} }, .{ .path = &.{ "left", "1" } } } },
        .{ .equals = .{ .{ .path = &.{"2"} }, .{ .path = &.{ "bottom", "0" } } } },
        .{ .equals = .{ .{ .path = &.{"3"} }, .{ .path = &.{ "right", "1" } } } },
        .{ .equals = .{ .{ .path = &.{"3"} }, .{ .path = &.{ "bottom", "1" } } } },
    }, .traits = &.{} };

    return resistor_square;
}

pub fn resistorSquareProgram(allocator: std.mem.Allocator) !ast.Program {

    var resistor_square_program: ast.Program = .empty;
    try ast.programPut(allocator, &resistor_square_program, junction);
    try ast.programPut(allocator, &resistor_square_program, try resistor(allocator));
    try ast.programPut(allocator, &resistor_square_program, try resistorSquare(allocator));

    return resistor_square_program;

}

pub fn nResistorLine(allocator: std.mem.Allocator, n: u64) !ast.Object {
    var parameters: ast.Parameters = .empty;

    var constraints: std.ArrayList(ast.Constraint) = .empty;

    try parameters.put(allocator, "r0", .{.object = "Resistor"});

    try constraints.append(allocator, .{ .equals = .{ .{ .path = &.{"0"} }, .{ .path = &.{ "r0", "0" } } } });
    try constraints.append(allocator, .{ .equals = .{ .{ .path = &.{ "r0", "resistance" } }, .{ .path = &.{"resistance"} } } });

    for (1..n) |i| {
        const resistor_name = try std.fmt.allocPrint(allocator, "r{d}", .{i});

        try parameters.put(allocator, resistor_name, .{.object = "Resistor"});

        const prev_resistor_name = try std.fmt.allocPrint(allocator, "r{d}", .{i - 1});
        try constraints.append(allocator, .{ .equals = .{ .{ .path = try allocator.dupe(ast.Variable, &.{ prev_resistor_name, "1" }) }, .{ .path = try allocator.dupe(ast.Variable, &.{ resistor_name, "0" }) } } });

        try constraints.append(allocator, .{ .equals = .{ .{ .path = &.{"resistance"} }, .{ .path = try allocator.dupe(ast.Variable, &.{ resistor_name, "resistance" }) } } });
    }

    const last_resistor_name = try std.fmt.allocPrint(allocator, "r{d}", .{n - 1});
    try constraints.append(allocator, .{ .equals = .{ .{ .path = try allocator.dupe(ast.Variable, &.{ last_resistor_name, "1" }) }, .{ .path = &.{"1"} } } });
    // try constraints.append(allocator, .{.equals = .{.{.path = &.{"r0", "1"}}, .{.path = &.{"1"}}}});

    var public_parameters: ast.Parameters = .empty;
    try public_parameters.put(allocator, "0", .{.object = "Junction"});
    try public_parameters.put(allocator, "1", .{.object = "Junction"});
    try public_parameters.put(allocator, "resistance", .{.number = {}});

    const resistor_line: ast.Object = .{ .name = try std.fmt.allocPrint(allocator, "{d}ResistorLine", .{n}), .public_parameters = public_parameters, .private_parameters = parameters, .constraints = try constraints.toOwnedSlice(allocator), .traits = &.{"Resistor"} };

    return resistor_line;
}

// abcdef example

pub fn b(allocator: std.mem.Allocator) !ast.Object {
    var b_public_parameters: ast.Parameters = .empty;
    try b_public_parameters.put(allocator, "c", .{.number = {}});

    return .{ .name = "B", .public_parameters = b_public_parameters, .private_parameters = empty_parameters, .constraints = &.{}, .traits = &.{} };
}

pub fn a(allocator: std.mem.Allocator) !ast.Object {
    var a_public_parameters: ast.Parameters = .empty;
    try a_public_parameters.put(allocator, "b", .{.object = "B"});

    return .{ .name = "A", .public_parameters = a_public_parameters, .private_parameters = empty_parameters, .constraints = &.{}, .traits = &.{} };
}

pub fn d(allocator: std.mem.Allocator) !ast.Object {
    var d_public_parameters: ast.Parameters = .empty;
    try d_public_parameters.put(allocator, "b", .{.object = "B"});
    try d_public_parameters.put(allocator, "e", .{.object = "B"});

    return .{ .name = "D", .public_parameters = d_public_parameters, .private_parameters = empty_parameters, .constraints = &.{}, .traits = &.{"A"} };
}

pub fn f(allocator: std.mem.Allocator) !ast.Object {
    var f_public_parameters: ast.Parameters = .empty;
    try f_public_parameters.put(allocator, "a", .{.object = "A"});
    try f_public_parameters.put(allocator, "d", .{.object = "D"});

    return .{ .name = "F", .public_parameters = f_public_parameters, .private_parameters = empty_parameters, .constraints = &.{.{ .equals = .{ .{ .path = &.{"a"} }, .{ .path = &.{"d"} } } }}, .traits = &.{} };
}

pub fn abcdefProgram(allocator: std.mem.Allocator) !ast.Program {
    var abcdef_program: ast.Program = .empty;
    try ast.programPut(allocator, &abcdef_program, try b(allocator));
    try ast.programPut(allocator, &abcdef_program, try a(allocator));
    try ast.programPut(allocator, &abcdef_program, try d(allocator));
    try ast.programPut(allocator, &abcdef_program, try f(allocator));

    return abcdef_program;
}

// simple equals examples

pub fn eqNumber(allocator: std.mem.Allocator) !ast.Object {
    var eq_number_public_parameters: ast.Parameters = .empty;
    try eq_number_public_parameters.put(allocator, "0", .{.number = {}});
    try eq_number_public_parameters.put(allocator, "1", .{.number = {}});

    const eq_number: ast.Object = .{ .name = "EqNumber", .public_parameters = eq_number_public_parameters, .private_parameters = empty_parameters, .constraints = &.{.{ .equals = .{ .{ .path = &.{"0"} }, .{ .path = &.{"1"} } } }}, .traits = &.{} };

    return eq_number;
}

pub fn eqNumberProgram(allocator: std.mem.Allocator) !ast.Program {
    var eq_number_program: ast.Program = .empty;
    try ast.programPut(allocator, &eq_number_program, try eqNumber(allocator));

    return eq_number_program;
}

pub fn eqJunction(allocator: std.mem.Allocator) !ast.Object {
    var eq_junction_public_parameters: ast.Parameters = .empty;
    try eq_junction_public_parameters.put(allocator, "0", .{.object = "Junction"});
    try eq_junction_public_parameters.put(allocator, "1", .{.object = "Junction"});
    const eq_junction: ast.Object = .{ .name = "EqJunction", .public_parameters = eq_junction_public_parameters, .private_parameters = empty_parameters, .constraints = &.{.{ .equals = .{ .{ .path = &.{"0"} }, .{ .path = &.{"1"} } } }}, .traits = &.{} };

    return eq_junction;
}

pub fn eqJunctionProgram(allocator: std.mem.Allocator) !ast.Program {
    var eq_junction_program: ast.Program = .empty;
    try ast.programPut(allocator, &eq_junction_program, junction);
    try ast.programPut(allocator, &eq_junction_program, try eqJunction(allocator));

    return eq_junction_program;
}

// contradictory traits

fn contradictoryPublicParameters(allocator: std.mem.Allocator) !ast.Parameters {
    var contradictory_public_parameters: ast.Parameters = .empty;
    try contradictory_public_parameters.put(allocator, "0", .{.number = {}});

    return contradictory_public_parameters;
}

pub fn contradictoryA(allocator: std.mem.Allocator) !ast.Object {
    const contradictory_a: ast.Object = .{ .name = "ContradictoryA", .public_parameters = try contradictoryPublicParameters(allocator), .private_parameters = empty_parameters, .constraints = &.{.{ .equals = .{ .{ .path = &.{"0"} }, .{ .number = 5 } } }}, .traits = &.{} };

    return contradictory_a;
}

pub fn contradictoryB(allocator: std.mem.Allocator) !ast.Object {
    const contradictory_b: ast.Object = .{ .name = "ContradictoryB", .public_parameters = try contradictoryPublicParameters(allocator), .private_parameters = empty_parameters, .constraints = &.{.{ .equals = .{ .{ .path = &.{"0"} }, .{ .number = 6 } } }}, .traits = &.{} };
    return contradictory_b;
}

pub fn contradictoryTraits(allocator: std.mem.Allocator) !ast.Object {
    const contradictory_traits: ast.Object = .{ .name = "ContradictoryTraits", .public_parameters = try contradictoryPublicParameters(allocator), .private_parameters = empty_parameters, .constraints = &.{}, .traits = &.{ "ContradictoryA", "ContradictoryB" } };
    return contradictory_traits;
}

pub fn contradictoryTraitsProgram(allocator: std.mem.Allocator) !ast.Program {
    var contradictory_traits_program: ast.Program = .empty;
    try ast.programPut(allocator, &contradictory_traits_program, try contradictoryA(allocator));
    try ast.programPut(allocator, &contradictory_traits_program, try contradictoryB(allocator));
    try ast.programPut(allocator, &contradictory_traits_program, try contradictoryTraits(allocator));
    return contradictory_traits_program;
}

// tests

test {
    std.testing.refAllDecls(@This());
}
