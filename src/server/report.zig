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
const Server = std.http.Server;
const Stringify = std.json.Stringify;
const Allocator = std.mem.Allocator;

pub fn handle(io: Io, conn: Stream, state: *State, allocator: Allocator) !void {
    defer conn.close(io);

    var reader_buffer: [1024]u8 = undefined;
    var reader = conn.reader(io, &reader_buffer);

    var writer_buffer: [1024]u8 = undefined;
    var writer = conn.writer(io, &writer_buffer);

    var http_server: Server = .init(&reader.interface, &writer.interface);

    var request = try http_server.receiveHead();
    switch (request.upgradeRequested()) {
        .websocket => |maybe_key| {
            const key = maybe_key orelse return error.MissingWebSocketKey;
            var ws = try request.respondWebSocket(.{ .key = key });

            loop(io, &ws, state, allocator) catch return;
        },
        else => return error.WebSocketUpgradeRequired,
    }
}

fn loop(io: Io, ws: *Server.WebSocket, state: *State, allocator: Allocator) !void {
    try ws.flush();

    while (true) {
        try state.mutex.lock(io);
        const json = try Stringify.valueAlloc(allocator, state.*, .{ .whitespace = .indent_2 });
        defer allocator.free(json);
        state.mutex.unlock(io);

        try ws.writeMessage(json, .text);
        try io.sleep(.fromMilliseconds(1000), .awake);
    }
}
