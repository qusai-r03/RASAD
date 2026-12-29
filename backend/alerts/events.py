"""Report transactions enqueue work. Only committed jobs can reach the inbox."""
import asyncio
import hashlib
import logging
from datetime import datetime

from firebase_admin import firestore

from backend.alerts.push import notify
from backend.alerts.routes import public_place, DEFAULTS
from backend.reports import proximity

log = logging.getLogger(__name__)
QUEUE = "reportAlertJobs"
LABELS = {
    "approved": "Your report was approved.",
    "rejected": "Your report was rejected.",
    "in_progress": "Work has started on your report.",
    "resolved": "Your report was marked resolved.",
    "reopened": "Your report was reopened.",
}


def enqueue(tx, db, report_id, state):
    # The transaction callback may retry. Only the successful attempt commits.
    tx.set(db.collection(QUEUE).document(), {
        "reportId": report_id, "state": state, "createdAt": firestore.SERVER_TIMESTAMP,
    })


def matches(uid, config, report, approved_at=None):
    if report.get("reviewStatus") != "approved" or report.get("status") not in (
        "pending", "in_progress"
    ):
        return False
    places = []
    for key, row in config.get("places", {}).items():
        try:
            if not isinstance(row, dict):
                continue
            changed = row.get("changedAt")
            if approved_at is not None and (
                not isinstance(changed, datetime) or changed.tzinfo is None or changed > approved_at
            ):
                continue
            item = public_place(row)
            point = proximity.Point(item.latitude, item.longitude)
            places.append(proximity.SavedPlace(uid, key, point, item.alertsEnabled, 500))
        except ValueError:
            continue
    # The integrated baseline has nearby_reports. Use the team helper once merged.
    matcher = getattr(proximity, "match_approved_report", None)
    if matcher:
        return uid in matcher(report, places)
    lat, lon = report.get("officialLatitude"), report.get("officialLongitude")
    if lat is not None or lon is not None:
        try:
            proximity.Point(lat, lon)
        except ValueError:
            return False
    return bool(proximity.nearby_reports(uid, [report], places))


def deliver(db, job, uid, nearby):
    data = job.to_dict()
    report_id = data["reportId"]
    kind = "nearbyReport" if nearby else "reportStatus"
    # One nearby event per report forever. Distinct repair transitions may recur.
    key = kind + ":" + (report_id if nearby else job.id)
    owner = db.collection("alertProfiles").document(uid)
    note = owner.collection("notifications").document(hashlib.sha256(key.encode()).hexdigest())

    @firestore.transactional
    def write(tx):
        if note.get(transaction=tx).exists:
            return
        account = db.collection("citizens").document(uid).get(transaction=tx).to_dict() or {}
        if (account.get("role") != "citizen" or account.get("accountStatus") != "active"
                or account.get("uid", uid) != uid
                or db.collection("employees").document(uid).get(transaction=tx).exists):
            return
        config = owner.get(transaction=tx).to_dict() or {}
        flag = "nearbyAlerts" if nearby else "reportUpdates"
        if config.get("settings", DEFAULTS).get(flag) is not True:
            return
        report = db.collection("reports").document(report_id).get(transaction=tx).to_dict()
        if not report:
            return
        report["reportId"] = report_id
        if nearby:
            if data["state"] != "approved" or not matches(uid, config, report, data["createdAt"]):
                return
            title, message = "Nearby report", "An approved issue is near a saved place."
        else:
            if report.get("citizenId") != uid:
                return
            title, message = "Report update", LABELS[data["state"]]
        tx.create(note, {
            "reportId": report_id, "type": kind, "title": title, "message": message,
            "state": data["state"], "isRead": False, "createdAt": data["createdAt"],
        })
        return True
    if write(db.transaction()):
        notify(db, uid, nearby)


def dispatch(db, job):
    data = job.to_dict()
    rid = data["reportId"]
    report = db.collection("reports").document(rid).get().to_dict() or {}
    uid = report.get("citizenId")
    if isinstance(uid, str) and uid and "/" not in uid:
        deliver(db, job, uid, False)
    if data["state"] == "approved" and report:
        # Small pilot population. Revalidate candidates in their own transactions.
        report["reportId"] = rid
        for row in db.collection("alertProfiles").stream():
            config = row.to_dict()
            if matches(row.id, config, report, data["createdAt"]):
                deliver(db, job, row.id, True)
    job.reference.delete()


def drain(db):
    for job in db.collection(QUEUE).order_by("createdAt").limit(25).stream():
        try:
            dispatch(db, job)
        except Exception:
            # A partial fan-out can safely resume without resetting read receipts.
            log.warning("Alert delivery deferred for job %s", job.id)


async def worker(db):
    while True:
        try:
            await asyncio.to_thread(drain, db)
        except Exception:
            log.warning("Alert queue temporarily unavailable")
        await asyncio.sleep(15)
