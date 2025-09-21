const std = @import("std");

const Alignment = std.mem.Alignment;
const Allocator = std.mem.Allocator;
const array_list = std.array_list;

pub fn Aligned(comptime T: type, comptime alignment: ?Alignment) type {
    return struct {
        list: SliceList,

        pub const SliceList = array_list.Aligned([]T, alignment);
        const Self = @This();

        pub const empty: Self = .{
            .list = .empty,
        };

        pub fn initCapacity(allocator: Allocator, num: usize) !Self {
            return .{
                .list = try SliceList.initCapacity(allocator, num),
                .allocator = allocator,
            };
        }
        pub fn deinit(self: *Self, allocator: Allocator) void {
            for (self.list.items) |item| {
                allocator.free(item);
            }
            self.list.deinit(allocator);
        }
        pub fn append(self: *Self, allocator: Allocator, item: []const T) !void {
            const slice = try allocator.dupe(T, item);
            try self.list.append(allocator, slice);
        }
    };
}
