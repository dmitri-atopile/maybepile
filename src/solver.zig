const std = @import("std");

const ast = @import("ast.zig");
const typechecker = @import("typechecker.zig");

// substitutions

const VariablePathContext = struct {
    pub fn hash(self: @This(), a: ast.VariablePath) u64 {
        _ = self;
        // looking at implementation, probably shouldn't use 0 or 1 as seed
        var wyhash = std.hash.Wyhash.init(2);
        for (a) |x| {
            wyhash.update(x);
        }
        return wyhash.final();
    }

    pub fn eql(self: @This(), a: ast.VariablePath, b: ast.VariablePath) bool {
        _ = self;
        return ast.variablePathsEqual(a, b);
    }
};

pub const Substitution = struct {
    allocator: std.mem.Allocator,
    arena: std.heap.ArenaAllocator,
    map: std.HashMap(ast.VariablePath, ast.Value, VariablePathContext, std.hash_map.default_max_load_percentage),
    node: std.DoublyLinkedList.Node,

    // core operations

    pub fn init(parent_allocator: std.mem.Allocator) @This() {
        var self: @This() = undefined;

        self.allocator = parent_allocator;
        self.arena = .init(parent_allocator);
        self.map = .init(parent_allocator);
        self.node = .{ .prev = null, .next = null };

        return self;
    }

    pub fn create(parent_allocator: std.mem.Allocator) error{OutOfMemory}!*@This() {
        const self = try parent_allocator.create(@This());
        self.* = .init(parent_allocator);
        return self;
    }

    pub fn dupe(self: @This(), parent_allocator: std.mem.Allocator) error{OutOfMemory}!@This() {
        // so the only things allocated by the arena allocator are internally-held paths
        // the other allocator is just used for the hashmap itself
        // so we just keep a hashmap from path to pointer to the internal path
        var new: @This() = .init(parent_allocator);

        var new_allocated_paths: std.HashMap(ast.VariablePath, ast.VariablePath, VariablePathContext, std.hash_map.default_max_load_percentage) = .init(parent_allocator);
        defer new_allocated_paths.deinit();

        var self_map_iterator = self.map.iterator();
        while (self_map_iterator.next()) |entry| {
            var p_key: ast.VariablePath = undefined;
            if (new_allocated_paths.get(entry.key_ptr.*)) |p_found| {
                p_key = p_found;
            } else {
                p_key = try ast.dupeVariablePath(new.arena.allocator(), entry.key_ptr.*);
                try new_allocated_paths.put(p_key, p_key);
            }
            switch (entry.value_ptr.*) {
                .path => |p| {
                    if (new_allocated_paths.get(p)) |p_new| {
                        try new.map.put(p_key, .{ .path = p_new });
                    } else {
                        const p_new = try ast.dupeVariablePath(new.arena.allocator(), p);
                        try new_allocated_paths.put(p_new, p_new);
                        try new.map.put(p_key, .{ .path = p_new });
                    }
                },
                else => {
                    try new.map.put(p_key, entry.value_ptr.*);
                },
            }
        }

        // std.debug.print("{}\n", .{new});

        return new;
    }

    pub fn deinit(self: *@This()) void {
        self.map.deinit();
        self.arena.deinit();
    }

    pub fn lookup(self: *@This(), vp: ast.VariablePath) error{OutOfMemory}!ast.Value {
        const v_op = self.map.get(vp);

        if (v_op) |v| {
            switch (v) {
                .number => {
                    return v;
                },
                .boolean => {
                    return v;
                },
                .string => {
                    return v;
                },
                .path => |p| {
                    if (ast.variablePathsEqual(vp, p)) {
                        return v;
                    } else {
                        const v_deep = try self.lookup(p);
                        try self.map.put(vp, v_deep);
                        return v_deep;
                    }
                },
            }
        } else {
            // by default, map variable path to itself
            const vp_internal = try ast.dupeVariablePath(self.arena.allocator(), vp);
            const v: ast.Value = .{ .path = vp_internal };
            try self.map.put(vp_internal, v);
            return v;
        }
    }

    pub fn update(self: *@This(), vp: ast.VariablePath, v: ast.Value) error{OutOfMemory}!void {
        if (self.map.getKey(vp)) |vp_internal| {
            try self.map.put(vp_internal, v);
        } else {
            const vp_internal = try ast.dupeVariablePath(self.arena.allocator(), vp);
            try self.map.put(vp_internal, v);
        }
    }

    // unification

    pub fn normalize(s: *@This(), v: ast.Value, obj: ast.Object, env: ast.Program) error{OutOfMemory}!ast.Value {
        // looks up value if it's a base or concrete value
        // otherwise just returns path
        switch (v) {
            .number => {
                // nothing to look up
                return v;
            },
            .boolean => {
                return v;
            },
            .string => {
                return v;
            },
            .path => |p| {
                const t = ast.lookupVariablePathType(p, obj, env) catch unreachable;
                switch (t) {
                    .number => {
                        // base type
                        return try s.lookup(p);
                    },
                    .boolean => {
                        return try s.lookup(p);
                    },
                    .string => {
                        return try s.lookup(p);
                    },
                    .object => |name| {
                        const o = ast.findObject(name, env) catch unreachable;
                        if (o.public_parameters.size > 0) {
                            // not base type
                            return v;
                        } else {
                            // base type
                            return s.lookup(p);
                        }
                    },
                }
            },
        }
    }

    pub fn unify(s: *@This(), v_raw0: ast.Value, v_raw1: ast.Value, obj: ast.Object, env: ast.Program) error{OutOfMemory}!bool {
        const v0 = try s.normalize(v_raw0, obj, env);
        const v1 = try s.normalize(v_raw1, obj, env);

        // std.debug.print("v0: {}\n", .{v0});
        // std.debug.print("v1: {}\n", .{v1});

        switch (v0) {
            .number => |n0| {
                switch (v1) {
                    .number => |n1| {
                        return n0 == n1;
                    },
                    .path => |p1| {
                        try s.update(p1, v0);
                        return true;
                    },
                    else => return false,
                }
            },
            .boolean => |b0| {
                switch (v1) {
                    .boolean => |b1| {
                        return b0 == b1;
                    },
                    .path => |p1| {
                        try s.update(p1, v0);
                        return true;
                    },
                    else => return false,
                }
            },
            .string => |s0| {
                switch (v1) {
                    .string => |s1| {
                        return std.mem.eql(u8, s0, s1);
                    },
                    .path => |p1| {
                        try s.update(p1, v0);
                        return false;
                    },
                    else => return false,
                }
            },
            .path => |p0| {
                switch (v1) {
                    .path => |p1| {
                        const t0 = ast.lookupVariablePathType(p0, obj, env) catch unreachable;
                        const t1 = ast.lookupVariablePathType(p1, obj, env) catch unreachable;

                        if (typechecker.isSubtype(t0, t1, env) catch unreachable) {
                            // t0 is subtype of t1
                            // so we use public members of t1

                            switch (t1) {
                                .object => |obj_name| {
                                    const obj_next = ast.findObject(obj_name, env) catch unreachable;

                                    if (obj_next.public_parameters.size == 0) {
                                        try s.update(p0, v1);
                                        return true;
                                    }

                                    var param_it = obj_next.public_parameters.keyIterator();
                                    while (param_it.next()) |param| {
                                        var temp_arena: std.heap.ArenaAllocator = .init(s.allocator);
                                        defer temp_arena.deinit();

                                        const p0_ext = try std.mem.concat(temp_arena.allocator(), ast.Variable, &.{ p0, &.{param.*} });
                                        const p1_ext = try std.mem.concat(temp_arena.allocator(), ast.Variable, &.{ p1, &.{param.*} });
                                        if (try s.unify(.{ .path = p0_ext }, .{ .path = p1_ext }, obj, env)) {
                                            continue;
                                        } else {
                                            return false;
                                        }
                                    }
                                    return true;
                                },
                                else => {
                                    try s.update(p0, v1);
                                    return true;
                                },
                            }
                        } else if (typechecker.isSubtype(t1, t0, env) catch unreachable) {
                            // p1 is subtype of p0 (guaranteed by typechecker)
                            return try s.unify(v1, v0, obj, env); // swap arguments to avoid duplicate code
                        } else {
                            unreachable;
                        }
                    },
                    else => {
                        try s.update(p0, v1);
                        return true;
                    },
                }
            },
        }
    }

    pub fn merge(self: *@This(), other: @This(), obj: ast.Object, env: ast.Program) error{OutOfMemory}!bool {
        var other_map_iterator = other.map.iterator();
        var successful_merge = true;
        while (other_map_iterator.next()) |entry| {
            successful_merge = successful_merge and try self.unify(.{ .path = entry.key_ptr.* }, entry.value_ptr.*, obj, env);
        }

        return successful_merge;
    }

    pub fn prependVariablePath(self: *@This(), v: ast.Variable) error{OutOfMemory}!void {
        const own_v = try self.arena.allocator().dupe(u8, v);

        // hashmap from old allocated path two new allocated path
        var new_allocated_paths: std.HashMap(ast.VariablePath, ast.VariablePath, VariablePathContext, std.hash_map.default_max_load_percentage) = .init(self.allocator);
        defer new_allocated_paths.deinit();

        // new map with renamed values
        // cannot modify default map in-place b/c invalidates iterator
        var new_map: std.HashMap(ast.VariablePath, ast.Value, VariablePathContext, std.hash_map.default_max_load_percentage) = .init(self.allocator);

        var it = self.map.iterator();
        while (it.next()) |e| {
            // internalize the new key
            var new_key: ast.VariablePath = undefined;
            if (new_allocated_paths.get(e.key_ptr.*)) |found_key_path| {
                new_key = found_key_path;
            } else {
                new_key = try std.mem.concat(self.arena.allocator(), ast.Variable, &.{ &.{own_v}, e.key_ptr.* });
                try new_allocated_paths.put(e.key_ptr.*, new_key);
            }

            // internalize the new value
            var new_val: ast.Value = undefined;
            switch (e.value_ptr.*) {
                .path => |p| {
                    if (new_allocated_paths.get(p)) |found_val_path| {
                        new_val = .{ .path = found_val_path };
                    } else {
                        const new_val_path = try std.mem.concat(self.arena.allocator(), ast.Variable, &.{ &.{own_v}, p });
                        try new_allocated_paths.put(p, new_val_path);
                        new_val = .{ .path = new_val_path };
                    }
                },
                else => new_val = e.value_ptr.*,
            }

            // use the new paths
            try new_map.put(new_key, new_val);
        }

        // swap out the maps
        self.map.deinit();
        self.map = new_map;
    }

    pub fn toString(self: @This(), allocator: std.mem.Allocator) error{OutOfMemory}![]const u8 {
        var it = self.map.iterator();
        var full = try allocator.alloc(u8, 0);
        while (it.next()) |e| {
            const key_string = try ast.variablePathToString(e.key_ptr.*, allocator);
            defer allocator.free(key_string);
            const val_string = try ast.valueToString(e.value_ptr.*, allocator);
            defer allocator.free(val_string);
            const next = try std.fmt.allocPrint(allocator, "{s} {s}: {s},", .{ full, key_string, val_string });
            allocator.free(full);
            full = next;
        }

        return full;
    }
};

