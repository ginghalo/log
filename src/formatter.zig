const std = @import("std");
const builtin = @import("builtin");
const logger = @import("root.zig");
const Time = @import("time");
const SliceArray = @import("slice_array.zig").Aligned(u8, null);
const U8Array = std.array_list.Aligned(u8, null);
const FormatTypeArray = std.array_list.Aligned(FormatType, null);

const Level = logger.Level;
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const StructField = std.builtin.Type.StructField;
const Declaration = std.builtin.Type.Declaration;
const SourceLocation = std.builtin.SourceLocation;

const cpPrint = std.fmt.comptimePrint;

const Formatter = @This();

pub const str = []const u8;
pub const str0 = [:0]const u8;

pub const default_fmt = "{(name)s}:{(process)s} |" ++
    " {(filename)s}:{(lineno)s} |" ++
    " {(asctime)s} |" ++
    " {(font)s}{(font_back_color)s}{(font_fore_color)s}{(level)s} {(levelno)s}{(font_end)s} |" ++
    " {(font_fore_color)s}{(message)s}{(font_end)s}";
pub const default_formatter = DEFAULT_FORMATTER: {
    var f: ComptimeFormatter = .init(default_fmt) catch unreachable;
    f.levelcolor = .{
        .debug = .{ .foreground = .cyan },
        .info = .{ .foreground = .green },
        .warning = .{ .foreground = .yellow },
        .@"error" = .{ .font = .bold, .foreground = .red },
        .critical = .{ .font = .bold, .foreground = .white, .background = .red },
    };
    break :DEFAULT_FORMATTER f;
};
pub const default_noncolor_fmt = "{(name)s}:{(process)s} |" ++
    " {(filename)s}:{(lineno)s} |" ++
    " {(asctime)s} |" ++
    " {(level)s} {(levelno)s} |" ++
    " {(message)s}";
pub const default_noncolor_formatter = DEFAULT_SIMPLE_FORMATTER: {
    const f: ComptimeFormatter = .init(default_noncolor_fmt) catch unreachable;
    break :DEFAULT_SIMPLE_FORMATTER f;
};

pub const Color = enum(u8) {
    black = 0,
    red,
    green,
    yellow,
    blue,
    magenta,
    cyan,
    white,
    default = 9,
};
pub const Font = enum(u8) {
    bold = 1,
    blurring,
    italic,
    underline,
    blink,
    inverse = 7,
    stealthy,
    strikethrough,
};
pub const FontColor = struct {
    background: Color = .default,
    foreground: Color = .default,
    font: ?Font = null,
};
pub const LevelColor = struct {
    debug: FontColor = .{ .font = null, .foreground = .cyan },
    info: FontColor = .{ .font = null, .foreground = .green },
    warning: FontColor = .{ .font = null, .foreground = .yellow },
    @"error": FontColor = .{ .font = .bold, .foreground = .red },
    critical: FontColor = .{ .font = .bold, .background = .white, .foreground = .magenta },
};
pub const FormatType = enum(u8) {
    asctime,
    font,
    font_back_color,
    font_end,
    font_fore_color,
    filename,
    level,
    levelno,
    lineno,
    message,
    msecs,
    name,
    process,
};
pub const Format = union(FormatType) {
    asctime: void,
    font: ?Font,
    font_back_color: Color,
    font_end: void,
    font_fore_color: Color,
    filename: SourceLocation,
    level: Level,
    levelno: Level,
    lineno: SourceLocation,
    message: str,
    msecs: void,
    name: SourceLocation,
    process: void,
    pub fn get(fmt: Format, allocator: Allocator) !str {
        switch (fmt) {
            .asctime => {
                const t = Time.init(null);
                return try t.allocPrint("{(years)}/{(months):0>2}/{(days):0>2} {(hours):0>2}:{(minutes):0>2}:{(seconds):0>2}.{(mseconds):0>3}", allocator);
            },
            .filename => |s| {
                return try allocator.dupe(u8, s.file);
            },
            .font => |f| {
                if (f) |font| {
                    return try std.fmt.allocPrint(allocator, "\x1B[{}m", .{@intFromEnum(font)});
                } else {
                    return allocator.dupe(u8, "");
                }
            },
            .font_back_color => |bgc| {
                return try std.fmt.allocPrint(allocator, "\x1B[{}m", .{@intFromEnum(bgc) + 40});
            },
            .font_end => {
                return try std.fmt.allocPrint(allocator, "\x1B[0m", .{});
            },
            .font_fore_color => |fgc| {
                return try std.fmt.allocPrint(allocator, "\x1B[{}m", .{@intFromEnum(fgc) + 30});
            },
            .level => |l| {
                return try allocator.dupe(u8, @tagName(l));
            },
            .levelno => |l| {
                return try std.fmt.allocPrint(allocator, "{}", .{@intFromEnum(l)});
            },
            .lineno => |s| {
                return try std.fmt.allocPrint(allocator, "{}", .{s.line});
            },
            .message => |m| {
                return try allocator.dupe(u8, m);
            },
            .msecs => {
                const t = Time.init(null);
                return try t.allocPrint("{(msts)}", allocator);
            },
            .name => |s| {
                return try allocator.dupe(u8, s.fn_name);
            },
            .process => {
                const process = switch (builtin.os.tag) {
                    .windows => std.os.windows.GetCurrentProcessId(),
                    .linux => std.os.linux.getpid(),
                    else => 0,
                };
                return try std.fmt.allocPrint(allocator, "{}", .{process});
            },
        }
    }
};

