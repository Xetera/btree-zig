const std = @import("std");
const testing = std.testing;

const SearchResultKind = enum { Found, Missing, OutOfBoundsFront, OutOfBoundsBack };

const SearchResult = union(SearchResultKind) {
    Found: usize,
    // reporting the indexes here to allow insertion
    Missing: usize,
    OutOfBoundsFront,
    OutOfBoundsBack,

    fn ok(self: *const SearchResult) bool {
        return self.* == .Found;
    }
    fn index(self: *const SearchResult, size: usize) usize {
        return switch (self.*) {
            .Found => |i| i,
            .Missing => |i| i,
            .OutOfBoundsFront => 0,
            .OutOfBoundsBack => size - 1,
        };
    }
};

const InsertResultKind = enum(u8) {
    Inserted,
    MaxCapacity,
};

const NodeInsert = struct {
    index: usize,
    search_result: SearchResult,
};

const InsertResult = union(InsertResultKind) {
    Inserted: NodeInsert,
    MaxCapacity,
};

const NodeInsertResultKind = enum(u8) {
    Inserted,
    Split,
};

const NodeSplit = struct {
    // root: ?*Node,
};

const NodeInsertResult = union(NodeInsertResultKind) {
    Inserted,
    Split: NodeSplit,
};

const InsertError = error{
    MaxCapacity,
    OutOfMemory,
};

fn splice(comptime T: type, data: []T, size: *usize, index: usize, datum: T) void {
    std.debug.assert(index <= size.*);
    var register = datum;
    for (index..size.* + 1) |i| {
        // std.debug.print("i = {}\n", .{i});
        const temp = data[i];
        data[i] = register;
        register = temp;
    }
    size.* += 1;
}

const SortedSet = struct {
    data: [MAX_NODE_CAPACTIY]u32,
    size: usize,
    pub fn init(allocator: *const std.mem.Allocator) !*SortedSet {
        const new_data = [_]u32{0} ** MAX_NODE_CAPACTIY;
        const set = try allocator.create(SortedSet);
        set.* = SortedSet{
            .data = new_data,
            .size = 0,
        };
        return set;
    }
    pub fn deinit(self: *SortedSet, allocator: *const std.mem.Allocator) void {
        allocator.destroy(self);
    }
    pub inline fn at(self: *const SortedSet, index: usize) u32 {
        return self.data[index];
    }
    pub fn binary_search(self: *const SortedSet, comp: *const Comparator) SearchResult {
        if (self.is_empty()) {
            return SearchResult.OutOfBoundsFront;
        }
        var l: usize = 0;
        var r: usize = self.size - 1;
        if (comp.compare(self.at(l)) == .lt) {
            return SearchResult.OutOfBoundsFront;
        }
        if (comp.compare(self.at(r)) == .gt) {
            return SearchResult.OutOfBoundsBack;
        }
        while (l <= r) {
            // safe from overflow
            const mid: usize = l + ((r - l) / 2);
            const datum = self.at(mid);
            switch (comp.compare(datum)) {
                .eq => return SearchResult{ .Found = mid },
                .lt => r = mid - 1,
                .gt => l = mid + 1,
            }
        }
        // std.debug.print("missing at index {} {}\n", .{ l, r });
        return SearchResult{ .Missing = l };
    }
    pub inline fn is_full(self: *const SortedSet) bool {
        std.debug.assert(self.size <= MAX_NODE_CAPACTIY);
        return self.size == MAX_NODE_CAPACTIY;
    }
    pub inline fn is_empty(self: *const SortedSet) bool {
        std.debug.assert(self.size <= MAX_NODE_CAPACTIY);
        return self.size == 0;
    }
    // Keep the set sorted on insert
    pub fn insert(self: *SortedSet, data: u32) InsertResult {
        if (self.is_full()) {
            return InsertResult.MaxCapacity;
        }
        const comp = Comparator{ .target = data };
        const result = self.binary_search(&comp);
        switch (result) {
            .Found => |index| {
                self.insert_at(index, data);
                return InsertResult{ .Inserted = NodeInsert{ .index = index, .search_result = result } };
            },
            .Missing => |missing| {
                self.insert_at(missing, data);
                return InsertResult{ .Inserted = NodeInsert{ .index = missing, .search_result = result } };
            },
            .OutOfBoundsFront => {
                const index = 0;
                self.insert_at(0, data);
                return InsertResult{ .Inserted = NodeInsert{ .index = index, .search_result = result } };
            },
            .OutOfBoundsBack => {
                const index = self.size;
                self.insert_at(self.size, data);
                return InsertResult{ .Inserted = NodeInsert{ .index = index, .search_result = result } };
            },
        }
    }
    pub fn head(self: *const SortedSet) u32 {
        std.debug.assert(!self.is_empty());
        return self.at(0);
    }

    // internals

    fn insert_at(self: *SortedSet, index: usize, datum: u32) void {
        splice(u32, &self.data, &self.size, index, datum);
    }
    fn split_values(self: *SortedSet, other: *SortedSet, pop_head: bool) u32 {
        // return split_items(u32, 0, &self.data, &other.data, &self.size, &other.size);
        const size = self.size;
        // // // ceil((m-1)/2)
        const anchor = std.math.divCeil(usize, size - 1, 2) catch {
            @panic("Denominator for divCeil is 0");
        };
        const out = self.data[anchor];
        if (pop_head) {
            self.data[anchor] = 0;
            for (anchor + 1..size, 0..) |i, j| {
                other.data[j] = self.data[i];
                self.data[i] = 0;
            }
            other.size = size - anchor - 1;
            self.size = anchor;
        } else {
            for (anchor..size, 0..) |i, j| {
                other.data[j] = self.data[i];
                self.data[i] = 0;
            }
            other.size = size - anchor;
            self.size = anchor;
        }
        return out;
    }
};

