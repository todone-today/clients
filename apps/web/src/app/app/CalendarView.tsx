"use client";

import { useEffect, useState, useRef, useSyncExternalStore } from "react";
import { CalendarArrowUp, CalendarX, Check, ChevronDown, ChevronLeft, ChevronRight, Plus, Share2, SquareArrowOutUpRight, Trash2 } from "lucide-react";
import { Select } from "@/components/Select";
import {
  addDays,
  addMonths,
  label,
  monthCells,
  weekStart,
} from "@todone/sdk/calendar";
import { draggable, useDrop } from "@/lib/drag";
import { mapTask, toBin, unbin } from "@/lib/store";
import { binSound } from "@/lib/sound";
import { authClient } from "@/lib/auth-client";
import {
  type List,
  type Task,
  fmtMinutes,
  tick,
  todayISO,
  uid,
  waiting,
} from "@todone/sdk/tasks";
import { Diamond, needsPlan, usePlan } from "./PlanPrompt";
import { listColor } from "./listIcon";
import { useFolded } from "./folded";
import { TaskPanel } from "./TaskPanel";
import { Tip } from "./Tip";
import s from "./app.module.css";
import { SITE } from "@/lib/urls";

// Phone-sized screens (as the app's CSS: 760px and below).
const narrowQuery = () => matchMedia("(max-width: 760px)");
const narrow = () => typeof matchMedia !== "undefined" && narrowQuery().matches;
const onNarrow = (f: () => void) => {
  const m = narrowQuery();
  m.addEventListener("change", f);
  return () => m.removeEventListener("change", f);
};

type View = "day" | "week" | "month" | "year";
type Item = { list: List; task: Task };
type Drop = (arg: string) => object;
const VIEWS: View[] = ["day", "week", "month", "year"];
const DONE_TOO = "todone:cal-done"; // "1": the calendar shows finished tasks too