// substitution stream

pub const SubstitutionStreamIterator = struct {
    node: ?*std.DoublyLinkedList.Node,

    pub fn next(self: *@This()) ?*Substitution {
        if (self.node) |self_node| {
            const s: *Substitution = @fieldParentPtr("node", self_node);
            self.node = self_node.next;
            return s;
        } else {
            return null;
        }
    }
};

pub const SubstitutionStream = struct {
    list: std.DoublyLinkedList,

    // basic functionality

    pub const init: @This() = .{ .list = .{ .first = null, .last = null } };

    pub fn deinit(self: *@This(), allocator: std.mem.Allocator) void {
        // all Substitutions in the stream are expected to have been allocated with the passed allocator

        var self_it = self.iterator();
        while (self_it.next()) |s| {
            s.deinit();
            allocator.destroy(s);
        }

        self.list.first = null;
        self.list.last = null;
    }

    pub fn append(self: *@This(), s: *Substitution) void {
        self.list.append(&s.node);
    }

    pub fn prepend(self: *@This(), s: *Substitution) void {
        self.list.prepend(&s.node);
    }

    pub fn concat(self: *@This(), other: *@This()) void {
        self.list.concatByMoving(&other.list);
    }

    pub fn iterator(self: @This()) SubstitutionStreamIterator {
        const it: SubstitutionStreamIterator = .{ .node = self.list.first };
        return it;
    }

    pub fn dupe(self: @This(), allocator: std.mem.Allocator) error{OutOfMemory}!@This() {
        var new: @This() = .init;

        var self_it = self.iterator();
        while (self_it.next()) |s| {
            const s_new: *Substitution = try allocator.create(Substitution);
            s_new.* = try s.dupe(allocator);
            new.append(s_new);
        }

        return new;
    }

    pub fn merge(self: *@This(), other: @This(), obj: ast.Object, env: ast.Program, allocator: std.mem.Allocator) error{OutOfMemory}!void {
        var new_st: @This() = .init;

        var self_it = self.iterator();
        while (self_it.next()) |self_s| {
            var other_it = other.iterator();
            while (other_it.next()) |other_s| {
                const new_s = try allocator.create(Substitution);
                new_s.* = try self_s.dupe(allocator);
                const subst_merge_success = try new_s.*.merge(other_s.*, obj, env);
                if (subst_merge_success) {
                    new_st.append(new_s);
                } else {
                    new_s.deinit();
                    allocator.destroy(new_s);
                }
            }
        }
        self.deinit(allocator);

        self.* = new_st;
    }

    pub fn prependVariablePath(self: *@This(), v: ast.Variable) error{OutOfMemory}!void {
        var self_it = self.iterator();
        while (self_it.next()) |s| {
            try s.prependVariablePath(v);
        }
    }

    pub fn toString(self: @This(), allocator: std.mem.Allocator) error{OutOfMemory}![]const u8 {
        var self_it = self.iterator();
        var full = try allocator.alloc(u8, 0);
        while (self_it.next()) |s| {
            const s_str = try s.toString(allocator);
            defer allocator.free(s_str);
            const next = try std.fmt.allocPrint(allocator, "{s} [{s}],", .{ full, s_str });
            allocator.free(full);
            full = next;
        }

        return full;
    }
};