fn divide_children(l: []?*Node, r: []?*Node, l_size: *usize, r_size: *usize) void {
    const anchor = std.math.divCeil(usize, l_size.*, 2) catch {
        @panic("Denominator for divCeil is 0");
    };
    for (anchor..l_size.*, 0..) |i, j| {
        r[j] = l[i];
        l[i] = null;
    }

    r_size.* = l_size.* - anchor;
    l_size.* = anchor;
}

const BTree = struct {
    root: *Node,
    height: u8,
    pub fn init(allocator: *const std.mem.Allocator) !BTree {
        const set = try SortedSet.init(allocator);
        const root = try Node.init_leaf(allocator, set);
        return BTree{
            .root = root,
            .height = 0,
        };
    }
    pub fn deinit(self: *BTree) void {
        std.debug.print("deiniting btree\n", .{});
        self.root.deinit();
    }
    pub fn insert_many(self: *BTree, data: []const u32) !void {
        for (data) |datum| {
            _ = try self.insert(datum);
        }
    }
    pub fn insert(self: *BTree, data: u32) !NodeInsertResult {
        std.debug.print("inserting {}\n", .{data});
        const result = try self.root.insert(data);
        while (self.root.parent) |parent| {
            self.root = parent;
        }
        return result;
    }
    pub fn search(self: *const BTree, comparator: *const Comparator) ?u32 {
        return self.root.search(comparator);
    }
    pub fn print(self: *const BTree) void {
        self.root.print();
    }
    pub fn descend_to(self: *const BTree, comparator: *const Comparator) Iterator {
        return self.root.descend_to(comparator);
    }
    // fn find_leaf(node: *Node, data: u32) Node {}
};

const MAX_NODE_CAPACTIY: usize = 10;
const MAX_CHILDREN_CAPACITY: usize = MAX_NODE_CAPACTIY + 1;

const Descent = struct {
    node: *Node,
    index: usize,
};

const NodePointer = struct {
    node: *Node,
    index: usize,
};
const NodeTypeKind = enum {
    Leaf,
    Internal,
};

const Direction = enum {
    Forward,
    Backward,
};