// Every dated task on a Google-Calendar-style grid. With `update` it is also the planner:
// tick tasks off, and drag them between days, onto times, or back to the "To plan" tray.
export function CalendarView({
  lists,
  update,
  onOpen,
  share,
  start,
  locked = false,
}: {
  lists: List[];
  update?: (id: string, f: (l: List) => List | null) => void;
  onOpen?: (listId: string) => void;
  // Returns the workspace's secret calendar token (or an error message) for a share link.
  share?: (
    view: View,
    at: string,
  ) => Promise<{ token: string } | { error: string }>;
  // Where a shared link opens: its view and date.
  start?: { view?: string; at?: string };
  // A shared view: only that period, no way to move to another one.
  locked?: boolean;
}) {
  const { gated } = usePlan();
  const today = todayISO();
  const [view, setView] = useState<View>(() =>
    VIEWS.includes(start?.view as View)
      ? (start!.view as View)
      : narrow()
        ? "week" // a week strip reads best on a phone
        : "month",
  );
  const [at, setAt] = useState(() =>
    /^\d{4}-\d{2}-\d{2}$/.test(start?.at ?? "") ? start!.at! : today,
  );
  const [shared, setShared] = useState("");
  // Phones get a phone calendar (week strip or month, tap a day, its tasks below); dragging stays for computers.
  const phone = useSyncExternalStore(onNarrow, narrow, () => false) && !locked;

  // Which lists the calendar shows: all of them, or one.
  const [only, setOnly] = useState("all");
  const shown = only === "all" ? lists : lists.filter((l) => l.id === only);
  const all: Item[] = shown.flatMap((list) =>
    list.tasks.flatMap((t) => [t, ...t.sub]).map((task) => ({ list, task })),
  );
  // Finished tasks take room on the days: hidden unless asked for ("All"), remembered on this device. A shared
  // calendar shows everything (it has no switch).
  const [doneToo, setDoneToo] = useState(false);
  useEffect(() => {
    let v = false;
    try {
      v = localStorage.getItem(DONE_TOO) === "1";
    } catch {}
    if (v) Promise.resolve().then(() => setDoneToo(true));
  }, []);
  const showDone = locked || doneToo;
  const byDay = new Map<string, Item[]>();
  for (const it of all)
    if (it.task.due && (showDone || !it.task.done))
      byDay.set(it.task.due, [...(byDay.get(it.task.due) ?? []), it]);
  for (const items of byDay.values())
    items.sort((a, b) => (a.task.at ?? "").localeCompare(b.task.at ?? ""));

  const move = (it: Item, patch: Partial<Task>) =>
    update?.(it.list.id, (l) => ({
      ...l,
      tasks: mapTask(l.tasks, it.task.id, (t) => ({ ...t, ...patch })),
    }));
  // The bin, as on a list: a task dropped on it goes (steps with it) to the workspace's Bin for 7 days, with undo.
  const [binned, setBinned] = useState<{ before: { listId: string; tasks: Task[] }[]; ids: string[]; text: string } | null>(
    null,
  );
  useEffect(() => {
    if (!binned) return;
    const t = setTimeout(() => setBinned(null), 10_000);
    return () => clearTimeout(t);
  }, [binned]);
  const binIt = (its: Item[]) => {
    const lists = [...new Set(its.map((it) => it.list))];
    for (const list of lists) {
      const mine = its.filter((it) => it.list === list).map((it) => it.task);
      // A step whose parent goes too travels inside it.
      const top = mine.filter((t) => !mine.some((p) => p.sub.includes(t)));
      update?.(list.id, (l) => ({ ...l, tasks: top.reduce((ts, t) => mapTask(ts, t.id, () => null), l.tasks) }));
      toBin(top, list);
    }
    binSound();
    setPicked(new Set());
    setBinned({
      before: lists.map((l) => ({ listId: l.id, tasks: l.tasks })),
      ids: its.map((it) => it.task.id),
      text: its.length > 1 ? `Deleted ${its.length} tasks.` : `Deleted “${its[0].task.title}”.`,
    });
  };
  // Picked tasks (Cmd/Ctrl-click, or drag a box across empty space) move and go to the bin together.
  const [picked, setPicked] = useState<Set<string>>(new Set());
  const [box, setBox] = useState<{ left: number; top: number; right: number; bottom: number } | null>(null);
  const keyOf = (it: Item) => `${it.list.id}:${it.task.id}`;
  const pick = (it: Item) =>
    setPicked((p) => {
      const n = new Set(p);
      if (!n.delete(keyOf(it))) n.add(keyOf(it));
      return n;
    });
  // What a drag carries: the picked tasks when the dragged one is among them, otherwise just it.
  const withPicked = (it: Item) => (picked.has(keyOf(it)) ? all.filter((x) => picked.has(keyOf(x))) : [it]);
  useEffect(() => {
    const key = (e: KeyboardEvent) => {
      if ((e.target as HTMLElement).closest("input, textarea, [contenteditable]")) return;
      if (e.key === "Escape") setPicked(new Set());
    };
    addEventListener("keydown", key);
    return () => removeEventListener("keydown", key);
  }, []);
  // Grabbing a picked task carries all the picked ones (the lifted card shows how many).
  const drag = (it: Item) => {
    if (!update) return undefined;
    const its = picked.has(`${it.list.id}:${it.task.id}`) ? all.filter((x) => picked.has(`${x.list.id}:${x.task.id}`)) : [it];
    return draggable(
      { kind: "task", listId: it.list.id, id: it.task.id, ids: its.map((x) => x.task.id) },
      its.length > 1 ? `${its.length} tasks` : it.task.title,
    );
  };
  // Drop spots: "day:<date>" gives it that day, "tray-date" takes its date off. Read-only calendars (the shared page)
  // take no drops. Tasks have days, not times of day.
  const dropAt = useDrop("cal", {
    accept: (p) => !!update && p.kind === "task",
    drop: (p, arg) => {
      const it =
        p.kind === "task" &&
        all.find((x) => x.list.id === p.listId && x.task.id === p.id);
      if (!it) return;
      const its = withPicked(it);
      const [spot, d] = arg.split(":");
      const patch = arg === "tray-date" ? { due: undefined } : spot === "day" ? { due: d } : null;
      if (arg === "bin") binIt(its);
      // One save per list: two saves to the same list in a row would each start from the old tasks.
      else if (patch)
        for (const list of new Set(its.map((x) => x.list)))
          update?.(list.id, (l) => ({
            ...l,
            tasks: its.filter((x) => x.list === list).reduce((ts, x) => mapTask(ts, x.task.id, (t) => ({ ...t, ...patch })), l.tasks),
          }));
    },
  });
  const drop: Drop = (arg) => (update ? dropAt(arg) : {});

  const step = {
    day: (n: number) => addDays(at, n),
    week: (n: number) => addDays(at, 7 * n),
    month: (n: number) => addMonths(at, n),
    year: (n: number) => addMonths(at, 12 * n),
  }[view];
  const week = Array.from({ length: 7 }, (_, i) => addDays(weekStart(at), i));
  const title = {
    day: () =>
      label(at, {
        weekday: "long",
        month: "long",
        day: "numeric",
        year: "numeric",
      }),
    week: () =>
      `${label(week[0], { month: "short", day: "numeric" })} – ${label(week[6], { month: "short", day: "numeric", year: "numeric" })}`,
    month: () => label(at, { month: "long", year: "numeric" }),
    year: () => at.slice(0, 4),
  }[view]();
  // The page's heading, short enough to sit large (the year only when it isn't this one), and a line on how the
  // period looks: planned, done, late, and what's still waiting in the tray.
  const year = (d: string) => (d.slice(0, 4) === today.slice(0, 4) ? {} : { year: "numeric" as const });
  const big = {
    day: () => label(at, { weekday: "short", month: "short", day: "numeric", ...year(at) }),
    week: () =>
      week[0].slice(0, 7) === week[6].slice(0, 7)
        ? `${label(week[0], { month: "short", day: "numeric" })} – ${+week[6].slice(8)}${week[6].slice(0, 4) === today.slice(0, 4) ? "" : `, ${week[6].slice(0, 4)}`}`
        : `${label(week[0], { month: "short", day: "numeric" })} – ${label(week[6], { month: "short", day: "numeric", ...year(week[6]) })}`,
    month: () => label(at, { month: "long", ...year(at) }),
    year: () => at.slice(0, 4),
  }[view]();
  const inView = {
    day: (d: string) => d === at,
    week: (d: string) => week.includes(d),
    month: (d: string) => d.slice(0, 7) === at.slice(0, 7),
    year: (d: string) => d.slice(0, 4) === at.slice(0, 4),
  }[view];
  const dated = all.filter((it) => it.task.due && inView(it.task.due));
  const open = dated.filter((it) => !it.task.done);
  const late = open.filter((it) => it.task.due! < today).length;
  const now = inView(today) ? ` ${view === "day" ? "today" : `this ${view}`}` : "";
  const toPlan = all.filter((it) => !it.task.done && !it.task.due);
  const summary = [
    `${open.length} planned${now}`,
    dated.length - open.length ? `${dated.length - open.length} done` : "",
    late ? `${late} late` : "",
    update && toPlan.length ? `${toPlan.length} to plan` : "",
  ]
    .filter(Boolean)
    .join(" · ");
  const openDay = (d: string) => {
    setAt(d);
    setView("day");
  };
  const me = authClient.useSession().data?.user.id;
  // Clicking a task opens it right here, the way a list does; a read-only calendar opens its list instead.
  const [opened, setOpened] = useState<{ listId: string; id: string } | null>(null);
  const openTask = (it: Item, e?: React.MouseEvent) =>
    update && (e?.metaKey || e?.ctrlKey || e?.shiftKey)
      ? pick(it)
      : update
        ? setOpened({ listId: it.list.id, id: it.task.id })
        : onOpen?.(it.list.id);
  const openList = opened && lists.find((l) => l.id === opened.listId);
  const openItem = openList && openList.tasks.flatMap((t) => [t, ...t.sub]).find((t) => t.id === opened.id);

  // Right-click (or long-press on a phone): on a task, open, tick, move or delete it; on a day or a time, add one there.
  const [menu, setMenu] = useState<{ x: number; y: number; it?: Item; day?: string } | null>(null);
  const onMenu = (e: React.MouseEvent) => {
    if (!update) return;
    const el = e.target as HTMLElement;
    const key = el.closest<HTMLElement>("[data-key]")?.dataset.key;
    const it = key ? all.find((x) => keyOf(x) === key) : undefined;
    const spotEl = el.closest<HTMLElement>("[data-drop]");
    const [spot, day] = (spotEl?.dataset.drop?.split("|")[1] ?? "").split(":");
    if (!it && spot !== "day") return;
    e.preventDefault();
    setMenu({ x: e.clientX, y: e.clientY, it, day });
  };
  const addOn = (title: string, listId: string, day: string) => {
    const t: Task = { id: uid(), title, done: false, created: Date.now(), sub: [], due: day };
    update?.(listId, (l) => ({ ...l, tasks: [t, ...l.tasks] }));
  };

  const chip = (it: Item) => (
    <div
      key={it.task.id}
      className={s.calTask}
      data-key={keyOf(it)}
      data-picked={picked.has(keyOf(it)) || undefined}
      style={{ "--fill": listColor(it.list.id) } as React.CSSProperties}
      data-done={it.task.done}
      data-late={!it.task.done && it.task.due! < today}
      {...drag(it)}
    >
      {update ? (
        <button
          className={s.check}
          role="checkbox"
          aria-checked={it.task.done}
          aria-label={it.task.title}
          disabled={waiting(it.task, today)}
          title={
            waiting(it.task, today) ? "Repeats: tick it on its day" : undefined
          }
          onClick={() =>
            update?.(it.list.id, (l) => ({
              ...l,
              tasks: tick(l.tasks, it.task.id, today, me),
            }))
          }
        >
          {it.task.done && <Check size={12} strokeWidth={3.5} />}
        </button>
      ) : (
        <span className={s.dot} aria-hidden />
      )}
      <button
        className={s.calTitle}
        onClick={(e) => openTask(it, e)}
        title={`${it.task.title} · ${it.list.name}`}
      >
        <span>
          {it.task.title}
        </span>
        <span>{it.list.name}</span>
      </button>
    </div>
  );

  return (
    <>
    <Tip k="calendar" title="Plan your days">
      <p>
        Tasks with a day show up here. On a phone, tap a day, then + on a task in &ldquo;To plan&rdquo; to put it there.
        On a computer, drag it onto a day.
      </p>
    </Tip>
    <div
      className={s.calendar}
      onPointerDown={(e) => {
        // A box dragged across empty space picks every task it touches (Shift or Cmd/Ctrl adds to what's picked).
        if (!update || e.button !== 0 || e.pointerType === "touch") return;
        if ((e.target as HTMLElement).closest("[data-key], button, input, select, a, [role=dialog], dialog, aside")) return;
        e.preventDefault(); // no text selection while the box is drawn
        const x0 = e.clientX, y0 = e.clientY;
        const add = e.shiftKey || e.metaKey || e.ctrlKey;
        let moved = false;
        const onMove = (m: PointerEvent) => {
          if (!moved && Math.hypot(m.clientX - x0, m.clientY - y0) < 6) return;
          moved = true;
          const r = { left: Math.min(x0, m.clientX), top: Math.min(y0, m.clientY), right: Math.max(x0, m.clientX), bottom: Math.max(y0, m.clientY) };
          setBox(r);
          const hit = new Set(add ? picked : []);
          for (const el of document.querySelectorAll<HTMLElement>("[data-key]")) {
            const b = el.getBoundingClientRect();
            if (b.right > r.left && b.left < r.right && b.bottom > r.top && b.top < r.bottom) hit.add(el.dataset.key!);
          }
          setPicked(hit);
        };
        const onUp = () => {
          removeEventListener("pointermove", onMove);
          removeEventListener("pointerup", onUp);
          setBox(null);
          if (!moved && !add) setPicked(new Set()); // a plain click on empty space lets go
        };
        addEventListener("pointermove", onMove);
        addEventListener("pointerup", onUp);
      }}
    >
      {box && (
        <div
          className={s.marquee}
          style={{ left: box.left, top: box.top, width: box.right - box.left, height: box.bottom - box.top }}
          aria-hidden
        />
      )}
      {picked.size > 0 && !binned && (
        <div className={s.pickBar} role="status">
          <b>{picked.size} picked.</b> Drag one onto a day, a time or the Bin and they all go.
          <button className={s.ghost} onClick={() => binIt(all.filter((x) => picked.has(keyOf(x))))}>
            Delete
          </button>
          <button className={s.ghost} onClick={() => setPicked(new Set())}>
            Done
          </button>
        </div>
      )}
      {openList && openItem && update && (
        <TaskPanel
          key={openItem.id}
          task={openItem}
          top={openList.tasks.some((t) => t.id === openItem.id)}
          fill={listColor(openList.id)}
          edit={(f) => update(openList.id, (l) => ({ ...l, tasks: mapTask(l.tasks, openItem.id, f) }))}
          onTick={() => update(openList.id, (l) => ({ ...l, tasks: tick(l.tasks, openItem.id, today, me) }))}
          onDelete={() => {
            binIt([{ list: openList, task: openItem }]);
            setOpened(null);
          }}
          onClose={() => setOpened(null)}
        />
      )}
      {binned && (
        <div className={s.undo} role="status">
          {binned.text}
          <small>In the Bin for 7 days.</small>
          <button
            className={s.ghost}
            onClick={() => {
              for (const b of binned.before) update?.(b.listId, (l) => ({ ...l, tasks: b.tasks }));
              unbin(binned.ids);
              setBinned(null);
            }}
          >
            Undo
          </button>
        </div>
      )}
      <div className={s.listHead}>
        {update && !locked && (
          <div className={s.bin} {...drop("bin")} aria-label="Bin: drop a task here to delete it" data-tip="Bin: drop a task here" data-tip-end>
            <Trash2 size={28} strokeWidth={2.5} aria-hidden />
            <span>Bin</span>
          </div>
        )}
        <h1 className={`display ${s.title} ${s.calHeading}`}>{big}</h1>
        <p className={s.progress}>{summary}</p>
      </div>
      <div className={s.calBar}>
        {!locked && (
          <>
            <button className={s.ghost} onClick={() => setAt(today)}>
              Today
            </button>
            <button
              className={s.ghost}
              onClick={() => setAt(step(-1))}
              aria-label="Previous"
            >
              <ChevronLeft size={16} strokeWidth={2.5} />
            </button>
            <button
              className={s.ghost}
              onClick={() => setAt(step(1))}
              aria-label="Next"
            >
              <ChevronRight size={16} strokeWidth={2.5} />
            </button>
          </>
        )}
        {!locked && (
          <div className={s.seg} role="group" aria-label="Calendar view">
            {(phone ? (["week", "month"] as View[]) : VIEWS).map((v) => (
              <button
                key={v}
                aria-pressed={view === v}
                onClick={() => setView(v)}
              >
                {v[0].toUpperCase() + v.slice(1)}
              </button>
            ))}
          </div>
        )}
        {!locked && (
          <div className={s.seg} role="group" aria-label="Which tasks">
            {([false, true] as const).map((v) => (
              <button
                key={String(v)}
                aria-pressed={doneToo === v}
                onClick={() => {
                  setDoneToo(v);
                  try {
                    localStorage.setItem(DONE_TOO, v ? "1" : "0");
                  } catch {}
                }}
              >
                {v ? "All" : "Open"}
              </button>
            ))}
          </div>
        )}
        {!locked && lists.length > 1 && (
          <Select
            className={s.calLists}
            label="Show lists"
            value={lists.some((l) => l.id === only) ? only : "all"}
            options={[
              { value: "all", label: "All lists" },
              ...lists.map((l) => ({ value: l.id, label: l.name })),
            ]}
            onChange={setOnly}
          />
        )}
        {share && (
          <button
            className={s.ghost}
            onClick={async () => {
              if (gated) return needsPlan("Sharing comes with Plus.");
              const r = await share(view, at);
              if ("error" in r) return setShared(r.error);
              await navigator.clipboard.writeText(
                `${SITE}/calendar/${r.token}`,
              );
              setShared(
                `Copied a read-only link to ${title}. It shows only this ${view}. Stop sharing it any time in Integrations.`,
              );
            }}
          >
            <Share2 size={16} strokeWidth={2.5} /> Share
            {gated && <Diamond />}
          </button>
        )}
        {shared && (
          <p className={s.shareNote} role="status">
            {shared}
          </p>
        )}
      </div>

      {phone && update ? (
        <PhoneDays
          at={at}
          month={view === "month" || view === "year"}
          today={today}
          byDay={byDay}
          toPlan={toPlan}
          chip={chip}
          onPick={setAt}
          onShift={(n) => setAt(view === "month" || view === "year" ? addMonths(at, n) : addDays(at, 7 * n))}
          onPlan={(it) => move(it, { due: at })}
          onMenu={(e, it) => setMenu({ x: e.clientX, y: e.clientY, it })}
        />
      ) : (
      <div className={s.planner} data-tray={!!update} onContextMenu={onMenu}>
        {view === "year" ? (
          <div className={s.year}>
            {Array.from(
              { length: 12 },
              (_, m) =>
                `${at.slice(0, 4)}-${String(m + 1).padStart(2, "0")}-01`,
            ).map((first) => (
              <div key={first} className={s.mini}>
                <button
                  className={s.miniHead}
                  onClick={() => {
                    setAt(first);
                    setView("month");
                  }}
                >
                  {label(first, { month: "long" })}
                </button>
                <div className={s.miniGrid}>
                  {monthCells(first).map((d) => {
                    const n = (byDay.get(d) ?? []).filter(
                      (it) => !it.task.done,
                    ).length;
                    return d.slice(0, 7) === first.slice(0, 7) ? (
                      <button
                        key={d}
                        data-today={d === today}
                        data-n={Math.min(n, 3)}
                        {...drop(`day:${d}`)}
                        onClick={() => openDay(d)}
                        aria-label={`${label(d, { month: "long", day: "numeric" })}: ${n} open`}
                      >
                        {+d.slice(8)}
                      </button>
                    ) : (
                      <span key={d} />
                    );
                  })}
                </div>
              </div>
            ))}
          </div>
        ) : view === "month" ? (
          <div className={s.cal}>
            {week.map((d) => (
              <div key={d} className={s.calHead}>
                {label(d, { weekday: "short" })}
              </div>
            ))}
            {monthCells(at).map((d) => {
              const items = byDay.get(d) ?? [];
              return (
                <div
                  key={d}
                  className={s.day}
                  data-out={d.slice(0, 7) !== at.slice(0, 7)}
                  data-today={d === today}
                  data-empty={!items.length}
                  {...drop(`day:${d}`)}
                >
                  <button className={s.dayNum} onClick={() => openDay(d)}>
                    <span className={s.dayName}>
                      {label(d, { weekday: "short" })}{" "}
                    </span>
                    {+d.slice(8)}
                  </button>
                  {items.map((it) => chip(it))}
                </div>
              );
            })}
          </div>
        ) : (
          // Day and week: a column per day, the day's tasks in it (a day, not a time: no hours).
          <div className={s.calDays} data-one={view === "day" || undefined}>
            {(view === "day" ? [at] : week).map((d) => {
              const items = byDay.get(d) ?? [];
              return (
                <div key={d} className={s.day} data-today={d === today} data-empty={!items.length} {...drop(`day:${d}`)}>
                  <button className={s.dayNum} onClick={() => openDay(d)}>
                    <span className={s.dayName}>{label(d, { weekday: view === "day" ? "long" : "short" })} </span>
                    {+d.slice(8)}
                  </button>
                  {items.map((it) => chip(it))}
                  {!items.length && view === "day" && <p className={s.dayRest}>Nothing on this day. Drag one here.</p>}
                </div>
              );
            })}
          </div>
        )}
        {update && (
          <aside
            className={s.tray}
            aria-label="To plan"
            {...drop("tray-date")}
          >
            <h3>
              To plan {toPlan.length > 0 && <span className={s.trayCount}>{toPlan.length}</span>}
            </h3>
            <p>
              {!toPlan.length ? "All planned. Nice." : "Drag onto a day. Drop a task back here to take its date off."}
            </p>
            {/* A step waits under its parent's sticker when the parent is waiting too; it folds like the list's. */}
            {toPlan
              .filter((it) => !toPlan.some((p) => p.list === it.list && p.task.sub.includes(it.task)))
              .map((it) => (
                <TrayItem
                  key={it.task.id}
                  it={it}
                  steps={toPlan.filter((x) => x.list === it.list && it.task.sub.includes(x.task))}
                  drag={drag}
                  onOpen={openTask}
                  picked={picked}
                />
              ))}
          </aside>
        )}
      </div>
      )}
    </div>
    {menu && update && (
      <CalMenu
        {...menu}
        lists={lists}
        only={only}
        today={today}
        onClose={() => setMenu(null)}
        onOpen={(it) => setOpened({ listId: it.list.id, id: it.task.id })}
        onTick={(it) => update(it.list.id, (l) => ({ ...l, tasks: tick(l.tasks, it.task.id, today, me) }))}
        onMove={move}
        onBin={(it) => binIt(withPicked(it))}
        onAdd={addOn}
      />
    )}
    </>
  );
}

