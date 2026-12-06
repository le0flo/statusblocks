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

const cpu = @import("cpu.zig");
const mem = @import("mem.zig");
const bat = @import("bat.zig");
const dt = @import("dt.zig");

const Init = std.process.Init;

const File = std.Io.File;

const ProgramError = error{PeriodParseError};

var running: bool = true;

pub fn main(init: Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();

    var stdout_buffer: [512]u8 = undefined;
    var stdout_file_writer: File.Writer = .init(.stdout(), io, &stdout_buffer);
    const stdout_writer = &stdout_file_writer.interface;

    var period: u32 = 100;
    const args = try init.minimal.args.toSlice(arena);
    for (args, 0..) |arg, i| {
        if (i > 0 and arg[0] == '-' and arg.len >= 2) {
            if (arg[1] == 'T' and arg.len > 2) {
                period = 0;
                for (arg[2..]) |c| {
                    if (c < '0' or c > '9') return ProgramError.PeriodParseError;
                    period = (period * 10) + (c - '0');
                }
            } else {
                for (arg[1..]) |c| {
                    switch (c) {
                        'c' => cpu.enabled = true,
                        'm' => mem.enabled = true,
                        'b' => bat.enabled = true,
                        't' => dt.enabled = true,
                        else => {},
                    }
                }
            }
        }
    }

    while (running) {
        try stdout_writer.print("|", .{});

        if (cpu.enabled) try stdout_writer.print(" {s} |", .{cpu.print() catch "cpu: err"});
        if (mem.enabled) try stdout_writer.print(" {s} |", .{mem.print() catch "mem: err"});
        if (bat.enabled) try stdout_writer.print(" {s} |", .{bat.print(io) catch "bat: err"});
        if (dt.enabled) try stdout_writer.print(" {s} |", .{dt.print(io) catch "dt: err"});

        try stdout_writer.print("\n", .{});
        try stdout_writer.flush();

        try io.sleep(.fromMilliseconds(period), .awake);
    }
}
