const std = @import("std");

const SourceLocation = std.builtin.SourceLocation;
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const Logger = @This();

writers: Writers = .{},

pub const Formatter = @import("formatter.zig").RuntimeFormatter;

pub const Level = enum(u8) {
    debug = 0,
    info,
    warning,
    @"error",
    critical,
};
pub const Writer_Formatter = struct {
    writer: *Writer,
    formatter: *Formatter,
};
pub const Writers = struct {
    debug: []const Writer_Formatter = &[0]Writer_Formatter{},
    info: []const Writer_Formatter = &[0]Writer_Formatter{},
    warning: []const Writer_Formatter = &[0]Writer_Formatter{},
    @"error": []const Writer_Formatter = &[0]Writer_Formatter{},
    critical: []const Writer_Formatter = &[0]Writer_Formatter{},
};

pub fn load(writers: Writers) Logger {
    return .{
        .writers = writers,
    };
}

pub fn logLevelFilter(comptime level: Level, comptime message_level: Level) bool {
    return @intFromEnum(level) <= @intFromEnum(message_level);
}
pub fn log(
    self: Logger,
    src: SourceLocation,
    comptime level: Level,
    allocator: Allocator,
    comptime fmt: []const u8,
    args: anytype,
) !void {
    const winfo = @typeInfo(Writers).@"struct";
    inline for (winfo.fields, 0..) |field, i| {
        const ws = @field(self.writers, field.name);
        for (ws) |w| {
            if (logLevelFilter(@enumFromInt(i), level)) {
                const message = try std.fmt.allocPrint(allocator, fmt, args);
                defer allocator.free(message);
                const logstr = try w.formatter.log(src, level, allocator, message);
                defer allocator.free(logstr);
                try w.writer.writeAll(logstr);
            }
        }
    }
}

pub fn debug(
    self: Logger,
    src: SourceLocation,
    allocator: Allocator,
    comptime fmt: []const u8,
    args: anytype,
) !void {
    try self.log(src, .debug, allocator, fmt, args);
}
pub fn info(
    self: Logger,
    src: SourceLocation,
    allocator: Allocator,
    comptime fmt: []const u8,
    args: anytype,
) !void {
    try self.log(src, .info, allocator, fmt, args);
}
pub fn warning(
    self: Logger,
    src: SourceLocation,
    allocator: Allocator,
    comptime fmt: []const u8,
    args: anytype,
) !void {
    try self.log(src, .warning, allocator, fmt, args);
}
pub fn @"error"(
    self: Logger,
    src: SourceLocation,
    allocator: Allocator,
    comptime fmt: []const u8,
    args: anytype,
) !void {
    try self.log(src, .@"error", allocator, fmt, args);
}
pub fn critical(
    self: Logger,
    src: SourceLocation,
    allocator: Allocator,
    comptime fmt: []const u8,
    args: anytype,
) !void {
    try self.log(src, .critical, allocator, fmt, args);
}

test Logger {
    const allocator = std.testing.allocator;
    var dbuf: [64]u8 = undefined;
    var ebuf: [64]u8 = undefined;
    var dw = Writer.fixed(&dbuf);
    var ew = Writer.fixed(&ebuf);

    var rf: Formatter = .empty;
    defer rf.deinit(allocator);
    rf.levelcolor.@"error" = .{ .foreground = .red, .font = .italic };
    try rf.feed("{(filename)s} |" ++
        " {(level)s} {(levelno)s} |" ++
        " {(name)s} |" ++
        " {(message)s}", allocator);

    const logger = Logger.load(.{
        .debug = &.{
            .{
                .formatter = &rf,
                .writer = &dw,
            },
        },
        .@"error" = &.{
            .{
                .formatter = &rf,
                .writer = &ew,
            },
        },
    });

    try logger.info(@src(), allocator, "{}", .{123});
    try logger.@"error"(@src(), allocator, "{}", .{321});

    try std.testing.expect(std.mem.eql(u8, dw.buffer[0..dw.end], "root.zig | info 1 | root | 123\nroot.zig | error 3 | root | 321\n"));
    try std.testing.expect(std.mem.eql(u8, ew.buffer[0..ew.end], "root.zig | error 3 | root | 321\n"));
}
