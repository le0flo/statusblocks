// Copyright (C) 2026 leoflo
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.

const std = @import("std");
const mem = std.mem;

const Allocator = mem.Allocator;

const Io = std.Io;
const Dir = Io.Dir;
const File = Io.File;
const Iterator = Dir.Iterator;
const Writer = Io.Writer;
const Walker = Dir.Walker;

var buffer: [256]u8 = undefined;
var writer: Writer = .fixed(&buffer);

pub var enabled: bool = false;

pub fn value(io: Io) !u8 {
    const dir: Dir = try .openDirAbsolute(io, "/sys/class/power_supply", .{ .iterate = true });
    defer dir.close(io);

    var bf: [256]u8 = undefined;
    var it: Iterator = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind == .sym_link and mem.startsWith(u8, entry.name, "BAT")) {
            const path: []u8 = try mem.print(&bf, "{s}/capacity", .{entry.name});

            const file: File = try dir.openFile(io, path, .{});
            defer file.close(io);

            var file_reader: File.Reader = file.readerStreaming(io, &buffer);
            const reader = &file_reader.interface;

            var capacity: u8 = 0;
            while (reader.takeByte()) |digit| {
                if (digit >= '0' and digit <= '9') {
                    capacity = (capacity * 10) + (digit - '0');
                }
            } else |_| {}

            return capacity;
        }
    }

    return error.FileNotFound;
}

pub fn print(io: Io) ![]u8 {
    _ = writer.consumeAll();

    if (value(io)) |capacity| {
        try writer.print("bat: {d:3} %", .{capacity});
    } else |_| {
        try writer.print("no battery", .{});
    }

    return writer.buffered();
}