const Iterator = struct {
    node: *Node,
    ended: bool,
    index: usize,
    pub fn init(node: *Node, index: usize) Iterator {
        std.debug.assert(node.type == .Leaf);
        return Iterator{
            .node = node,
            .index = index,
            .ended = false,
        };
    }
    pub fn next(self: *Iterator) ?u32 {
        if (self.ended) {
            return null;
        }
        std.debug.assert(self.node.type == .Leaf);
        const out = self.node.data.at(self.index);
        if (self.index == self.node.data.size - 1) {
            if (self.node.type.Leaf.next) |node| {
                self.node = node;
                self.index = 0;
            } else {
                self.ended = true;
            }
        } else {
            self.index += 1;
        }
        return out;
    }
    pub fn prev(self: *Iterator) ?u32 {
        if (self.ended) {
            return null;
        }
        std.debug.assert(self.node.type == .Leaf);
        const out = self.node.data.at(self.index);
        if (self.index == 0) {
            if (self.node.type.Leaf.prev) |node| {
                self.node = node;
                self.index = node.data.size - 1;
            } else {
                self.ended = true;
            }
        } else {
            self.index -= 1;
        }
        return out;
    }
};

const NodeType = union(NodeTypeKind) { Leaf: struct { prev: ?*Node, next: ?*Node }, Internal };
const Node = struct {
    type: NodeType,
    allocator: *const std.mem.Allocator,
    // size: usize,
    children: [MAX_CHILDREN_CAPACITY]?*Node,
    children_count: usize,
    data: *SortedSet,
    parent: ?*Node,
    pub fn init_leaf(allocator: *const std.mem.Allocator, data_in: *SortedSet) !*Node {
        const type_in = NodeType{ .Leaf = .{ .prev = null, .next = null } };
        return Node.init(allocator, data_in, type_in);
    }
    pub fn init_internal(allocator: *const std.mem.Allocator, data_in: *SortedSet) !*Node {
        const type_in = NodeType{ .Internal = {} };
        return Node.init(allocator, data_in, type_in);
    }
    pub fn init(allocator: *const std.mem.Allocator, data_in: *SortedSet, type_in: NodeType) !*Node {
        const node = try allocator.create(Node);
        node.* = Node{
            .allocator = allocator,
            // .size = size,
            .type = type_in,
            .children = [_]?*Node{null} ** MAX_CHILDREN_CAPACITY,
            .children_count = 0,
            .data = data_in,
            .parent = null,
        };
        return node;
    }
    pub fn deinit(self: *Node) void {
        for (self.children) |child| {
            if (child) |c| {
                c.deinit();
            }
        }
        self.data.deinit(self.allocator);
        self.allocator.destroy(self);
    }
    pub fn new(allocator: *const std.mem.Allocator, data_in: *SortedSet) !Node {
        return Node{
            .allocator = allocator,
            // .size = size,
            .type = NodeType{ .Leaf = .{ .prev = null, .next = null } },
            .children = [_]?*Node{null} ** MAX_CHILDREN_CAPACITY,
            .children_count = 0,
            .data = data_in,
            .parent = null,
        };
    }
    pub fn child_at(self: *const Node, index: usize) *Node {
        if (self.children[index]) |c| {
            return c;
        }
        std.debug.panic("Children of nodes cannot be null", .{});
    }
    pub fn print(self: *const Node) void {
        std.debug.print("tree:\n", .{});
        self.print_node(0, 0);
    }
    fn print_node(self: *const Node, depth: usize, child: usize) void {
        if (depth > 0) {
            for (0..depth - 1) |_| {
                std.debug.print("\x1b[90m│   \x1b[0m", .{});
            }
        }
        // std.debug.print("{*}", .{self.parent});
        if (self.parent) |parent| {
            if (parent.children_count > 0) {
                if (parent.children_count - 1 == child) {
                    std.debug.print("\x1b[90m└─\x1b[0m", .{});
                } else {
                    std.debug.print("\x1b[90m├─\x1b[0m", .{});
                }
                for (0..depth) |_| {
                    std.debug.print("\x1b[90m─\x1b[0m", .{});
                }
            }
        }
        std.debug.print("[", .{});
        for (0..self.data.size) |i| {
            std.debug.print("{d}", .{self.data.data[i]});
            if (i != self.data.size - 1) {
                std.debug.print(", ", .{});
            }
        }
        if (self.type == .Internal) {
            // print tags in gray
            if (depth == 0) {
                std.debug.print("]\x1b[90m (root)\x1b[0m\n", .{});
            } else {
                std.debug.print("]\x1b[90m (internal)\x1b[0m\n", .{});
            }
        } else if (self.type == .Leaf) {
            std.debug.print("]\x1b[90m (leaf {d})\x1b[0m\n", .{depth});
        }
        switch (self.type) {
            .Internal => {
                for (0..self.children_count) |i| {
                    const node = self.children[i];
                    if (node) |n| {
                        n.print_node(depth + 1, i);
                    }
                }
            },
            .Leaf => {},
        }
    }
    pub inline fn first_child(self: *const Node) *Node {
        return self.child_at(0);
    }
    pub inline fn last_child(self: *const Node) *Node {
        return self.child_at(self.children_count - 1);
    }
    pub fn search(self: *const Node, comparator: *const Comparator) ?u32 {
        const result = self.data.binary_search(comparator);
        if (self.type == .Leaf) {
            switch (result) {
                .Found => |index| return self.data.at(index),
                else => return null,
            }
        }
        switch (result) {
            .Found => |index| {
                const found = self.child_at(index + 1);
                return found.search(comparator);
            },
            .OutOfBoundsFront => {
                return self.first_child().search(comparator);
            },
            .OutOfBoundsBack => {
                return self.last_child().search(comparator);
            },
            .Missing => |missing| {
                return self.child_at(missing).search(comparator);
            },
        }
        return null;
    }
    pub fn descend_to(self: *Node, comparator: *const Comparator) Iterator {
        const descent = self.descend(comparator);
        return Iterator.init(descent.node, descent.index);
    }
    // Descend always descends to _some_ leaf node
    pub fn descend(self: *Node, comparator: *const Comparator) Descent {
        var current = self;
        var found_index: usize = 0;
        std.debug.print("descending to leaf node\n", .{});
        while (current.type != .Leaf) {
            const result = current.data.binary_search(comparator);
            switch (result) {
                .Found => |index| {
                    found_index = index + 1;
                    // if the value is found exactly, go to the right child to find the first instance
                    current = current.child_at(index + 1);
                },
                .Missing => |missing| {
                    found_index = missing;
                    current = current.child_at(missing);
                },
                .OutOfBoundsFront => {
                    found_index = 0;
                    current = current.first_child();
                },
                .OutOfBoundsBack => {
                    found_index = current.children_count - 1;
                    current = current.last_child();
                },
            }
        }
        const node_placement = current.data.binary_search(comparator);
        const index = node_placement.index(current.data.size);
        return Descent{ .node = current, .index = index };
    }
    // only used for internal keys
    fn insert_key(self: *Node, datum: u32) InsertResult {
        std.debug.assert(self.type == .Internal);
        const result = self.data.insert(datum);
        std.debug.assert(result == .Inserted);
        return result;
    }
    pub fn insert(self: *Node, datum: u32) InsertError!NodeInsertResult {
        if (self.type == .Leaf) {
            const result = self.data.insert(datum);
            std.debug.assert(result == .Inserted);
            if (self.data.is_full()) {
                const split_result = try self.split();
                return NodeInsertResult{ .Split = split_result };
            }
        } else {
            const comparator = Comparator{ .target = datum };
            const descent = self.descend(&comparator);
            const leaf = descent.node;
            return leaf.insert(datum);
        }
        std.debug.assert(self.data.size > 0);
        return NodeInsertResult{ .Inserted = {} };
    }
    // pub fn scan_forward(self: *Node) ?*Node {}
    fn find_child(self: *const Node, child: *const Node) ?usize {
        for (0..self.children_count) |i| {
            if (self.children[i] == child) {
                return i;
            }
        }
        return null;
    }
    fn split(self: *Node) !NodeSplit {
        // var top = self;
        // while (top.parent) |parent| {
        //     top = parent;
        // }
        // top.print();
        const new_set = try SortedSet.init(self.allocator);
        const pop_head = self.type == .Internal;
        const head = self.data.split_values(new_set, pop_head);
        const right = blk: {
            if (self.type == .Internal) {
                break :blk try Node.init_internal(self.allocator, new_set);
            } else {
                break :blk try Node.init_leaf(self.allocator, new_set);
            }
        };
        if (self.type == .Leaf) {
            self.type.Leaf.next = right;
            right.type.Leaf.prev = self;
            std.debug.print("</> splitting leaf node\n", .{});
        } else {
            std.debug.print("</> splitting internal node\n", .{});
        }
        var found_parent: *Node = self;
        if (self.parent) |parent| {
            std.debug.assert(parent.type == .Internal);
            const result = parent.insert_key(head);
            if (result == .Inserted) {
                splice(?*Node, &parent.children, &parent.children_count, result.Inserted.index + 1, right);
            }
            if (self.type == .Internal) {
                move_children(self, right);
            }
            std.debug.assert(result == .Inserted);
            right.parent = parent;
            found_parent = parent;
        } else {
            std.debug.print("<!> root split\n", .{});
            // root split
            const parent_set = try SortedSet.init(self.allocator);
            const parent = try Node.init_internal(self.allocator, parent_set);
            const result = parent.insert_key(head);
            std.debug.assert(result == .Inserted);
            parent.children[0] = self;
            parent.children[1] = right;
            parent.children_count = 2;
            right.parent = parent;
            self.parent = parent;
            if (self.type == .Internal) {
                move_children(self, right);
                std.debug.assert(self.data.size == self.children_count - 1);
                std.debug.assert(right.data.size == right.children_count - 1);
            }
            found_parent = parent;
        }
        if (found_parent.data.is_full()) {
            _ = try found_parent.split();
        }
        return NodeSplit{};
    }
    fn move_children(self: *Node, other: *Node) void {
        divide_children(&self.children, &other.children, &self.children_count, &other.children_count);
        reparent_children(other);
    }
    fn reparent_children(node: *Node) void {
        for (node.children) |child| {
            if (child) |c| {
                c.parent = node;
            }
        }
    }
};