const Solution = std.StringHashMap(SubstitutionStream);

pub fn deinitSolution(sn: *Solution, allocator: std.mem.Allocator) void {
    var it = sn.valueIterator();
    while (it.next()) |st| {
        st.deinit(allocator);
    }
    sn.deinit();
}

// implementing solver

const SolverError = error{ OutOfMemory, ObjectNotFound };

fn constraintEquals(st: *SubstitutionStream, c: ast.Constraint, obj: ast.Object, env: ast.Program, allocator: std.mem.Allocator) SolverError!void {
    const eqs = c.equals;

    // track what should point to current node, and last node
    var prev_next_ptr_ptr: *?*std.DoublyLinkedList.Node = &st.list.first;
    var prev_node_ptr: ?*std.DoublyLinkedList.Node = null;

    var it = st.iterator();
    while (it.next()) |s| {
        const unify_success = try s.unify(eqs[0], eqs[1], obj, env);

        if (unify_success) {
            prev_next_ptr_ptr.* = &s.node;
            s.node.prev = prev_node_ptr;

            prev_next_ptr_ptr = &s.node.next;
            prev_node_ptr = &s.node;
        } else {
            s.deinit();
            allocator.destroy(s);
        }
    }

    st.list.last = prev_node_ptr;
}

fn applyConstraint(st: *SubstitutionStream, c: ast.Constraint, obj: ast.Object, env: ast.Program, allocator: std.mem.Allocator) SolverError!void {
    switch (c) {
        .equals => try constraintEquals(st, c, obj, env, allocator),
    }
}

