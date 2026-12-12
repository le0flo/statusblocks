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

const fetcher = @import("fetcher.zig");
const report = @import("report.zig");

const Io = std.Io;
const Init = std.process.Init;
const File = Io.File;
const IpAddress = Io.net.IpAddress;
const Thread = std.Thread;
const Mutex = Io.Mutex;
const StringHashMap = std.hash_map.StringHashMap;
const Allocator = std.mem.Allocator;
const Server = Io.net.Server;

const ProgramError = error{PeriodParseError};

const RECORD_SIZE = 30;

pub const Record = struct {
    count: u8 = 0,
    values: [RECORD_SIZE]fetcher.Packet = undefined,

    pub fn jsonStringify(self: @This(), jw: anytype) !void {
        try jw.beginObject();

        try jw.objectField("count");
        try jw.write(self.count);

        try jw.objectField("values");
        try jw.beginArray();
        for (self.values[0..self.count]) |value| {
            try jw.write(value);
        }
        try jw.endArray();

        try jw.endObject();
    }
};

pub const State = struct {
    mutex: Mutex = .init,
    map: StringHashMap(Record),

    pub fn init(allocator: Allocator) State {
        return .{
            .map = StringHashMap(Record).init(allocator),
        };
    }

    pub fn deinit(self: *State) void {
        self.map.deinit();
    }

    pub fn append(self: *State, io: Io, key: []const u8, packet: fetcher.Packet) !void {
        try self.mutex.lock(io);
        defer self.mutex.unlock(io);

        var new_entry: Record = .{};

        if (self.map.get(key)) |entry| {
            if (entry.count < RECORD_SIZE) {
                std.mem.copyForwards(fetcher.Packet, &new_entry.values, entry.values[0..]);
                new_entry.values[entry.count] = packet;
                new_entry.count = entry.count + 1;
            } else {
                std.mem.copyForwards(fetcher.Packet, &new_entry.values, entry.values[1..]);
                new_entry.values[RECORD_SIZE - 1] = packet;
                new_entry.count = RECORD_SIZE;
            }
        } else {
            new_entry.values[0] = packet;
            new_entry.count = 1;
        }

        try self.map.put(key, new_entry);
    }

    pub fn jsonStringify(self: @This(), jw: anytype) !void {
        try jw.beginObject();

        var iter = self.map.iterator();
        while (iter.next()) |entry| {
            try jw.objectField(entry.key_ptr.*);
            try jw.write(entry.value_ptr.*);
        }

        try jw.endObject();
    }
};

pub fn main(init: Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();

    var stdout_buffer: [512]u8 = undefined;
    var stdout_file_writer: File.Writer = .init(.stdout(), io, &stdout_buffer);
    const stdout_writer = &stdout_file_writer.interface;

    var host: []u8 = undefined;
    var host_assigned: bool = false;
    var portFetcher: u16 = 6769;
    var portReport: u16 = 6967;

    const args = try init.minimal.args.toSlice(arena);
    for (args, 0..) |arg, i| {
        if (i > 0 and arg[0] == '-' and arg.len >= 2) {
            if (arg[1] == 'H' and arg.len > 8) {
                host = try arena.dupe(u8, arg[2..]);
                host_assigned = true;
            } else if (arg[1] == 'P' and arg.len > 2) {
                portFetcher = 0;
                for (arg[2..]) |c| {
                    if (c < '0' or c > '9') return ProgramError.PeriodParseError;
                    portFetcher = (portFetcher * 10) + (c - '0');
                }
            } else if (arg[1] == 'p' and arg.len > 2) {
                portReport = 0;
                for (arg[2..]) |c| {
                    if (c < '0' or c > '9') return ProgramError.PeriodParseError;
                    portReport = (portReport * 10) + (c - '0');
                }
            }
        }
    }

    if (!host_assigned) {
        host = try arena.print("127.0.0.1", .{});
    }

    const addressFetcher = try IpAddress.parseIp4((&host).*, portFetcher);
    var serverFetcher = try addressFetcher.listen(io, .{
        .mode = .stream,
        .protocol = .tcp,
        .reuse_address = true,
    });
    defer serverFetcher.deinit(io);

    try stdout_writer.print("Fetcher listening on {s}:{d}\n", .{ host, portFetcher });

    const addressReport = try IpAddress.parseIp4((&host).*, portReport);
    var serverReport = try addressReport.listen(io, .{
        .mode = .stream,
        .protocol = .tcp,
        .reuse_address = true,
    });
    defer serverReport.deinit(io);

    try stdout_writer.print("Report listening on {s}:{d}\n", .{ host, portReport });

    var state: State = .init(arena);
    defer state.deinit();

    const threadFetcher = try Thread.spawn(
        .{},
        loopFetcher,
        .{ io, &serverFetcher, &state },
    );

    const threadReport = try Thread.spawn(
        .{},
        loopReport,
        .{ io, &serverReport, &state, arena },
    );

    threadFetcher.join();
    threadReport.join();

    try stdout_writer.print("Shutting down\n", .{});
}

fn loopFetcher(io: Io, server: *Server, state: *State) !void {
    while (true) {
        const stream = try server.accept(io);
        const thread = Thread.spawn(
            .{},
            fetcher.handle,
            .{ io, stream, state },
        ) catch {
            stream.close(io);
            continue;
        };

        thread.detach();
    }
}

fn loopReport(io: Io, server: *Server, state: *State, allocator: Allocator) !void {
    while (true) {
        const stream = try server.accept(io);
        const thread = Thread.spawn(
            .{},
            report.handle,
            .{ io, stream, state, allocator },
        ) catch {
            stream.close(io);
            continue;
        };

        thread.detach();
    }
}
