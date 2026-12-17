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

const Io = std.Io;
const Init = std.process.Init;
const File = Io.File;
const IpAddress = Io.net.IpAddress;

const ProgramError = error{PeriodParseError};

const Packet = struct {
    cpu_en: bool = false,
    cpu: f64 = 0,
    mem_en: bool = false,
    mem_t: u32 = 0,
    mem_u: u32 = 0,
    bat_en: bool = false,
    bat: u8 = 0,
};

pub fn main(init: Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();

    var stdout_buffer: [512]u8 = undefined;
    var stdout_file_writer: File.Writer = .init(.stdout(), io, &stdout_buffer);
    const stdout_writer = &stdout_file_writer.interface;

    var period: u32 = 100;
    var online: bool = false;
    var host: []u8 = undefined;
    var host_assigned: bool = false;
    var port: u16 = 6769;

    const args = try init.minimal.args.toSlice(arena);
    for (args, 0..) |arg, i| {
        if (i > 0 and arg[0] == '-' and arg.len >= 2) {
            if (arg[1] == 'T' and arg.len > 2) {
                period = 0;
                for (arg[2..]) |c| {
                    if (c < '0' or c > '9') return ProgramError.PeriodParseError;
                    period = (period * 10) + (c - '0');
                }
            } else if (arg[1] == 'H' and arg.len > 8) {
                host = try arena.dupe(u8, arg[2..]);
                host_assigned = true;
            } else if (arg[1] == 'P' and arg.len > 2) {
                port = 0;
                for (arg[2..]) |c| {
                    if (c < '0' or c > '9') return ProgramError.PeriodParseError;
                    port = (port * 10) + (c - '0');
                }
            } else {
                for (arg[1..]) |c| {
                    switch (c) {
                        'c' => cpu.enabled = true,
                        'm' => mem.enabled = true,
                        'b' => bat.enabled = true,
                        't' => dt.enabled = true,
                        'o' => online = true,
                        else => {},
                    }
                }
            }
        }
    }

    if (!host_assigned) {
        host = try arena.print("127.0.0.1", .{});
    }

    if (online) {
        const address = try IpAddress.parseIp4((&host).*, port);
        var reconnect = true;

        var packet: Packet = .{
            .cpu_en = cpu.enabled,
            .mem_en = mem.enabled,
            .bat_en = bat.enabled,
        };

        var hostname_buffer: [64]u8 = undefined;
        const hostname = try std.posix.gethostname(&hostname_buffer);

        blk: while (true) {
            const stream = address.connect(io, .{
                .mode = .stream,
                .protocol = .tcp,
            }) catch {
                try stdout_writer.print("Couldn't connect to {s}:{d}, retrying ...\n", .{ host, port });
                try io.sleep(.fromMilliseconds(1000), .awake);
                continue :blk;
            };
            reconnect = false;
            defer stream.close(io);

            var stream_write_buffer: [1024]u8 = undefined;
            var stream_writer = stream.writer(io, &stream_write_buffer);

            try stdout_writer.print("Monitor connected to {s}:{d}\n", .{ host, port });

            stream_writer.interface.writeAll(std.mem.asBytes(&hostname.len)) catch {
                reconnect = true;
                try stdout_writer.print("Connection lost, reconnecting ...\n", .{});
                try io.sleep(.fromMilliseconds(1000), .awake);
                continue :blk;
            };
            stream_writer.interface.writeAll(hostname) catch {
                reconnect = true;
                try stdout_writer.print("Connection lost, reconnecting ...\n", .{});
                try io.sleep(.fromMilliseconds(1000), .awake);
                continue :blk;
            };

            while (online) {
                if (cpu.enabled) packet.cpu = cpu.value() catch 0;
                if (mem.enabled) {
                    if (mem.values()) |usage| {
                        packet.mem_t = usage[1];
                        packet.mem_u = usage[0];
                    } else |_| {
                        packet.mem_t = 0;
                        packet.mem_u = 0;
                    }
                }
                if (bat.enabled) {
                    packet.bat = bat.value(io) catch 0;
                }

                stream_writer.interface.writeAll(std.mem.asBytes(&packet)) catch {
                    reconnect = true;
                    try stdout_writer.print("Connection lost, reconnecting ...\n", .{});
                    try io.sleep(.fromMilliseconds(1000), .awake);
                    continue :blk;
                };
                stream_writer.interface.flush() catch {
                    reconnect = true;
                    try stdout_writer.print("Connection lost, reconnecting ...\n", .{});
                    try io.sleep(.fromMilliseconds(1000), .awake);
                    continue :blk;
                };

                try io.sleep(.fromMilliseconds(period), .awake);
            }
        }
    } else {
        while (true) {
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
}
