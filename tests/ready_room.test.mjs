import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {test} from "node:test";
import {runInNewContext} from "node:vm";

const source = readFileSync(new URL("../tools/web/ready_room.js", import.meta.url), "utf8");
const ReadyRoom = runInNewContext(source + "\nReadyRoom");

// Delay delivery independently in each direction, keeping each sender's FIFO order.
function pair() {
    const toHost = [], toGuest = [];
    const host = new ReadyRoom(0, [0, 1], 16, data => toGuest.push(data));
    const guest = new ReadyRoom(1, [0, 1], 16, data => toHost.push(data));
    function flush() {
        for (const data of toGuest.splice(0)) guest.receive(data);
        for (const data of toHost.splice(0)) host.receive(data);
    }
    function check(factions, ready) {
        flush();
        for (const room of [host, guest]) {
            assert.deepEqual(room.factions, factions);
            assert.deepEqual([...room.ready], ready);
            assert.equal(room.started, false);
        }
        assert.equal(host.revision, guest.revision);
        assert.equal(host.pending, false);
    }
    return {host, guest, flush, check, toGuest, toHost};
}

test("a delayed vote cannot approve a changed lineup, even after switching back", () => {
    const {host, guest, check} = pair();
    guest.toggle();
    host.choose(15);
    host.choose(0);
    check([0, 1], [false, false]);

    host.toggle();
    guest.choose(2);
    guest.toggle();
    check([0, 2], [false, true]);
});

test("simultaneous choices converge and invalidate votes cast before seeing the peer's pick", () => {
    const {host, guest, check} = pair();
    host.choose(3);
    guest.choose(4);
    host.toggle();
    guest.toggle();
    check([3, 4], [false, false]);
    host.toggle();
    guest.toggle();
    check([3, 4], [true, true]);
});

for (const again of [false, true]) {
    test("cancelling while Start is in flight blocks the old request" + (again ? " even after re-readying" : ""), () => {
        const {host, guest, flush, check} = pair();
        host.toggle();
        guest.toggle();
        flush();
        host.start();
        assert.ok(host.pending);
        guest.toggle();
        if (again) guest.toggle();
        check([0, 1], [true, again]);

        if (!again) guest.toggle();
        flush();
        host.start();
        assert.equal(host.started, false);
        flush();
        assert.ok(host.started && guest.started);
    });
}

test("only the host can initiate and only a matching confirmation can finish", () => {
    const {host, guest, flush, toGuest, toHost} = pair();
    host.toggle();
    flush();
    host.start();
    assert.equal(toGuest.length, 0);
    guest.toggle();
    flush();
    guest.start();
    assert.equal(toHost.length, 0);
    const confirm = {op:"confirm", revision:host.revision, accepted:true};
    host.receive(confirm);
    guest.receive(confirm);
    assert.ok(!host.started && !guest.started);

    host.start();
    const request = toGuest.shift();
    host.receive(request);
    assert.equal(toGuest.length, 0, "the host cannot accept a guest's start request");
    guest.receive({...request, guest:15});
    assert.equal(toHost.shift().accepted, false);
    host.receive({...confirm, revision:host.revision - 1});
    assert.ok(!host.started && !guest.started);
});
