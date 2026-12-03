import { type Effort, type Task, doneToday, lateBy, upcoming, waiting } from "@todone/sdk/tasks";

// Filtering and sorting the board. A note counts for a filter if it or one of its steps does.
export type Show = "all" | "open" | "done" | "today" | "late" | "undated";
export type Sort = "mine" | "due" | "est" | "pri" | "name";
export const SHOWS: [Show, string][] = [
  ["all", "All"],
  ["open", "Open"],
  ["done", "Done"],
  ["today", "Today"],
  ["late", "Late"],
  ["undated", "No date"],
];
export const SORTS: [Sort, string][] = [
  ["mine", "My order"],
  ["due", "Due date"],
  ["est", "How long"],
  ["pri", "Priority"],
  ["name", "A–Z"],
];
// A view: a named filter someone saved ("Due this week", "Urgent"), shown as a tab above the board. Every rule but
// status is optional: a view with none shows everything.
export type When =
  | "any"
  | "today"
  | "tomorrow"
  | "thisweek" // Monday to Sunday, this week
  | "week" // the next 7 days
  | "month" // this calendar month
  | "late"
  | "undated"
  | "dated"
  | "between"
  | "timed"; // "timed": older views
export type View = {
  id: string;
  name: string;
  status: "all" | "open" | "done";
  when: When;
  from?: string; // "between": YYYY-MM-DD, either end may be open
  to?: string;
  pri?: number[]; // any of these priorities; 0 = none set
  effort?: (Effort | "none")[];
  time?: "timed" | "untimed"; // older views only: times of day are gone, so this is ignored
  est?: number; // takes at most this many minutes
  high?: boolean; // older views: same as pri [1]
};
export const ALL: View = { id: "all", name: "All", status: "all", when: "any" };
export const WHENS: [When, string][] = [
  ["today", "Today"],
  ["tomorrow", "Tomorrow"],
  ["thisweek", "This week"],
  ["week", "Next 7 days"],
  ["month", "This month"],
  ["late", "Late"],
  ["dated", "Has a date"],
  ["undated", "No date"],
  ["between", "Between dates"],
];
const addDays = (iso: string, n: number) => {
  const d = new Date(`${iso}T12:00:00`);
  d.setDate(d.getDate() + n);
  return d.toLocaleDateString("en-CA");
};
// Does one task (or step) fit the view?
export function fits(v: View, t: Task, today: string, nowMin = 0) {
  if (v.status === "open" && t.done) return false;
  if (v.status === "done" && !t.done) return false;
  const pri = v.pri?.length ? v.pri : v.high ? [1] : null;
  if (pri && !pri.includes(t.pri ?? 0)) return false;
  if (v.effort?.length && !v.effort.includes(t.effort ?? "none")) return false;
  if (v.est && !(t.est && t.est <= v.est)) return false;
  switch (v.when) {
    case "today":
      return t.due === today;
    case "late":
      return lateBy(t, today, nowMin) !== null;
    case "tomorrow":
      return t.due === addDays(today, 1);
    case "thisweek": {
      const monday = addDays(today, -((new Date(`${today}T12:00:00`).getDay() + 6) % 7));
      return !!t.due && t.due >= monday && t.due <= addDays(monday, 6);
    }
    case "week":
      return !!t.due && t.due >= today && t.due <= addDays(today, 7);
    case "month":
      return !!t.due && t.due.slice(0, 7) === today.slice(0, 7);
    case "dated":
      return !!t.due;
    case "between":
      return !!t.due && (!v.from || t.due >= v.from) && (!v.to || t.due <= v.to);
    case "timed": // older views: times of day are gone
      return true;
    case "undated":
      return !t.due;
    default:
      return true;
  }
}

export function board(tasks: Task[], show: Show | View, sort: Sort, today: string, nowMin = 0): Task[] {
  if (typeof show !== "string") {
    // A view: a note shows if it fits, or one of its steps does.
    const v = show;
    const shown = v.id === "all" ? tasks : tasks.filter((t) => fits(v, t, today, nowMin) || t.sub.some((x) => fits(v, x, today, nowMin)));
    return board(shown, "all", sort, today, nowMin);
  }
  const is: Record<Show, (t: Task) => boolean> = {
    all: () => true,
    // Open also keeps a repeat that's close (faded, "up next") and one finished today ("done for today").
    open: (t) => (!t.done && (!waiting(t, today) || upcoming(t, today))) || doneToday(t, today),
    done: (t) => t.done,
    today: (t) => !t.done && t.due === today,
    late: (t) => lateBy(t, today, nowMin) !== null,
    undated: (t) => !t.done && !t.due,
  };
  const shown = show === "all" ? tasks : tasks.filter((t) => is[show](t) || (show !== "undated" && t.sub.some(is[show])));
  const last = "\uffff"; // undated and unestimated tasks sort last
  const by: Record<Sort, ((a: Task, b: Task) => number) | null> = {
    mine: null,
    due: (a, b) => (a.due ?? last).localeCompare(b.due ?? last) || (a.at ?? "").localeCompare(b.at ?? ""),
    est: (a, b) => (a.est ?? Infinity) - (b.est ?? Infinity),
    pri: (a, b) => (a.pri ?? 4) - (b.pri ?? 4),
    name: (a, b) => a.title.localeCompare(b.title),
  };
  return by[sort] ? [...shown].sort(by[sort]!) : shown;
}

// Pasted lines as ideas: one per line, without list marks ("- ", "* ", "1. ", "- [ ] ").
export const ideaLines = (text: string) =>
  text
    .split(/\r?\n/)
    .map((l) => l.replace(/^\s*(?:[-*•]\s+(?:\[[ xX]\]\s+)?|\d+[.)]\s+)/, "").trim().slice(0, 500))
    .filter(Boolean);

// A day said at the end of a typed task ("Call the plumber tomorrow", "gym on fri"): the title without it, and that
// date. Only at the very end, so a title like "Today show recap" stays as typed. A weekday is its next one (today's
// own name is today).
const WEEK = /^(sun|mon|tue|wed|thu|fri|sat)/;
export function typedDay(text: string, today: string): { title: string; due?: string } {
  const m = text.match(
    /^(.*?\S)\s+(?:on\s+)?(today|tonight|tomorrow|tmrw|sun(?:day)?|mon(?:day)?|tues?(?:day)?|wed(?:nesday)?|thu(?:rs?)?(?:day)?|fri(?:day)?|sat(?:urday)?)[.!]?$/i,
  );
  if (!m) return { title: text };
  const w = m[2].toLowerCase();
  const at = (n: number) => {
    const d = new Date(`${today}T12:00:00`);
    d.setDate(d.getDate() + n);
    return d.toLocaleDateString("en-CA");
  };
  if (w === "today" || w === "tonight") return { title: m[1], due: today };
  if (w === "tomorrow" || w === "tmrw") return { title: m[1], due: at(1) };
  const want = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"].indexOf(w.match(WEEK)![1]);
  return { title: m[1], due: at((want - new Date(`${today}T12:00:00`).getDay() + 7) % 7) };
}
