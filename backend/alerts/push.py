"""Optional FCM wake-up notifications. The authenticated inbox is authoritative."""
import logging
import os
from datetime import datetime, timedelta, timezone

from firebase_admin import firestore, messaging

log = logging.getLogger(__name__)
DEVICES = "alertDevices"
LEASE = timedelta(days=30)
MAX_TARGETS = 20


def enabled():
    return os.getenv("RASD_ENABLE_FCM") == "true" and not os.getenv("FIRESTORE_EMULATOR_HOST")


def register_device(db, uid, fid):
    # A physical installation has only one current owner. Re-registering renews
    # its lease and replaces the previous account when a device is shared.
    db.collection(DEVICES).document(fid).set({
        "uid": uid, "updatedAt": firestore.SERVER_TIMESTAMP,
    })


def remove_device(db, uid, fid, *, expected_update=None):
    ref = db.collection(DEVICES).document(fid)

    @firestore.transactional
    def remove(tx):
        row = ref.get(transaction=tx).to_dict() or {}
        if row.get("uid") != uid:
            return
        if expected_update is not None and row.get("updatedAt") != expected_update:
            return
        tx.delete(ref)
    remove(db.transaction())


def eligible_device(row, uid, now):
    updated = row.get("updatedAt")
    return (row.get("uid") == uid and isinstance(updated, datetime)
            and updated.tzinfo is not None and now - LEASE <= updated <= now)


def message_for(fid):
    # No report ID, account ID, coordinates, category or report contents leave
    # the authenticated inbox. A stale registration cannot expose report data.
    return messaging.Message(
        fid=fid,
        notification=messaging.Notification(
            title="RASD | رصد", body="لديك تحديث جديد في التطبيق | New update"),
        data={"type": "inbox"},
        android=messaging.AndroidConfig(
            ttl=timedelta(minutes=10), collapse_key="rasd-inbox"),
    )


def notify(db, uid, nearby):
    """Best effort only, after the inbox transaction commits successfully."""
    if not enabled():
        return
    try:
        config = db.collection("alertProfiles").document(uid).get().to_dict() or {}
        flag = "nearbyAlerts" if nearby else "reportUpdates"
        if config.get("settings", {}).get(flag, True) is not True:
            return
        account = db.collection("citizens").document(uid).get().to_dict() or {}
        if (account.get("role") != "citizen" or account.get("accountStatus") != "active"
                or account.get("uid", uid) != uid
                or db.collection("employees").document(uid).get().exists):
            return
        now = datetime.now(timezone.utc)
        targets = db.collection(DEVICES).where("uid", "==", uid).stream()
        sent = 0
        for snapshot in targets:
            if sent >= MAX_TARGETS:
                break
            current = snapshot.reference.get().to_dict() or {}
            if not eligible_device(current, uid, now):
                continue
            sent += 1
            try:
                messaging.send(message_for(snapshot.id))
            except messaging.UnregisteredError:
                remove_device(db, uid, snapshot.id, expected_update=current["updatedAt"])
            except Exception:
                # Never log device identifiers, report contents, or FCM response bodies.
                log.warning("FCM delivery failed; inbox remains available")
    except Exception:
        log.warning("FCM unavailable; inbox remains available")