fn loadChildObject(st: *SubstitutionStream, name: ast.Variable, obj_type: ast.ObjectType, solutions: *Solution, obj_ctx: ast.Object, env: ast.Program, allocator: std.mem.Allocator) SolverError!void {
    var child_stream: SubstitutionStream = undefined;
    if (solutions.get(obj_type)) |found_child_stream| {
        child_stream = found_child_stream;
    } else if (env.get(obj_type)) |found_child_object| {
            child_stream = try solveObject(found_child_object, env, solutions, allocator);
    } else {
        return SolverError.ObjectNotFound;
    }

    var new_child_stream = try child_stream.dupe(allocator);
    defer new_child_stream.deinit(allocator);
    try new_child_stream.prependVariablePath(name);
    try st.merge(new_child_stream, obj_ctx, env, allocator);
}

fn loadParameter(st: *SubstitutionStream, param: ast.Variable, param_type: ast.Type, solutions: *Solution, obj_ctx: ast.Object, env: ast.Program, allocator: std.mem.Allocator) SolverError!void {
    switch (param_type) {
        .object => |ot| {
            try loadChildObject(st, param, ot, solutions, obj_ctx, env, allocator);
        },
        else => {},
    }
}

const VariablePathSet = std.HashMapUnmanaged(ast.VariablePath, void, VariablePathContext, std.hash_map.default_max_load_percentage);

