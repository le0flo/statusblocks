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

const State = @import("main.zig").State;

const Io = std.Io;
const Stream = Io.net.Stream;
const Writer = Io.Writer;

pub const Packet = struct {
    cpu_en: bool = false,
    cpu: f64 = 0,
    mem_en: bool = false,
    mem_t: u32 = 0,
    mem_u: u32 = 0,
    bat_en: bool = false,
    bat: u8 = 0,

    pub fn jsonStringify(self: @This(), jw: anytype) !void {
        try jw.beginObject();

        try jw.objectField("cpu_en");
        try jw.write(self.cpu_en);

        try jw.objectField("cpu");
        try jw.write(self.cpu);

        try jw.objectField("mem_en");
        try jw.write(self.mem_en);

        try jw.objectField("mem_t");
        try jw.write(self.mem_t);

        try jw.objectField("mem_u");
        try jw.write(self.mem_u);

        try jw.objectField("bat_en");
        try jw.write(self.bat_en);

        try jw.objectField("bat");
        try jw.write(self.bat);

        try jw.endObject();
    }
};

pub fn handle(io: Io, conn: Stream, state: *State) void {
    defer conn.close(io);

    var buffer: [1024]u8 = undefined;
    var reader = conn.reader(io, &buffer);

    var size: usize = 0;
    var size_buffer: [@sizeOf(usize)]u8 = undefined;

    reader.interface.readSliceAll(&size_buffer) catch return;
    size = std.mem.bytesToValue(usize, &size_buffer);

    var hostname_buffer: [256]u8 = undefined;
    for (0..size) |i| {
        hostname_buffer[i] = reader.interface.takeByte() catch return;
    }
    const hostname = hostname_buffer[0..size];

    var packet: Packet = .{};
    var packet_buffer: [@sizeOf(Packet)]u8 = undefined;

    while (true) {
        reader.interface.readSliceAll(&packet_buffer) catch break;
        packet = std.mem.bytesToValue(Packet, &packet_buffer);

        state.append(io, hostname, packet) catch break;
    }
}