// The calendar's right-click menu, where the click was. On a task: open, tick, move to today / tomorrow / next week,
// take its date off, delete. On a day (or a time in the day and week views): type a task, pick its list, add it.
function CalMenu({
  x,
  y,
  it,
  day,
  time,
  lists,
  only,
  today,
  onClose,
  onOpen,
  onTick,
  onMove,
  onBin,
  onAdd,
}: {
  x: number;
  y: number;
  it?: Item;
  day?: string;
  time?: string;
  lists: List[];
  only: string;
  today: string;
  onClose: () => void;
  onOpen: (it: Item) => void;
  onTick: (it: Item) => void;
  onMove: (it: Item, patch: Partial<Task>) => void;
  onBin: (it: Item) => void;
  onAdd: (title: string, listId: string, day: string, time?: string) => void;
}) {
  const box = useRef<HTMLDivElement>(null);
  const [title, setTitle] = useState("");
  const [listId, setListId] = useState(only !== "all" ? only : (lists[0]?.id ?? ""));
  // Kept on screen: it opens left or up when there's no room right or below.
  const [pos, setPos] = useState({ left: x, top: y });
  useEffect(() => {
    const r = box.current?.getBoundingClientRect();
    if (r) setPos({ left: Math.max(8, Math.min(x, innerWidth - r.width - 8)), top: Math.max(8, Math.min(y, innerHeight - r.height - 8)) });
    const away = (e: Event) => !box.current?.contains(e.target as Node) && onClose();
    const esc = (e: KeyboardEvent) => e.key === "Escape" && onClose();
    addEventListener("pointerdown", away, true);
    addEventListener("keydown", esc);
    addEventListener("scroll", onClose, true);
    return () => {
      removeEventListener("pointerdown", away, true);
      removeEventListener("keydown", esc);
      removeEventListener("scroll", onClose, true);
    };
  }, [x, y, onClose]);
  const act = (f: () => void) => () => {
    f();
    onClose();
  };
  const when = day ? `${label(day, { weekday: "short", month: "short", day: "numeric" })}${time ? ` at ${time}` : ""}` : "";
  return (
    <div ref={box} className={s.calMenu} role="menu" style={{ left: pos.left, top: pos.top }} onContextMenu={(e) => e.preventDefault()}>
      {it ? (
        <>
          <p className={s.calMenuHead}>{it.task.title}</p>
          <button role="menuitem" onClick={act(() => onOpen(it))}>
            <SquareArrowOutUpRight size={16} strokeWidth={2.5} aria-hidden /> Open
          </button>
          <button role="menuitem" onClick={act(() => onTick(it))} disabled={waiting(it.task, today)}>
            <Check size={16} strokeWidth={3} aria-hidden /> {it.task.done ? "Not done" : "Done"}
          </button>
          <hr />
          {(
            [
              ["Today", today],
              ["Tomorrow", addDays(today, 1)],
              ["Next week", addDays(today, 7)],
            ] as const
          ).map(([name, d]) => (
            <button key={name} role="menuitem" onClick={act(() => onMove(it, { due: d }))} disabled={it.task.due === d}>
              <ChevronRight size={16} strokeWidth={2.5} aria-hidden /> {name}
            </button>
          ))}
          {it.task.due && (
            <button role="menuitem" onClick={act(() => onMove(it, { due: undefined, at: undefined }))}>
              <CalendarX size={16} strokeWidth={2.5} aria-hidden /> No date
            </button>
          )}
          <hr />
          <button role="menuitem" data-danger onClick={act(() => onBin(it))}>
            <Trash2 size={16} strokeWidth={2.5} aria-hidden /> Delete
          </button>
        </>
      ) : (
        day && (
          <form
            onSubmit={(e) => {
              e.preventDefault();
              if (!title.trim() || !listId) return;
              onAdd(title.trim(), listId, day, time);
              onClose();
            }}
          >
            <p className={s.calMenuHead}>New task · {when}</p>
            <input autoFocus value={title} onChange={(e) => setTitle(e.target.value)} placeholder="What needs doing?" aria-label="Task" />
            {lists.length > 1 && (
              <Select
                className={s.calMenuSelect}
                label="List"
                value={listId}
                options={lists.map((l) => ({ value: l.id, label: l.name }))}
                onChange={setListId}
              />
            )}
            <button className="btn" style={{ "--fill": "var(--lime)" } as React.CSSProperties} disabled={!title.trim()}>
              <Plus size={16} strokeWidth={3} aria-hidden /> Add
            </button>
          </form>
        )
      )}
    </div>
  );
}