pub fn deinitVariablePathSet(s: *VariablePathSet, allocator: std.mem.Allocator) void {
    var it = s.keyIterator();
    while (it.next()) |vp_ptr| {
        allocator.free(vp_ptr.*);
    }

    s.deinit(allocator);
}

fn collectPublicVariablePaths(obj: ast.Object, env: ast.Program, allocator: std.mem.Allocator) SolverError!VariablePathSet {

    var found_paths: VariablePathSet = .empty;
    
    // if no public or private parameters, then this is a leaf object
    if (obj.public_parameters.size == 0 and obj.private_parameters.size == 0) {
        try found_paths.put(allocator, try allocator.dupe(ast.Variable, &.{}), {});

        return found_paths;
    }

    // otherwise iterate and descend over public parameters
    var param_it = obj.public_parameters.iterator();
    while (param_it.next()) |entry| {
        switch (entry.value_ptr.*) {
            .object => |o| {
                const new_obj = ast.findObject(o, env) catch return SolverError.ObjectNotFound;
                var vps = try collectPublicVariablePaths(new_obj, env, allocator);
                defer deinitVariablePathSet(&vps, allocator);

                // prepend object name to variable paths
                var vp_it = vps.keyIterator();
                while (vp_it.next()) |vp| {
                    const new_vp = try std.mem.concat(allocator, ast.Variable, &.{&.{entry.key_ptr.*}, vp.*});

                    try found_paths.put(allocator, new_vp, {});
                }
            },
            else => {
                const new_vp = try allocator.dupe(ast.Variable, &.{entry.key_ptr.*});
                try found_paths.put(allocator, new_vp, {});
            }
        }
    }

    return found_paths;
}

fn solveObject(obj: ast.Object, env: ast.Program, solutions: *Solution, allocator: std.mem.Allocator) SolverError!SubstitutionStream {
    
    // if object already solved, then all set
    if (solutions.get(obj.name)) |stream| {
        return stream;
    }

    var stream: SubstitutionStream = .init;
    stream.append(try Substitution.create(allocator));

    // load child objects (this solves them if they're not solved yet)
    var public_param_it = obj.public_parameters.iterator();
    while (public_param_it.next()) |param| {
        try loadParameter(&stream, param.key_ptr.*, param.value_ptr.*, solutions, obj, env, allocator);
    }

    var private_param_it = obj.private_parameters.iterator();
    while (private_param_it.next()) |param| {
        try loadParameter(&stream, param.key_ptr.*, param.value_ptr.*, solutions, obj, env, allocator);
    }

    // apply this object's constraints from list
    for (obj.constraints) |c| {
        try applyConstraint(&stream, c, obj, env, allocator);
    }

    // apply traits
    var temp_allocator: std.heap.ArenaAllocator = .init(allocator);
    defer temp_allocator.deinit();

    for (obj.traits) |t| {
        const trait_obj = ast.findObject(t, env) catch return SolverError.ObjectNotFound;
        const trait_stream = solutions.get(t) orelse try solveObject(trait_obj, env, solutions, allocator);

        try stream.merge(trait_stream, obj, env, allocator);
    }

    // project onto just public parameters (and minimum needed private ones)

    var public_paths = try collectPublicVariablePaths(obj, env, allocator);
    defer deinitVariablePathSet(&public_paths, allocator);

    var new_stream: SubstitutionStream = .init;

    var stream_it = stream.iterator();
    while (stream_it.next()) |subst| {
        var new_subst: *Substitution = try .create(allocator);

        var public_paths_it = public_paths.keyIterator();
        while (public_paths_it.next()) |public_path_ptr| {
            if (subst.map.get(public_path_ptr.*)) |val| {
                // only add to new substitution if it exists in the old one
                // make sure to normalize, to walk the full path
                try new_subst.update(public_path_ptr.*, try subst.normalize(val, obj, env));

                // normalize will walk the tree, so the value is guaranteed to be a leaf
                // if it's a path, looking it up will automatically create p -> p
                // so don't need to explicitly copy the path value
            }
        }

        // append substitution
        new_stream.append(new_subst);
    }

    stream.deinit(allocator);

    // add solved object back to solutions
    try solutions.put(obj.name, new_stream);

    return new_stream;
}

