import { useState } from "react";
import { ScanLine } from "lucide-react";
import * as ops from "../api/ops";
import { when, words } from "../lib/format";
import { useLoad } from "../lib/useLoad";
import { Button } from "../ui/controls";
import { useFeedback } from "../ui/feedback";
import { Card, EmptyState, Load, PageHeader, Refresh } from "../ui/layout";

export function SharedScansPage() {
  const [draft, setDraft] = useState("");
  const reports = useLoad(ops.scanReports, []);
  const { busy, act } = useFeedback();
  const id = draft.trim();
  const remove = (token: string, report?: number) => act(
    () => report === undefined ? ops.removeScan(token) : ops.resolveScan(report, "remove_content"),
    {
      confirm: {
        title: "Remove this scan permanently?",
        text: `This deletes ${token}, its thumbnail and views, and closes all reports on it.`,
        confirmLabel: "Remove scan",
        danger: true,
      },
      after: () => {
        if (report === undefined) setDraft("");
        reports.reload();
      },
    },
  );
  return (
    <>
      <PageHeader title="Shared scans" subtitle="Remove a public scan or resolve reports from older app versions.">
        <Refresh loading={reports.loading} onClick={reports.reload} />
      </PageHeader>
      <form className="form-row lookup" onSubmit={(event) => {
        event.preventDefault();
        if (!busy && /^cs[0-9a-f]{30}$/.test(id)) void remove(id);
      }}>
        <input className="input input-token" aria-label="Public scan ID" placeholder="Public scan ID starting with cs"
          value={draft} onChange={(event) => setDraft(event.target.value)} disabled={busy} />
        <Button type="submit" tone="danger" disabled={busy || !/^cs[0-9a-f]{30}$/.test(id)}>Remove scan</Button>
      </form>
      <Card title="Pending reports">
        <Load state={reports}>{({ items }) => items.length ? (
          <div className="table-wrap">
            <table className="table">
              <thead><tr><th>When</th><th>Scan</th><th>Diagnosis</th><th>Reason</th><th>Decision</th></tr></thead>
              <tbody>{items.map((row) => (
                <tr key={row.report_id}>
                  <td>{when(row.created_at)}</td>
                  <td><code className="token">{row.public_id}</code></td>
                  <td>{row.disease ? words(row.disease) : "Unknown"}</td>
                  <td>{words(row.reason)}</td>
                  <td><div className="cell-row">
                    <Button disabled={busy} onClick={() => void act(() => ops.resolveScan(row.report_id, "dismiss"),
                      { after: reports.reload })}>Dismiss</Button>
                    <Button disabled={busy} tone="danger" onClick={() => void remove(row.public_id, row.report_id)}>Remove scan</Button>
                  </div></td>
                </tr>
              ))}</tbody>
            </table>
          </div>
        ) : <EmptyState icon={ScanLine} title="No pending reports" text="The scan report queue is clear." />}</Load>
      </Card>
    </>
  );
}
