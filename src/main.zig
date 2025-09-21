const std = @import("std");
const log = @import("log");

pub fn main() !void {
    const allocator = std.heap.page_allocator;

    var buf: [1]u8 = undefined;
    var dw = std.fs.File.stdout().writer(&buf);
    var ew = std.fs.File.stderr().writer(&buf);
    var rfnc: log.Formatter = try .initNonColor(allocator);
    defer rfnc.deinit(allocator);
    var rfc: log.Formatter = try .initColor(allocator);
    defer rfc.deinit(allocator);
    var logger = log.load(.{
        .debug = &.{
            .{ .formatter = &rfc, .writer = &dw.interface },
            .{ .formatter = &rfnc, .writer = &dw.interface },
        },
        .@"error" = &.{
            .{ .formatter = &rfnc, .writer = &ew.interface },
        },
    });
    try logger.debug(@src(), allocator, "Debug {s}!", .{"World"});
    try logger.info(@src(), allocator, "Info {s}!", .{"World"});
    try logger.warning(@src(), allocator, "Warning {s}!", .{"World"});
    try logger.@"error"(@src(), allocator, "Error {s}!", .{"World"});
    try logger.critical(@src(), allocator, "Critical {s}!", .{"World"});
}