pub fn solve(program: ast.Program, allocator: std.mem.Allocator) SolverError!Solution {
    var object_solutions: Solution = .init(allocator);

    // std.debug.print("-----\n", .{});
    var it = program.valueIterator();
    while (it.next()) |object| {
        var stream = try solveObject(object.*, program, &object_solutions, allocator);

        const solution_string = try stream.toString(allocator);
        defer allocator.free(solution_string);
        // std.debug.print("{s}: {s}\n", .{object.name, solution_string});

        try object_solutions.put(object.name, stream);

        const found_solution_string = object_solutions.get(object.name).?.toString(allocator) catch unreachable;
        defer allocator.free(found_solution_string);
    }

    return object_solutions;
}

pub fn solutionToString(solution: Solution, allocator: std.mem.Allocator) error{OutOfMemory}![]const u8 {
    var it = solution.iterator();
    var full = try allocator.alloc(u8, 0);
    while (it.next()) |e| {
        const key_str = e.key_ptr.*;
        const val_str = try e.value_ptr.*.toString(allocator);
        defer allocator.free(val_str);
        const next = try std.fmt.allocPrint(allocator, "{s}\n{s}: {s};", .{ full, key_str, val_str });
        allocator.free(full);
        full = next;
    }

    return full;
}

// testing utilities

pub const EqualityPattern = []const struct { ast.Value, ast.Value };

/// tests that a set of base-case equality pairs exists somewhere within the solution stream
/// by base-case, I mean values are numbers or objects without children
pub fn containsEqualityPattern(stream: SubstitutionStream, pattern: EqualityPattern, obj: ast.Object, env: ast.Program) error{OutOfMemory}!bool {
    var it = stream.iterator();
    next_substitution: while (it.next()) |s| {
        for (pattern) |pair| {
            const v0 = try s.normalize(pair[0], obj, env);
            const v1 = try s.normalize(pair[1], obj, env);
            if (!ast.valuesEqual(v0, v1)) {
                continue :next_substitution;
            }
        }
        return true;
    }
    return false;
}

// tests

const expectEqual = std.testing.expectEqual;
const expect = std.testing.expect;

const examples = @import("examples.zig");

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(Substitution);
}

test "VariablePathContext" {
    const vpc: VariablePathContext = .{};

    try expectEqual(vpc.hash(&.{ "a", "b", "c" }), vpc.hash(&.{ "a", "b", "c" }));

    try expect(vpc.hash(&.{ "a", "b", "c" }) != vpc.hash(&.{ "x", "y", "z" }));
}

test "Substitution init,update,lookup,dupe" {
    var s0: Substitution = .init(std.testing.allocator);

    try expect(ast.valuesEqual(try s0.lookup(&.{ "a", "b", "c" }), try s0.lookup(&.{ "a", "b", "c" })));
    try expect(!ast.valuesEqual(try s0.lookup(&.{ "a", "b", "c" }), try s0.lookup(&.{ "x", "y", "z" })));

    try s0.update(&.{ "a", "b", "c" }, .{ .number = 5 });
    try expect(!ast.valuesEqual(try s0.lookup(&.{ "a", "b", "c" }), try s0.lookup(&.{ "x", "y", "z" })));

    try s0.update(&.{ "x", "y", "z" }, .{ .number = 5 });
    try expect(ast.valuesEqual(try s0.lookup(&.{ "a", "b", "c" }), try s0.lookup(&.{ "x", "y", "z" })));

    try s0.update(&.{ "a", "b", "c" }, .{ .path = &.{ "d", "e", "f" } });
    try expect(ast.valuesEqual(try s0.lookup(&.{ "a", "b", "c" }), try s0.lookup(&.{ "d", "e", "f" })));

    try s0.update(&.{ "d", "e", "f" }, .{ .number = 6 });
    try expect(ast.valuesEqual(try s0.lookup(&.{ "a", "b", "c" }), try s0.lookup(&.{ "d", "e", "f" })));

    var s1 = try s0.dupe(std.testing.allocator);
    defer s1.deinit();

    s0.deinit();

    try expect(ast.valuesEqual(try s1.lookup(&.{ "a", "b", "c" }), try s1.lookup(&.{ "d", "e", "f" })));
}