const Comparator = struct {
    target: u32,
    fn compare(self: *const Comparator, other: u32) std.math.Order {
        return std.math.order(self.target, other);
    }
};

pub fn main() !void {
    const stdout = std.io.getStdOut().writer();
    try stdout.print("target = {s}\n", .{"hello"});
    const comparator = Comparator{ .target = 1 };
    var bt = try make_nodes(&std.heap.page_allocator);
    defer bt.deinit();
    const result = bt.data.binary_search(&comparator);
    std.debug.print("result = {?}\n", .{result});
}

fn make_set(allocator: *const std.mem.Allocator, list: []const u32) !*SortedSet {
    var data = [_]u32{0} ** MAX_NODE_CAPACTIY;
    for (list, 0..) |datum, i| {
        data[i] = datum;
    }
    const set = try allocator.create(SortedSet);
    set.* = SortedSet{
        .data = data,
        .size = list.len,
    };
    return set;
}

fn make_nodes(allocator: *const std.mem.Allocator) !*Node {
    const set = try make_set(allocator, &[_]u32{ 1, 2, 3, 4 });
    // this doesn't have to be heap allocated but whatever
    const node = try Node.init(allocator, set, NodeType{ .Leaf = .{ .prev = null, .next = null } });
    return node;
}

fn fischer_yates(list: []u32) !void {
    var prng = std.Random.DefaultPrng.init(blk: {
        var seed: u64 = undefined;
        try std.posix.getrandom(std.mem.asBytes(&seed));
        break :blk seed;
    });

    std.Random.shuffleWithIndex(prng.random(), u32, list, u32);
}

