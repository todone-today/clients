"use client";

import { useState } from "react";
import { RotateCcw, Trash2 } from "lucide-react";
import { type Binned, emptyBin, fresh, restore, useLists } from "@/lib/store";
import s from "./app.module.css";

const FILLS = ["var(--butter)", "var(--pink)", "var(--cyan)", "var(--lime)", "var(--peri)"];

// The Bin (sidebar → Bin), laid out like a list: deleted tasks as notes on the board, each with a Restore button,
// and the same Bin box top right, clicked twice to empty it for good. Tasks stay 7 days.
export function BinView({ fallback }: { fallback: string | null }) {
  const { lists } = useLists();
  const [now] = useState(() => Date.now());
  const [armed, setArmed] = useState(false);
  const items = fresh(lists?.find((l) => l.kind === "bin")?.tasks ?? []) as Binned[];
  const left = (t: Binned) => {
    const d = Math.min(7, Math.ceil((t.binnedAt + 7 * 86_400_000 - now) / 86_400_000));
    return d <= 1 ? "goes today" : `${d} days left`;
  };
  return (
    <>
      <div className={s.listHead}>
        {items.length > 0 && (
          <button
            className={s.bin}
            data-armed={armed}
            onClick={() => {
              if (!armed) return setArmed(true);
              emptyBin();
              setArmed(false);
            }}
            onBlur={() => setArmed(false)}
            aria-label={armed ? "Click again to empty the bin for good" : "Empty the bin"}
            title={armed ? "Click again: nothing comes back after this" : "Empty the bin"}
          >
            <Trash2 size={28} strokeWidth={2.5} />
            <span>{armed ? "Empty for good?" : "Empty bin"}</span>
          </button>
        )}
        <h1 className={`display ${s.title}`}>Bin</h1>
        {items.length > 0 && <p className={s.progress}>{`${items.length} deleted · each kept 7 days`}</p>}
      </div>
      {items.length ? (
        <div className={s.listBody} style={{ gridTemplateColumns: "1fr" }}>
          <ul className={s.tasks}>
            {items.map((t, i) => (
              <li key={t.id} className={s.note} style={{ "--fill": FILLS[i % FILLS.length] } as React.CSSProperties}>
                <div className={s.row}>
                  <span className={s.taskTitle}>{t.title}</span>
                  <span className={s.chips}>
                    <span>{t.fromName}</span>
                    <span>{left(t)}</span>
                    {t.sub.length ? <span>{`${t.sub.length} step${t.sub.length === 1 ? "" : "s"}`}</span> : null}
                  </span>
                  <button
                    className={s.ghost}
                    disabled={!fallback && !lists?.some((l) => l.id === t.from)}
                    onClick={() => fallback && restore(t.id, fallback)}
                    aria-label={`Put “${t.title}” back in ${t.fromName}`}
                  >
                    <RotateCcw size={15} strokeWidth={3} aria-hidden /> Put back
                  </button>
                </div>
              </li>
            ))}
          </ul>
        </div>
      ) : (
        <div className={s.empty}>
          <p className="display">Nothing thrown away.</p>
          <p>Changed your mind about a deleted task? It waits here for 7 days, so you can put it back.</p>
        </div>
      )}
    </>
  );
}
