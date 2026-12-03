"use client";

import { useState } from "react";
import { CalendarDays, Gift, Lightbulb, Target, X } from "lucide-react";
import { authClient } from "@/lib/auth-client";
import { type TipKey, closeTip, tipOpen } from "@/lib/onboard";
import s from "./app.module.css";

// Each page's own colour and icon, as on its tab and sidebar button.
const LOOK: Record<TipKey, { fill: string; Icon: typeof Gift }> = {
  ideas: { fill: "var(--pink)", Icon: Lightbulb },
  calendar: { fill: "var(--cyan)", Icon: CalendarDays },
  goals: { fill: "var(--lime)", Icon: Target },
  rewards: { fill: "var(--butter)", Icon: Gift },
};

// A one-time card at the top of Brainstorm, Calendar, Goals and Rewards the first time someone opens them: what the
// page is for and how it works, plus anything else the page puts in (Goals and Rewards: what Ask todone suggested).
// It sits in the page instead of popping up, so nothing is blocked; once closed it doesn't come back on this device.
export function Tip({ k, title, children }: { k: TipKey; title: string; children: React.ReactNode }) {
  const who = authClient.useSession().data?.user.id ?? "demo";
  const [open, setOpen] = useState(() => typeof window !== "undefined" && tipOpen(who, k));
  if (!open) return null;
  const close = () => {
    closeTip(who, k);
    setOpen(false);
  };
  const { fill, Icon } = LOOK[k];
  return (
    <section className={`${s.disclosure} ${s.tipDialog}`} style={{ "--fill": fill } as React.CSSProperties} aria-label={title}>
      <span className={s.tipIcon} aria-hidden>
        <Icon size={26} strokeWidth={2.5} />
      </span>
      <button type="button" className={s.tipClose} onClick={close} aria-label="Close this tip" data-tip="Close" data-tip-end>
        <X size={20} strokeWidth={2.5} aria-hidden />
      </button>
      <h2 className="display">{title}</h2>
      {children}
    </section>
  );
}