function TrayItem({
  it,
  steps,
  drag,
  onOpen,
  picked,
}: {
  it: Item;
  steps: Item[];
  drag: (it: Item) => object | undefined;
  onOpen: (it: Item, e?: React.MouseEvent) => void;
  picked: Set<string>;
}) {
  const [folded, setFolded] = useFolded(it.task.id);
  const sticker = (x: Item, fold?: React.ReactNode) => (
    <div
      key={x.task.id}
      className={s.trayItem}
      data-key={`${x.list.id}:${x.task.id}`}
      data-picked={picked.has(`${x.list.id}:${x.task.id}`) || undefined}
      style={{ "--fill": listColor(x.list.id) } as React.CSSProperties}
      onClick={(e) => !(e.target as HTMLElement).closest("button") && onOpen(x, e)}
      title="Click to open, or drag onto a day"
      {...drag(x)}
    >
      {x.task.title}
      <span>
        {x.list.name}
        {x.task.est ? ` · ${fmtMinutes(x.task.est)}` : ""}
        {x.task.due ? ` · ${label(x.task.due, { month: "short", day: "numeric" })}` : ""}
        {fold}
      </span>
    </div>
  );
  if (!steps.length) return sticker(it);
  return (
    <div className={s.trayGroup}>
      {sticker(
        it,
        <button
          className={`${s.trayFold} ${s.fold}`}
          onClick={() => setFolded(!folded)}
          aria-expanded={!folded}
          aria-label={`${folded ? "Show" : "Hide"} ${steps.length} step${steps.length === 1 ? "" : "s"}`}
          title={folded ? "Show steps" : "Fold steps"}
        >
          <ChevronDown size={12} strokeWidth={3} aria-hidden />
          {steps.length} step{steps.length === 1 ? "" : "s"}
        </button>,
      )}
      {!folded && <div className={s.traySteps}>{steps.map((x) => sticker(x))}</div>}
    </div>
  );
}

