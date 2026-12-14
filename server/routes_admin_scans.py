"""Admin-only takedowns and the legacy shared-scan report queue."""

from typing import Literal

from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import JSONResponse
from pydantic import BaseModel, ConfigDict, Field

try:
    from . import community, community_safety
except ImportError:
    import community
    import community_safety

_NO_STORE = {"Cache-Control": "no-store"}


class SharedScanRemoval(BaseModel):
    model_config = ConfigDict(extra="forbid")
    public_id: str = Field(pattern=r"^cs[0-9a-f]{30}$")


class ScanReportDecision(BaseModel):
    model_config = ConfigDict(extra="forbid")
    report_id: int = Field(gt=0, le=2**63 - 1, strict=True)
    action: Literal["dismiss", "remove_content"]


def register(router: APIRouter, m) -> None:
    admin = m.deps.admin_required(m)
    guarded = [Depends(m.community_bearer), Depends(admin)]

    @router.get("/admin/shared-scans/reports", dependencies=guarded)
    def shared_scan_reports():
        items = [
            {
                "report_id": row["report_id"],
                "public_id": community.public_scan_token(row["scan_id"]),
                "reason": row["reason"],
                "disease": row["disease"],
                "created_at": row["created_at"],
            }
            for row in community_safety.pending_content_reports()
        ]
        return JSONResponse({"items": items}, headers=_NO_STORE)

    @router.post("/admin/shared-scans/remove", dependencies=guarded)
    def remove_shared_scan(payload: SharedScanRemoval, principal=Depends(admin)):
        if not community_safety.remove_scan(payload.public_id, admin=principal.actor_id):
            raise HTTPException(404, "scan_not_found", headers=_NO_STORE)
        return JSONResponse({"ok": True}, headers=_NO_STORE)

    @router.post("/admin/shared-scans/resolve", dependencies=guarded)
    def resolve_scan_report(payload: ScanReportDecision, principal=Depends(admin)):
        if not community_safety.moderate_content_report(
            payload.report_id, payload.action, admin=principal.actor_id
        ):
            raise HTTPException(404, "report_not_pending", headers=_NO_STORE)
        return JSONResponse({"ok": True}, headers=_NO_STORE)
