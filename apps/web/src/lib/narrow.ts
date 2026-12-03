import { useSyncExternalStore } from "react";

// Phone-sized screens, as the app's CSS draws them (760px and below).
const query = () => matchMedia("(max-width: 760px)");
export const narrow = () => typeof matchMedia !== "undefined" && query().matches;
const watch = (f: () => void) => {
  const m = query();
  m.addEventListener("change", f);
  return () => m.removeEventListener("change", f);
};
export const useNarrow = () => useSyncExternalStore(watch, narrow, () => false);
