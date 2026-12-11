import type { Metadata } from "next";
import { Suspense } from "react";
import { History } from "./History";
import { Status } from "./Status";

export const metadata: Metadata = {
  title: "Status",
  description: "Is todone working right now? Live status of sign-in, sync and the apps.",
  alternates: { canonical: "/status" },
};

export default function StatusPage() {
  return (
    <>
      <Status />
      <Suspense fallback={null}>
        <History />
      </Suspense>
    </>
  );
}