pub const ComptimeFormatter = struct {
    format: str,
    types: []const FormatType,
    levelcolor: LevelColor = .{},

    fn str2str0(comptime s: str) str0 {
        return (s ++ .{0})[0..s.len :0];
    }
    fn addField(comptime T: type, comptime fieldname: str, comptime value: u8) type {
        const info = @typeInfo(T).@"struct";
        return @Type(.{ .@"struct" = .{
            .layout = .auto,
            .decls = &[_]Declaration{},
            .is_tuple = false,
            .fields = info.fields ++ .{StructField{
                .type = u8,
                .is_comptime = true,
                .alignment = @alignOf(u8),
                .default_value_ptr = &value,
                .name = str2str0(fieldname),
            }},
        } });
    }
    fn indexOf(comptime slice: []const str, comptime value: str) ?usize {
        for (0..slice.len) |i| if (std.mem.eql(u8, slice[i], value) == true) return i;
        return null;
    }
    pub fn init(comptime fmt: str) !ComptimeFormatter {
        const info = @typeInfo(FormatType).@"enum";
        const fieldnames = comptime FIELDNAMES: {
            var fieldnames_ptr: []const []const u8 = &[0]str{};
            for (info.fields) |field| {
                fieldnames_ptr = fieldnames_ptr ++ .{field.name};
            }
            break :FIELDNAMES fieldnames_ptr;
        };

        comptime var fmtstr: str = "";

        comptime var types: []const FormatType = &[0]FormatType{};

        comptime var idx: usize = 0;
        comptime var end: usize = 0;
        @setEvalBranchQuota(@max(fmt.len * 500, 1000));
        comptime while (idx + end < fmt.len) {
            if (fmt[idx + end] == '{') {
                fmtstr = fmtstr ++ fmt[idx..][0 .. end + 1];
                if (fmt[idx + end + 1] != '(') return error.@"Must have '(' after '%'!";
                if (std.mem.indexOfScalar(u8, fmt[idx + end + 1 ..], ')')) |index| {
                    idx += end + 1;
                    end = 0;
                    if (indexOf(fieldnames, fmt[idx + 1 ..][0 .. index - 1])) |i| {
                        types = types ++ .{@as(FormatType, @enumFromInt(i))};
                    } else {
                        return error.@"Must one of the tag of 'FormatType'!";
                    }
                    idx += index + 1;
                } else {
                    return error.@"Must have ')' after '('!";
                }
            } else {
                end += 1;
            }
        };
        comptime if (end > 0) {
            fmtstr = fmtstr ++ fmt[idx..][0..end];
        };

        return .{ .format = fmtstr ++ "\n", .types = types };
    }
    pub fn ArgsType(comptime self: ComptimeFormatter) type {
        comptime var t: type = @Type(.{ .@"struct" = .{
            .layout = .auto,
            .is_tuple = true,
            .decls = &[0]Declaration{},
            .fields = &[0]StructField{},
        } });
        inline for (self.types, 0..) |_, i| {
            const info = @typeInfo(t).@"struct";
            const fvt = str;
            t = @Type(.{ .@"struct" = .{
                .layout = .auto,
                .is_tuple = true,
                .decls = &[0]Declaration{},
                .fields = info.fields ++ .{StructField{
                    .type = fvt,
                    .is_comptime = false,
                    .alignment = @alignOf(fvt),
                    .name = cpPrint("{}", .{i}),
                    .default_value_ptr = null,
                }},
            } });
        }
        return t;
    }
    pub fn log(comptime self: ComptimeFormatter, comptime src: SourceLocation, comptime level: Level, allocator: Allocator, message: str) !str {
        const AT = ArgsType(self);
        var at: AT = undefined;
        var aa = std.heap.ArenaAllocator.init(allocator);
        const aallocator = aa.allocator();
        defer aa.deinit();

        @setEvalBranchQuota(@max(1000, self.types.len * 500));
        inline for (self.types, 0..) |ft, i| {
            switch (ft) {
                .asctime => {
                    const f = Format{ .asctime = {} };
                    const s = try f.get(aallocator);
                    @field(at, cpPrint("{}", .{i})) = s;
                },
                .filename => {
                    const f = Format{ .filename = src };
                    const s = try f.get(aallocator);
                    @field(at, cpPrint("{}", .{i})) = s;
                },
                .font => {
                    if (@field(self.levelcolor, @tagName(level)).font) |font| {
                        const f = Format{ .font = font };
                        const s = try f.get(aallocator);
                        @field(at, cpPrint("{}", .{i})) = s;
                    } else {
                        @field(at, cpPrint("{}", .{i})) = "";
                    }
                },
                .font_back_color => {
                    const f = Format{ .font_back_color = @field(self.levelcolor, @tagName(level)).background };
                    const s = try f.get(aallocator);
                    @field(at, cpPrint("{}", .{i})) = s;
                },
                .font_end => {
                    const f = Format{ .font_end = {} };
                    const s = try f.get(aallocator);
                    @field(at, cpPrint("{}", .{i})) = s;
                },
                .font_fore_color => {
                    const f = Format{ .font_fore_color = @field(self.levelcolor, @tagName(level)).foreground };
                    const s = try f.get(aallocator);
                    @field(at, cpPrint("{}", .{i})) = s;
                },
                .level => {
                    const f = Format{ .level = level };
                    const s = try f.get(aallocator);
                    @field(at, cpPrint("{}", .{i})) = s;
                },
                .levelno => {
                    const f = Format{ .levelno = level };
                    const d = try f.get(aallocator);
                    @field(at, cpPrint("{}", .{i})) = d;
                },
                .lineno => {
                    const f = Format{ .lineno = src };
                    const d = try f.get(aallocator);
                    @field(at, cpPrint("{}", .{i})) = d;
                },
                .process => {
                    const f = Format{ .process = {} };
                    const d = try f.get(aallocator);
                    @field(at, cpPrint("{}", .{i})) = d;
                },
                .message => {
                    @field(at, cpPrint("{}", .{i})) = message;
                },
                .msecs => {
                    const f = Format{ .msecs = {} };
                    const s = try f.get(aallocator);
                    @field(at, cpPrint("{}", .{i})) = s;
                },
                .name => {
                    const f = Format{ .name = src };
                    const s = try f.get(aallocator);
                    @field(at, cpPrint("{}", .{i})) = s;
                },
            }
        }

        return try std.fmt.allocPrint(allocator, self.format, at);
    }
};