test "Substitution unify" {
    var s: Substitution = .init(std.testing.allocator);
    defer s.deinit();

    var f = try examples.f(std.testing.allocator);
    defer ast.deinitObject(&f, std.testing.allocator);

    var abcdef_program = try examples.abcdefProgram(std.testing.allocator);
    defer ast.deinitProgram(&abcdef_program, std.testing.allocator);

    try expect(try s.unify(.{ .number = 5.0 }, .{ .number = 5.0 }, f, abcdef_program));
    try expect(!try s.unify(.{ .number = 5.0 }, .{ .number = 6.0 }, f, abcdef_program));
    try expect(try s.unify(.{ .path = &.{ "a", "b", "c" } }, .{ .number = 5.0 }, f, abcdef_program));
    try expect(!try s.unify(.{ .path = &.{ "a", "b", "c" } }, .{ .number = 6.0 }, f, abcdef_program));
    try expect(try s.unify(.{ .path = &.{ "a", "b", "c" } }, .{ .path = &.{ "d", "e", "c" } }, f, abcdef_program));
    try expect(!try s.unify(.{ .number = 6.0 }, .{ .path = &.{ "d", "e", "c" } }, f, abcdef_program));
}
test "SubstitutionStream" {
    const s0: *Substitution = try .create(std.testing.allocator);
    const s1: *Substitution = try .create(std.testing.allocator);
    const s2: *Substitution = try .create(std.testing.allocator);

    var st0: SubstitutionStream = .init;
    defer st0.deinit(std.testing.allocator);

    st0.append(s1);
    st0.prepend(s0);
    st0.append(s2);

    var st1 = try st0.dupe(std.testing.allocator);
    defer st1.deinit(std.testing.allocator);

    var st0_iter = st0.iterator();
    try expectEqual(st0_iter.next(), s0);
    try expectEqual(st0_iter.next(), s1);
    try expectEqual(st0_iter.next(), s2);
    try expect(st0_iter.next() == null);

    st0.concat(&st1);

    st0_iter = st0.iterator();
    try expectEqual(st0_iter.next(), s0);
    try expectEqual(st0_iter.next(), s1);
    try expectEqual(st0_iter.next(), s2);
    _ = st0_iter.next();
    _ = st0_iter.next();
    _ = st0_iter.next();
    try expect(st0_iter.next() == null);
}