test "btree is leaf" {
    var node = try make_nodes(&std.testing.allocator);
    try testing.expect(node.type == .Leaf);
    node.deinit();
}

test "btree search in set" {
    const comparator = Comparator{ .target = 1 };
    var node = try make_nodes(&std.testing.allocator);
    defer node.deinit();
    const result = node.data.binary_search(&comparator);
    try testing.expect(result.ok());
}
test "btree search in set end" {
    const comparator = Comparator{ .target = 3 };
    var node = try make_nodes(&std.testing.allocator);
    const result = node.data.binary_search(&comparator);
    try testing.expect(result.ok());
    node.deinit();
}

test "btree search outside set" {
    const comparator = Comparator{ .target = 0 };
    var bt = try make_nodes(&std.testing.allocator);
    const result = bt.data.binary_search(&comparator);
    try testing.expect(!result.ok());
    bt.deinit();
}

test "btree search outside set past end" {
    const comparator = Comparator{ .target = 100000 };
    var bt = try make_nodes(&std.testing.allocator);
    _ = bt.data.binary_search(&comparator);
    bt.deinit();
}

test "iterators" {
    var bt = try BTree.init(&std.testing.allocator);
    defer bt.deinit();
    for (0..100) |i| {
        _ = try bt.insert(@intCast(i));
    }
    bt.print();
    var target: u32 = 3;
    var iterator = bt.descend_to(&Comparator{ .target = target });
    var latest: u32 = 0;
    while (iterator.next()) |value| {
        try testing.expect(value == target);
        target += 1;
        latest = value;
    }
    try testing.expect(latest == 99);

    target = 42;
    var iterator2 = bt.descend_to(&Comparator{ .target = target });
    while (iterator2.prev()) |value| {
        std.debug.print("value = {}\n", .{value});
        try testing.expect(value == target);
        latest = value;
        if (target > 0) {
            target -= 1;
        }
    }
    try testing.expect(latest == 0);
}

