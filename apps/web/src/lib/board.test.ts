import { test } from "node:test";
import assert from "node:assert/strict";
import { ALL, type View, board, typedDay } from "./board.ts";
import { type Task, parse } from "@todone/sdk/tasks";

const ts = parse(
  "- [ ] b late 📅 2026-10-30\n- [x] a done\n- [ ] c today ⏱ 2h 📅 2026-10-31\n- [ ] d\n  - [ ] step late 📅 2026-10-01\n- [ ] e ⏱ 15m\n",
);
const names = (xs: typeof ts) => xs.map((t) => t.title.split(" ")[0]).join("");

test("filters notes, counting their steps", () => {
  assert.equal(names(board(ts, "open", "mine", "2026-10-31")), "bcde");
  assert.equal(names(board(ts, "done", "mine", "2026-10-31")), "a");
  assert.equal(names(board(ts, "today", "mine", "2026-10-31")), "c");
  assert.equal(names(board(ts, "late", "mine", "2026-10-31")), "bd");
  assert.equal(names(board(ts, "undated", "mine", "2026-10-31")), "de");
});

test("sorts by due date, estimate or name, undated last", () => {
  assert.equal(names(board(ts, "all", "due", "2026-10-31")), "bcade");
  assert.equal(names(board(ts, "all", "est", "2026-10-31")), "ecbad");
  assert.equal(names(board(ts, "all", "name", "2026-10-31")), "abcde");
  assert.equal(board(ts, "all", "mine", "2026-10-31"), ts);
});

test("sorts by priority, none last", () => {
  const xs = parse("- [ ] low 🔽\n- [ ] none\n- [ ] high ⏫\n- [ ] mid 🔼\n");
  assert.equal(board(xs, "all", "pri", "2026-10-31").map((t) => t.title).join(" "), "high mid low none");
});

test("a repeating task waits for its day before showing as open", () => {
  const xs = parse("- [x] Stretch 📅 2026-10-31\n- [ ] Stretch 🔁 every day 📅 2026-11-01\n- [ ] Plan 📅 2026-11-05\n");
  assert.equal(board(xs, "open", "mine", "2026-10-31").map((t) => t.title).join(","), "Plan"); // tomorrow's repeat waits
  assert.equal(board(xs, "open", "mine", "2026-11-01").map((t) => t.title).join(","), "Stretch,Plan");
  assert.equal(board(xs, "all", "mine", "2026-10-31").length, 3);
});

test("Open keeps a weekly repeat a day early and a daily one done today, not a daily one early", async () => {
  const { parse, tick, todayISO, nextDue } = await import("@todone/sdk/tasks");
  const today = todayISO(); // "done today" is the device's day, so the test runs on it
  const tomorrow = nextDue(today, "every day");
  const [daily] = parse(`- [ ] Stretch 🔁 every day 📅 ${today}\n`);
  const [weekly] = parse(`- [ ] Gym 🔁 every week 📅 ${tomorrow}\n`);
  const [later] = parse(`- [ ] Rent 🔁 every month 📅 ${nextDue(nextDue(today, "every week"), "every week")}\n`);
  const after = tick([daily], daily.id, today); // done today + tomorrow's copy
  const shown = board([...after, weekly, later], "open", "mine", today).map((t) => `${t.title}:${t.done}:${t.due}`);
  assert.deepEqual(shown, [`Stretch:true:${today}`, `Gym:false:${tomorrow}`]);
});

test("a pasted list becomes one idea per line, without list marks", async () => {
  const { ideaLines } = await import("./board.ts");
  assert.deepEqual(ideaLines("- Call Rahul\n* Buy milk\n\n1. Book flights\n- [ ] Pack\n2) Gym\n  plain line  "), [
    "Call Rahul",
    "Buy milk",
    "Book flights",
    "Pack",
    "Gym",
    "plain line",
  ]);
});

test("views: status, when and priority, and a note shows if one of its steps fits", () => {
  const ts = [
    { id: "1", title: "a", done: true, sub: [] },
    { id: "2", title: "b", done: false, due: "2026-11-02", at: "09:00", pri: 1, sub: [] },
    { id: "3", title: "c", done: false, due: "2026-11-20", sub: [] },
    { id: "4", title: "d", done: false, sub: [{ id: "5", title: "e", done: false, due: "2026-10-31", sub: [] }] },
  ] as Task[];
  const v = (o: Partial<View>): View => ({ ...ALL, id: "v", ...o });
  assert.equal(names(board(ts, ALL, "mine", "2026-10-31")), "abcd");
  assert.equal(names(board(ts, v({ status: "open", when: "week" }), "mine", "2026-10-31")), "bd");
  // Times of day are gone: an older view's "Has a time" no longer narrows anything.
  assert.equal(names(board(ts, v({ when: "timed" }), "mine", "2026-10-31")), "abcd");
  assert.equal(names(board(ts, v({ high: true }), "mine", "2026-10-31")), "b");
  assert.equal(names(board(ts, v({ status: "done" }), "mine", "2026-10-31")), "a");
  assert.equal(names(board(ts, v({ pri: [1] }), "mine", "2026-10-31")), "b");
  assert.equal(names(board(ts, v({ pri: [0], status: "open" }), "mine", "2026-10-31")), "cd");
  assert.equal(names(board(ts, v({ when: "between", from: "2026-11-01", to: "2026-11-10" }), "mine", "2026-10-31")), "b");
  assert.equal(names(board(ts, v({ when: "between", from: "2026-11-10" }), "mine", "2026-10-31")), "c");
  // Saturday 31 October: tomorrow is 1 Nov, this week runs Mon 26 Oct to Sun 1 Nov, this month is October.
  assert.equal(names(board(ts, v({ when: "tomorrow" }), "mine", "2026-10-31")), "");
  assert.equal(names(board(ts, v({ when: "tomorrow" }), "mine", "2026-11-01")), "b");
  assert.equal(names(board(ts, v({ when: "thisweek" }), "mine", "2026-10-31")), "d");
  assert.equal(names(board(ts, v({ when: "month" }), "mine", "2026-11-05")), "bc");
  assert.equal(names(board(ts, v({ time: "untimed", status: "open" }), "mine", "2026-10-31")), "bcd");
});

test("a day typed at the end of a task sets its date", () => {
  // Thursday 3 December 2026.
  assert.deepEqual(typedDay("Call the plumber tomorrow", "2026-12-03"), { title: "Call the plumber", due: "2026-12-04" });
  assert.deepEqual(typedDay("Finish the report today", "2026-12-03"), { title: "Finish the report", due: "2026-12-03" });
  assert.deepEqual(typedDay("Gym on Mon", "2026-12-03"), { title: "Gym", due: "2026-12-07" });
  assert.deepEqual(typedDay("Pay rent thursday", "2026-12-03"), { title: "Pay rent", due: "2026-12-03" });
  assert.deepEqual(typedDay("Today show recap", "2026-12-03"), { title: "Today show recap" });
  assert.deepEqual(typedDay("Buy a monkey", "2026-12-03"), { title: "Buy a monkey" });
  assert.deepEqual(typedDay("tomorrow", "2026-12-03"), { title: "tomorrow" });
  assert.deepEqual(typedDay("Ship it Dec 31", "2026-12-03"), { title: "Ship it Dec 31" });
});