test "Solver" {

    // test basic datatypes
    
    var basic_datatypes_program = try examples.basicDatatypesProgram(std.testing.allocator);
    defer ast.deinitProgram(&basic_datatypes_program, std.testing.allocator);

    var basic_datatypes_solution = try solve(basic_datatypes_program, std.testing.allocator);
    defer deinitSolution(&basic_datatypes_solution, std.testing.allocator);

    var basic_datatypes = try examples.basicDatatypes(std.testing.allocator);
    defer ast.deinitObject(&basic_datatypes, std.testing.allocator);

    try expect(try containsEqualityPattern(basic_datatypes_solution.get("BasicDatatypes").?, &.{ .{ .{ .path = &.{"number"} }, .{ .number = 5.1 } }, .{ .{ .path = &.{"boolean"} }, .{ .boolean = false } }, .{ .{ .path = &.{"string"} }, .{ .string = "abcdefg" } } }, basic_datatypes, basic_datatypes_program));

    // test junction

    var junction_solutions: Solution = .init(std.testing.allocator);
    defer junction_solutions.deinit();

    var junction_program = try examples.junctionProgram(std.testing.allocator);
    defer ast.deinitProgram(&junction_program, std.testing.allocator);

    var junction_stream = try solveObject(examples.junction, junction_program, &junction_solutions, std.testing.allocator);
    defer junction_stream.deinit(std.testing.allocator);

    try expect(junction_stream.list.len() == 1);

    // const junction_string = try junction_stream.toString(std.testing.allocator);
    // defer std.testing.allocator.free(junction_string);
    // std.debug.print("junction stream: {s}\n", .{junction_string});

    var junction_solution = try solve(junction_program, std.testing.allocator);
    defer deinitSolution(&junction_solution, std.testing.allocator);

    // const junction_solution_string = try solutionToString(junction_solution, std.testing.allocator);
    // defer std.testing.allocator.free(junction_solution_string);
    // std.debug.print("{s}\n", .{junction_solution_string});

    try expect(junction_solution.get("Junction").?.list.len() == 1);

    // test eqnum
    
    var eq_number_program = try examples.eqNumberProgram(std.testing.allocator);
    defer ast.deinitProgram(&eq_number_program, std.testing.allocator);

    var eqnum_solution = try solve(eq_number_program, std.testing.allocator);
    defer deinitSolution(&eqnum_solution, std.testing.allocator);

    // const eqnum_solution_string = try solutionToString(eqnum_solution, std.testing.allocator);
    // defer std.testing.allocator.free(eqnum_solution_string);
    // std.debug.print("{s}\n", .{eqnum_solution_string});
    
    var eq_number = try examples.eqNumber(std.testing.allocator);
    defer ast.deinitObject(&eq_number, std.testing.allocator);

    try expect(try containsEqualityPattern(eqnum_solution.get("EqNumber").?, &.{.{ .{ .path = &.{"0"} }, .{ .path = &.{"1"} } }}, eq_number, eq_number_program));

    // test eq_junction

    var eq_junction_program = try examples.eqJunctionProgram(std.testing.allocator);
    defer ast.deinitProgram(&eq_junction_program, std.testing.allocator);

    var eq_junction_solution = try solve(eq_junction_program, std.testing.allocator);
    defer deinitSolution(&eq_junction_solution, std.testing.allocator);

    // const eq_junction_string = try solutionToString(eq_junction_solution, std.testing.allocator);
    // defer std.testing.allocator.free(eq_junction_string);
    // std.debug.print("{s}\n", .{eq_junction_string});

    var eq_junction = try examples.eqJunction(std.testing.allocator);
    defer ast.deinitObject(&eq_junction, std.testing.allocator);

    try expect(try containsEqualityPattern(eq_junction_solution.get("EqJunction").?, &.{.{ .{ .path = &.{"0"} }, .{ .path = &.{"1"} } }}, eq_junction, eq_junction_program));

    // test abcdef

    var abcdef_program = try examples.abcdefProgram(std.testing.allocator);
    defer ast.deinitProgram(&abcdef_program, std.testing.allocator);

    var abcdef_solution = try solve(abcdef_program, std.testing.allocator);
    defer deinitSolution(&abcdef_solution, std.testing.allocator);

    // const abcdef_solution_string = try solutionToString(abcdef_solution, std.testing.allocator);
    // defer std.testing.allocator.free(abcdef_solution_string);
    // std.debug.print("{s}\n", .{abcdef_solution_string});
    
    var f = try examples.f(std.testing.allocator);
    defer ast.deinitObject(&f, std.testing.allocator);

    try expect(try containsEqualityPattern(abcdef_solution.get("F").?, &.{.{ .{ .path = &.{ "a", "b", "c" } }, .{ .path = &.{ "d", "b", "c" } } }}, f, abcdef_program));

    // test contradictory traits
    var contradictory_traits_program = try examples.contradictoryTraitsProgram(std.testing.allocator);
    defer ast.deinitProgram(&contradictory_traits_program, std.testing.allocator);
    var contradictory_traits_solution = try solve(contradictory_traits_program, std.testing.allocator);
    defer deinitSolution(&contradictory_traits_solution, std.testing.allocator);

    // const contradictory_traits_solution_string = try solutionToString(contradictory_traits_solution, std.testing.allocator);
    // defer std.testing.allocator.free(contradictory_traits_solution_string);
    // std.debug.print("{s}\n", .{contradictory_traits_solution_string});

    try expect(contradictory_traits_solution.get("ContradictoryTraits").?.list.len() == 0);
}