test "not found iterator" {
    var bt = try BTree.init(&std.testing.allocator);
    defer bt.deinit();
    for (0..10) |i| {
        _ = try bt.insert(@intCast(i));
    }
    var iterator = bt.descend_to(&Comparator{ .target = 50 });
    while (iterator.next()) |value| {
        std.debug.print("value = {}\n", .{value});
    }
}

test "insert into set" {
    var bt = try make_nodes(&std.testing.allocator);
    defer bt.deinit();
    // const result = bt.data.binary_search(&comparator);
    var setA = bt.data;
    const result = setA.insert(1);
    try testing.expect(result == .Inserted);
    try testing.expect(setA.data[0] == 1);
    try testing.expect(setA.data[1] == 1);
    try testing.expect(setA.data[2] == 2);
    try testing.expect(setA.data[3] == 3);
    try testing.expect(setA.data[4] == 4);
    try testing.expect(setA.size == 5);
}

test "insert into set at front" {
    var bt = try make_nodes(&std.testing.allocator);
    defer bt.deinit();
    // const result = bt.data.binary_search(&comparator);
    var setA = bt.data;
    const result = setA.insert(0);
    try testing.expect(result == .Inserted);
    try testing.expect(setA.data[0] == 0);
    try testing.expect(setA.data[1] == 1);
    try testing.expect(setA.data[2] == 2);
    try testing.expect(setA.data[3] == 3);
    try testing.expect(setA.data[4] == 4);
    try testing.expect(setA.size == 5);
}

test "descend and read" {
    var t = try BTree.init(&std.testing.allocator);
    defer t.deinit();
    const size = 1000;
    var values = [_]u32{0} ** size;
    // errdefer std.log.debug("failed to insert values", .{});
    // errdefer t.print();
    for (1..size) |i| {
        values[@intCast(i - 1)] = @intCast(i);
    }
    // shuffle the array
    try fischer_yates(&values);
    const half: []const u32 = values[0 .. size / 2];
    try t.insert_many(half);
    t.print();
    for (half) |value| {
        const comparator = Comparator{ .target = value };
        const found = t.search(&comparator);
        try testing.expect(found == value);
    }
}

test "insert into btree" {
    var t = try BTree.init(&std.testing.allocator);
    defer t.deinit();
    t.print();
    for (0..MAX_NODE_CAPACTIY - 1) |i| {
        _ = try t.insert(@intCast(i));
    }
    t.print();
    try testing.expect(t.root.data.size == MAX_NODE_CAPACTIY - 1);
    try testing.expect(t.root.data.data[0] == 0);
    // try testing.expect(t.root.data.data[MAX_NODE_CAPACTIY - 1] == MAX_NODE_CAPACTIY);
}