// The phone calendar: the week (or month) as a strip of days with a dot per task, red when one is late; the
// chosen day's tasks below it, late ones first on today; then "To plan", where + puts a task on the chosen day.
// A task's ⋯ opens the same menu as a long-press on a computer: open, move to another day, delete.
function PhoneDays({
  at,
  month,
  today,
  byDay,
  toPlan,
  chip,
  onPick,
  onShift,
  onPlan,
  onMenu,
}: {
  at: string;
  month: boolean;
  today: string;
  byDay: Map<string, Item[]>;
  toPlan: Item[];
  chip: (it: Item) => React.ReactNode;
  onPick: (d: string) => void;
  onShift: (n: number) => void;
  onPlan: (it: Item) => void;
  onMenu: (e: React.MouseEvent, it: Item) => void;
}) {
  const days = month ? monthCells(at) : Array.from({ length: 7 }, (_, i) => addDays(weekStart(at), i));
  const [all, setAll] = useState(false);
  const late = at === today ? [...byDay.entries()].filter(([d]) => d < today).flatMap(([, its]) => its.filter((it) => !it.task.done)) : [];
  const items = byDay.get(at) ?? [];
  const row = (it: Item) => (
    <div key={it.task.id} className={s.phoneRow}>
      {chip(it)}
      <button className={s.phoneMore} aria-label={`More for ${it.task.title}`} onClick={(e) => onMenu(e, it)}>
        <CalendarArrowUp size={20} strokeWidth={2.5} aria-hidden />
      </button>
    </div>
  );
  return (
    <div className={s.phoneCal}>
      <div
        className={s.strip}
        onTouchStart={(e) => ((e.currentTarget as HTMLElement).dataset.x = String(e.touches[0].clientX))}
        onTouchEnd={(e) => {
          const dx = e.changedTouches[0].clientX - Number((e.currentTarget as HTMLElement).dataset.x ?? 0);
          if (Math.abs(dx) > 60) onShift(dx < 0 ? 1 : -1); // swipe for the next or last week (month)
        }}
      >
        {days.slice(0, 7).map((d) => (
          <span key={`h${d}`} className={s.stripHead}>
            {label(d, { weekday: "narrow" })}
          </span>
        ))}
        {days.map((d) => {
          const its = byDay.get(d) ?? [];
          const lateHere = d < today && its.some((it) => !it.task.done);
          return (
            <button
              key={d}
              className={s.stripDay}
              aria-pressed={d === at}
              data-today={d === today || undefined}
              data-out={month && d.slice(0, 7) !== at.slice(0, 7) ? true : undefined}
              aria-label={`${label(d, { weekday: "long", month: "long", day: "numeric" })}: ${its.length} tasks`}
              onClick={() => onPick(d)}
            >
              <b>{+d.slice(8)}</b>
              <i aria-hidden>
                {its.slice(0, 3).map((it) => (
                  <em key={it.task.id} style={{ background: lateHere ? "var(--hot)" : listColor(it.list.id) }} />
                ))}
              </i>
            </button>
          );
        })}
      </div>
      <h3 className={s.phoneHead}>
        {at === today ? "Today · " : ""}
        {label(at, { weekday: "long", month: "long", day: "numeric" })}
      </h3>
      {late.length > 0 && (
        <>
          <h4 className={s.phoneLate}>Late · {late.length}</h4>
          {late.map(row)}
        </>
      )}
      {items.length ? items.map(row) : !late.length && <p className={s.phoneFree}>Free</p>}
      {toPlan.length > 0 && (
        <>
          <h3 className={s.phoneHead}>To plan · {toPlan.length}</h3>
          {(all ? toPlan : toPlan.slice(0, 5)).map((it) => (
            <div key={it.task.id} className={s.phoneRow}>
              <span className={s.phoneTray} style={{ "--fill": listColor(it.list.id) } as React.CSSProperties}>
                <b>{it.task.title}</b>
                <small>{it.list.name}</small>
              </span>
              <button
                className={s.phonePlan}
                aria-label={`Plan ${it.task.title} for ${label(at, { weekday: "long", day: "numeric" })}`}
                onClick={() => onPlan(it)}
              >
                <Plus size={22} strokeWidth={3} aria-hidden />
              </button>
            </div>
          ))}
          {!all && toPlan.length > 5 && (
            <button className={s.ghost} onClick={() => setAll(true)}>
              Show all {toPlan.length}
            </button>
          )}
        </>
      )}
    </div>
  );
}
