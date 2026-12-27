// Both transports deliver each player's packets once, in order. Only the sender
// can edit their seat. Crossing edits must not approve a lineup nobody saw.
class ReadyRoom {
    constructor(seat, factions, count, send) {
        this.seat = seat;
        this.factions = factions;
        this.count = count;
        this.send = send;
        this.ready = [false, false];
        this.lineup = 0;
        this.revision = 0;
        this.pending = false;
        this.started = false;
    }

    get bothReady() {
        return this.ready[0] && this.ready[1];
    }

    edit(seat, data) {
        if (data.op === "pick") {
            const id = data.faction;
            if (!Number.isInteger(id) || id < 0 || id >= this.count || this.factions[seat] === id) return false;
            this.factions[seat] = id;
            this.ready.fill(false);
            this.lineup++;
        } else if (data.op === "ready" && typeof data.ready === "boolean") {
            // A pick resets both votes, even when a player switches back.
            if (data.lineup === this.lineup) this.ready[seat] = data.ready;
        } else return false;
        this.revision++;
        return true;
    }

    choose(faction) {
        if (this.pending || this.started) return;
        const data = {op:"pick", faction};
        if (this.edit(this.seat, data)) this.send(data);
    }

    toggle() {
        if (this.pending || this.started) return;
        const data = {op:"ready", ready:!this.ready[this.seat], lineup:this.lineup};
        this.edit(this.seat, data);
        this.send(data);
    }

    start() {
        if (this.seat !== 0 || this.pending || this.started || !this.bothReady) return;
        this.pending = true;
        this.send({op:"start", revision:this.revision, host:this.factions[0], guest:this.factions[1]});
    }

    receive(data) {
        if (this.started || !data) return;
        if (data.op === "start" && this.seat === 1) {
            // The guest may have cancelled while the host was tapping Start.
            this.started = this.bothReady && data.revision === this.revision &&
                data.host === this.factions[0] && data.guest === this.factions[1];
            this.send({op:"confirm", revision:this.revision, accepted:this.started});
        } else if (data.op === "confirm" && this.seat === 0 && this.pending) {
            this.pending = false;
            this.started = data.accepted === true && this.bothReady && data.revision === this.revision;
        } else {
            this.edit(1 - this.seat, data);
        }
    }
}