pub const RuntimeFormatter = struct {
    types: FormatTypeArray,
    words: SliceArray,
    levelcolor: LevelColor,

    pub const Self = @This();
    pub const Error = error{
        MissingEndCharacter,
        LogBeforeFeed,
        WrongStructureOfLog,
    };

    pub const empty: Self = .{
        .types = .empty,
        .words = .empty,
        .levelcolor = .{},
    };

    pub fn initColor(allocator: Allocator) !Self {
        var s: Self = .empty;
        try s.feed(default_fmt, allocator);
        return s;
    }
    pub fn initNonColor(allocator: Allocator) !Self {
        var s: Self = .empty;
        try s.feed(default_noncolor_fmt, allocator);
        return s;
    }
    pub fn initComplete(comptime fmt: str, allocator: Allocator) !Self {
        var s: Self = .empty;
        try s.feed(fmt, allocator);
        return s;
    }
    pub fn deinit(self: *Self, allocator: Allocator) void {
        self.types.deinit(allocator);
        self.words.deinit(allocator);
    }
    pub fn feed(self: *Self, comptime fmt: str, allocator: Allocator) !void {
        const formatter: ComptimeFormatter = try .init(fmt);
        if (self.types.items.len != 0) {
            self.types.clearRetainingCapacity();
        }
        if (self.words.list.items.len != 0) {
            self.words.list.clearRetainingCapacity();
        }
        for (formatter.types) |ft| {
            try self.types.append(allocator, ft);
        }
        var idx: usize = 0;
        var end: usize = 0;
        while (idx + end < fmt.len) {
            if (fmt[idx + end] == '{') {
                try self.words.append(allocator, fmt[idx..][0..end]);
                if (std.mem.indexOfScalar(u8, fmt[idx + end ..], '}')) |index| {
                    idx += end + index + 1;
                    end = 0;
                } else {
                    return Error.MissingEndCharacter;
                }
            } else {
                end += 1;
            }
        }
        try self.words.append(allocator, fmt[idx..][0..end]);
    }
    pub fn log(
        self: *const Self,
        src: SourceLocation,
        comptime level: Level,
        allocator: Allocator,
        message: []const u8,
    ) !str {
        if (self.types.items.len == 0 or self.words.list.items.len == 0) return Error.LogBeforeFeed;
        if (self.types.items.len + 1 != self.words.list.items.len) return Error.WrongStructureOfLog;
        var u8a = try U8Array.initCapacity(allocator, 8);
        for (0..self.types.items.len) |i| {
            try u8a.print(allocator, "{s}", .{self.words.list.items[i]});
            const format: Format = switch (self.types.items[i]) {
                .asctime => .{ .asctime = {} },
                .filename => .{ .filename = src },
                .font => .{ .font = @field(self.levelcolor, @tagName(level)).font },
                .font_back_color => .{ .font_back_color = @field(self.levelcolor, @tagName(level)).background },
                .font_end => .{ .font_end = {} },
                .font_fore_color => .{ .font_fore_color = @field(self.levelcolor, @tagName(level)).foreground },
                .level => .{ .level = level },
                .levelno => .{ .levelno = level },
                .lineno => .{ .lineno = src },
                .process => .{ .process = {} },
                .message => .{ .message = message },
                .msecs => .{ .msecs = {} },
                .name => .{ .name = src },
            };
            const s = try format.get(allocator);
            defer allocator.free(s);
            try u8a.print(allocator, "{s}", .{s});
        }
        try u8a.print(allocator, "{s}\n", .{self.words.list.getLast()});
        return try u8a.toOwnedSlice(allocator);
    }
};

test ComptimeFormatter {
    const allocator = std.testing.allocator;
    comptime var a: ComptimeFormatter = try .init("{(filename)s}-{(message)s}");
    const s = try a.log(@src(), .@"error", allocator, "123");
    defer allocator.free(s);
    try std.testing.expect(std.mem.eql(u8, s, "formatter.zig-123\n"));
}

test RuntimeFormatter {
    const allocator = std.testing.allocator;
    var rf: RuntimeFormatter = .empty;
    defer rf.deinit(allocator);
    rf.levelcolor.@"error" = .{ .foreground = .red, .font = .italic };
    try rf.feed("{(filename)s} |" ++
        " {(level)s} {(levelno)s} |" ++
        " {(message)s}", allocator);
    const s = try rf.log(@src(), .@"error", allocator, "123");
    defer allocator.free(s);
    try std.testing.expect(std.mem.eql(u8, s, "formatter.zig | error 3 | 123\n"));
}
